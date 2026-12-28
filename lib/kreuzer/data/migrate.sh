# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# data/migrate.sh - data format versions
#
# Depends on : data/store.sh, data/verify.sh, log_die
# Provides   : migrate_run
# Globals    : STORE_FORMAT
#
# meta/version holds the format number; a missing file means format 1 (before
# 0.4.0). Format 2 adds parent_id as a tenth month column and in trash rows.

STORE_FORMAT=2

# Runs under the lock, once at startup. Backup first and version file last, so an
# interrupted run is repeated safely (only 9-column rows are converted).
migrate_run() {
    local v=0 f stamp bak out
    local -a mf
    [[ -s $VERSIONF ]] && v=$(<"$VERSIONF")
    [[ $v =~ ^[0-9]+$ ]] || log_die "unreadable data version in $VERSIONF"
    ((v == STORE_FORMAT)) && return 0
    ((v > STORE_FORMAT)) && log_die "the data is format $v, newer than this $APP supports ($STORE_FORMAT). Upgrade $APP."
    mapfile -t mf < <(store_months)
    if ((${#mf[@]} > 0)) || [[ -s $TRASH ]]; then
        printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
        store_backup_source
        bak="$BK_SRC.pre-v$STORE_FORMAT.$stamp.tar.gz"
        tar -czf "$bak" -C "${BK_SRC%/*}" "${BK_SRC##*/}" || log_die "cannot write the pre-migration backup $bak"
        for f in "${mf[@]}"; do
            awk -F'\t' -v OFS='\t' 'NF == 9 { print $0, "-"; next } { print }' "$f" | store_atomic "$f"
        done
        # Trash rows: 4 bookkeeping fields plus the record. Only transactions (T)
        # have a month-file record that gained a column.
        awk -F'\t' -v OFS='\t' 'NF == 13 && $3 == "T" { print $0, "-"; next } { print }' "$TRASH" | store_atomic "$TRASH"
        echo "$APP: data converted to format $STORE_FORMAT. Backup: $bak" >&2
        if ! out=$(verify_run); then
            printf '%s\n' "$out" >&2
            echo "$APP: the data was already inconsistent before the conversion; run '$APP verify' for details." >&2
        fi
    fi
    echo "$STORE_FORMAT" >"$VERSIONF"
}
