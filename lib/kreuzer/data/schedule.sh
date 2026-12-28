# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# data/schedule.sh - scheduled transactions: storage and the occurrence engine
#
# Depends on : data/store.sh (SCHED store_atomic store_next_id)
# Provides   : sched_scan sched_dates sched_first_k sched_get sched_create
#              sched_save sched_advance
# Out-vars   : SC SCAN SD FK
#
# meta/schedule.tsv columns (0-based index in SC):
#   0 id, 1 kind (I or E), 2 cents, 3 category id, 4 wallet id, 5 note ("-" none),
#   6 unit (day week month), 7 interval (N, 1/2 or 1/4), 8 start (ISO),
#   9 end (ISO or "-"), 10 lead days, 11 k (number of the next occurrence),
#   12 postponed date for that occurrence (ISO or "-")
#
# Occurrence k is computed from the start date and k alone, so month-end clamping
# cannot drift (31 Jan, 28 Feb, 31 Mar). Only k and a postponed date are stored.
# Dates are day numbers since 1970: no time zones, DST or date(1) forks.

SC=()
SCAN=()
SD=()
FK=0

SCHED_AWK='
function leap(y) { return (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) }
function dim(y, m) { return m == 2 ? (leap(y) ? 29 : 28) : ((m == 4 || m == 6 || m == 9 || m == 11) ? 30 : 31) }
function dfc(y, m, d,   era, yoe, doy, doe) {
    if (m <= 2) y--
    era = int(y / 400); yoe = y - era * 400
    doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
    doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    return era * 146097 + doe - 719468
}
function cfd(z,   era, doe, yoe, y, doy, mp, d, m) {
    z += 719468
    era = int(z / 146097); doe = z - era * 146097
    yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365)
    y = yoe + era * 400
    doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
    mp = int((5 * doy + 2) / 153)
    d = doy - int((153 * mp + 2) / 5) + 1
    m = (mp < 10) ? mp + 3 : mp - 9
    if (m <= 2) y++
    return sprintf("%04d-%02d-%02d", y, m, d)
}
function i2d(s,   p) { split(s, p, "-"); return dfc(p[1] + 0, p[2] + 0, p[3] + 0) }
function occ(unit, num, den, start, k,   p, t, ny, nm, dm) {
    if (unit == "day") return i2d(start) + k * num
    if (unit == "week") return i2d(start) + int(7 * num * k / den)
    if (den > 1) return i2d(start) + int(30 * num * k / den)
    split(start, p, "-")
    t = p[1] * 12 + p[2] - 1 + k * num
    ny = int(t / 12); nm = t % 12 + 1; dm = dim(ny, nm)
    return dfc(ny, nm, (p[3] + 0 < dm) ? p[3] + 0 : dm)
}
'

# sched_dates UNIT INTERVAL START COUNT -> SD : the first COUNT occurrence dates.
sched_dates() {
    mapfile -t SD < <(awk -v unit="$1" -v iv="$2" -v start="$3" -v n="$4" "$SCHED_AWK"'
    BEGIN { split(iv, q, "/"); num = q[1] + 0; den = (q[2] == "") ? 1 : q[2] + 0
        for (k = 0; k < n; k++) print cfd(occ(unit, num, den, start, k)) }')
}

# sched_first_k UNIT INTERVAL START TODAY -> FK : number of the first occurrence
# on or after TODAY. Used when a rule is reshaped, so old dates do not show up
# as overdue.
sched_first_k() {
    FK=$(awk -v unit="$1" -v iv="$2" -v start="$3" -v today="$4" "$SCHED_AWK"'
    BEGIN { split(iv, q, "/"); num = q[1] + 0; den = (q[2] == "") ? 1 : q[2] + 0; t = i2d(today)
        for (k = 0; k < 200000; k++) if (occ(unit, num, den, start, k) >= t) { print k; exit }
        print 0 }')
}

# sched_scan next|due|until TODAY [ID] [UNTIL] -> SCAN, one line per occurrence:
#   id kind cents cat wal note unit interval start end lead k date days
# days is date minus today (negative: overdue). "next" gives each rule's next
# occurrence ("-" for date and days when the rule has ended). "due" gives every
# pending occurrence whose date minus lead days has been reached, at most 24 per
# rule. "until" gives every pending occurrence up to UNTIL (the projection of
# the wallets screen), at most 500 per rule. A postponed date replaces the
# regular date of occurrence k only.
sched_scan() {
    SCAN=()
    [[ -s $SCHED ]] || return 0
    mapfile -t SCAN < <(awk -F'\t' -v OFS='\t' -v mode="$1" -v today="$2" -v only="${3:-}" -v until="${4:-$2}" "$SCHED_AWK"'
    $1 == "" || (only != "" && $1 != only) { next }
    {
        split($8, q, "/"); num = q[1] + 0; den = (q[2] == "") ? 1 : q[2] + 0
        t = i2d(today); un = i2d(until); end = ($10 == "-") ? 0 : i2d($10)
        lead = $11 + 0; k = $12 + 0; shown = 0; first = 1
        for (;;) {
            if (first && $13 != "-") { d = i2d($13); ended = 0 }
            else { d = occ($7, num, den, $9, k); ended = ($10 != "-" && d > end) }
            first = 0
            if (ended) {
                if (mode == "next") print $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, k, "-", "-"
                break
            }
            delta = d - t
            if (mode == "due" && (delta > lead || shown >= 24)) break
            if (mode == "until" && (d > un || shown >= 500)) break
            print $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, k, cfd(d), delta
            if (mode == "next") break
            shown++; k++
        }
    }' "$SCHED")
}

sched_get() { # id -> SC
    local line
    line=$(awk -F'\t' -v i="$1" '$1 == i' "$SCHED" 2>/dev/null)
    [[ -n $line ]] || return 1
    IFS=$'\t' read -ra SC <<<"$line"
}

# kind cents category wallet note unit interval start end lead -> NID
sched_create() {
    store_next_id
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t0\t-\n' "$NID" "$@" >>"$SCHED"
}

# Replaces the row of ID with the fields in SC. The row goes through the
# environment, not -v, which would process backslash escapes in the note.
sched_save() { # id
    local row
    row=$(
        IFS=$'\t'
        printf '%s' "${SC[*]}"
    )
    ROW=$row awk -F'\t' -v id="$1" '$1 == id { print ENVIRON["ROW"]; next } 1' "$SCHED" | store_atomic "$SCHED"
}

sched_advance() { # id : next occurrence, postponement cleared
    sched_get "$1" || return 1
    SC[11]=$((SC[11] + 1))
    SC[12]=-
    sched_save "$1"
}
