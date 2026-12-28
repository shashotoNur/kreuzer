#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Schedules: the occurrence engine (hand-computed sequences, cross-checked with
# date(1) where date(1) agrees) and the commands. Rule ids start at 11 and the
# transaction booked by a confirm gets the next id.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    KZ=$ROOT/bin/kreuzer
    export NO_COLOR=1 LC_ALL=C.UTF-8
    export XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/conf
    D=$BATS_TEST_TMPDIR/data
    mkdir -p "$XDG_CONFIG_HOME/kreuzer" "$D/meta"
    printf '[general]\ndata_dir=%s\ncurrency=$\n' "$D" >"$XDG_CONFIG_HOME/kreuzer/kreuzer.conf"
    printf '1\tCash\t100000\t2026-01-01\t-\t-\t1\n2\tBank\t0\t2026-01-01\t-\t-\t2\n' >"$D/meta/wallets.tsv"
    printf '3\tE\tFood\t1\n4\tI\tSalary\t2\n' >"$D/meta/categories.tsv"
    echo 2 >"$D/meta/version"
    echo 10 >"$D/meta/seq"
}

kz() { run "$KZ" "$@"; }
dates() { run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; sched_dates "$@"; printf "%s " "${SD[@]}"' _ "$@"; }
add() { "$KZ" schedule add -e -a 50 -c Food -w Cash --unit "$1" --every "$2" --start "$3" --lead "${4:-1}" "${@:5}" >/dev/null; }

@test "engine: hand-computed sequences" {
    dates week 1/2 2026-06-01 4
    [ "$output" = "2026-06-01 2026-06-04 2026-06-08 2026-06-11 " ]
    dates week 1/4 2026-06-01 5
    [ "$output" = "2026-06-01 2026-06-02 2026-06-04 2026-06-06 2026-06-08 " ]
    dates month 1/2 2026-06-01 4
    [ "$output" = "2026-06-01 2026-06-16 2026-07-01 2026-07-16 " ]
    dates month 1/4 2026-06-01 5
    [ "$output" = "2026-06-01 2026-06-08 2026-06-16 2026-06-23 2026-07-01 " ]
    dates day 3 2026-06-01 3
    [ "$output" = "2026-06-01 2026-06-04 2026-06-07 " ]
    dates month 2 2026-11-15 3
    [ "$output" = "2026-11-15 2027-01-15 2027-03-15 " ]
}

@test "engine: month ends clamp without drifting, leap years included" {
    dates month 1 2026-01-31 4
    [ "$output" = "2026-01-31 2026-02-28 2026-03-31 2026-04-30 " ]
    dates month 1 2028-01-31 2
    [ "$output" = "2028-01-31 2028-02-29 " ]
    dates month 12 2028-02-29 5
    [ "$output" = "2028-02-29 2029-02-28 2030-02-28 2031-02-28 2032-02-29 " ]
}

@test "engine: day and week steps agree with date(1)" {
    run bash -c '
    source "$ROOT/lib/kreuzer/main.sh"
    start=2026-06-01; bad=0
    chk() { # unit interval days-numerator denominator
      sched_dates "$1" "$2" "$start" 40
      for k in $(seq 0 39); do
        want=$(date -d "$start + $(($3 * k / $4)) days" +%F)
        [[ ${SD[k]} == "$want" ]] || { echo "$1 $2 k=$k got ${SD[k]} want $want"; bad=1; }
      done; }
    chk day 3 3 1; chk week 2 14 1; chk week 3 21 1; chk week 1/2 7 2; chk week 1/4 7 4; chk month 1/2 30 2; chk month 1/4 30 4
    exit $bad'
    [ "$status" -eq 0 ]
}

@test "bad rules are refused" {
    S=$(date +%F)
    kz schedule add -e -a 5 -c Food -w Cash --unit day --every 1/2
    [ "$status" -eq 1 ]
    [[ $output == *"cannot be divided"* ]]
    kz schedule add -e -a 5 -c Food -w Cash --unit week --every 0
    [ "$status" -eq 1 ]
    [[ $output == *"whole number, 1/2 or 1/4"* ]]
    kz schedule add -e -a 5 -c Food -w Cash --unit week --every 3/4
    [ "$status" -eq 1 ]
    kz schedule add -e -a 5 -c Food -w Cash --unit year --every 1
    [ "$status" -eq 1 ]
    [[ $output == *"day, week or month"* ]]
    kz schedule add -e -a 5 -c Food -w Cash --unit week --every 1 --start 2026-12-10 --end 2026-12-01
    [ "$status" -eq 1 ]
    [[ $output == *"end date is before"* ]]
    kz schedule add -e -a 5 -c Food -w Cash --unit week --every 1 --lead 400
    [ "$status" -eq 1 ]
    [[ $output == *"lead time"* ]]
    kz schedule add -i -a 5 -c Food -w Cash --unit week --every 1
    [ "$status" -eq 1 ]
    kz schedule add -e -a 5
    [ "$status" -eq 2 ]
    [ ! -s "$D/meta/schedule.tsv" ]
}

@test "due: a rule appears inside its lead window and not before" {
    S=$(date -d '+3 days' +%F)
    add week 1 "$S" 2
    kz due --format tsv
    [ "$(wc -l <<<"$output")" = 1 ]
    "$KZ" schedule edit 11 --lead 3 >/dev/null
    kz due --format tsv
    [ "$(wc -l <<<"$output")" = 2 ]
    [[ $output == *$'\tupcoming\t'* ]]
}

@test "missed occurrences are all offered" {
    S=$(date -d '-21 days' +%F)
    add week 1 "$S" 0
    kz due --format tsv
    [ "$(wc -l <<<"$output")" = 5 ] # header, -21, -14, -7, today
    [[ $output == *$'\toverdue\t'* && $output == *$'\ttoday\t'* ]]
}

@test "confirming early books on the scheduled date and moves on" {
    S=$(date -d '+2 days' +%F)
    add week 1 "$S" 3 -n gym
    kz schedule confirm 11
    [ "$status" -eq 0 ]
    [[ $output == "booked transaction 12 on "* ]]
    kz tx list --month "${S:0:7}" --format tsv
    [[ $output == *$'12\t'"$S"* ]]
    kz schedule list --format tsv
    [[ $output == *"$(date -d "$S + 7 days" +%F)"* ]]
}

@test "skip moves on without booking" {
    S=$(date -d '+2 days' +%F)
    add week 1 "$S" 3
    kz schedule skip 11
    [ "$status" -eq 0 ]
    kz tx list --month "${S:0:7}" --format tsv
    [ "$(wc -l <<<"$output")" = 1 ]
    kz schedule list --format tsv
    [[ $output == *"$(date -d "$S + 7 days" +%F)"* ]]
}

@test "postpone moves one occurrence and not the schedule" {
    S=$(date -d '+1 day' +%F)
    P=$(date -d '+10 days' +%F)
    add week 1 "$S" 3
    kz schedule postpone 11 "$(date +%F)"
    [ "$status" -eq 1 ]
    [[ $output == *"must be after"* ]]
    kz schedule postpone 11 "$P"
    [ "$status" -eq 0 ]
    kz due --format tsv
    [ "$(wc -l <<<"$output")" = 1 ]
    kz schedule confirm 11
    [ "$status" -eq 0 ]
    kz tx list --month "${P:0:7}" --format tsv
    [[ $output == *$'\t'"$P"$'\t'* ]]
    kz schedule list --format tsv
    [[ $output == *"$(date -d "$S + 7 days" +%F)"* ]]
}

@test "a rule with an end date finishes" {
    add day 1 "$(date -d '-2 days' +%F)" 0 --end "$(date -d '-1 day' +%F)"
    kz due --format tsv
    [ "$(wc -l <<<"$output")" = 3 ]
    "$KZ" schedule skip 11 >/dev/null
    "$KZ" schedule skip 11 >/dev/null
    kz schedule skip 11
    [ "$status" -eq 1 ]
    [[ $output == *"has ended"* ]]
    kz schedule list --format tsv
    [[ $output == *$'\t-\t-\t'* ]]
}

@test "a confirm is one undo step" {
    S=$(date -d '+2 days' +%F)
    add week 1 "$S" 3
    "$KZ" schedule confirm 11 >/dev/null
    kz undo
    [ "$status" -eq 1 ]
    [[ $output == *"removes 1 transaction"* ]]
    kz undo --yes
    [ "$status" -eq 0 ]
    kz tx list --month "${S:0:7}" --format tsv
    [ "$(wc -l <<<"$output")" = 1 ]
    kz schedule list --format tsv
    [[ $output == *"$S"* ]]
}

@test "a deleted rule goes to the trash and can be restored" {
    add week 1 "$(date +%F)" 1
    kz schedule delete 11 --yes
    [ "$status" -eq 0 ]
    kz schedule list --format tsv
    [ "$(wc -l <<<"$output")" = 1 ]
    kz trash list --format tsv
    [[ $output == *schedule* ]]
    tid=$("$KZ" trash list --format tsv | awk -F'\t' '/schedule/ { print $1 }')
    kz trash restore "$tid"
    [ "$status" -eq 0 ]
    kz schedule list --format tsv
    [ "$(wc -l <<<"$output")" = 2 ]
}

@test "reshaping a rule restarts it at the first occurrence from today" {
    S=$(date -d '-30 days' +%F)
    add week 1 "$S" 0
    kz schedule edit 11 --every 2
    [ "$status" -eq 0 ]
    kz due --format tsv
    [ "$(wc -l <<<"$output")" = 1 ]
    kz schedule list --format tsv
    [[ $output == *"$(date -d "$S + 42 days" +%F)"* ]]
}

@test "json output is valid" {
    command -v python3 >/dev/null || skip "python3 not installed"
    add week 1 "$(date +%F)" 1 -n 'tab"quote'
    kz schedule list --format json
    printf '%s' "$output" | python3 -c '
import json, sys
r = json.load(sys.stdin)[0]
assert r["id"] == 11 and r["amount"] == -50 and r["lead"] == 1 and r["end"] is None, r
assert r["note"] == "tab\"quote", r'
}

@test "until mode lists pending occurrences up to a date, overdue included" {
    printf '11\tE\t4000\t3\t1\t-\tweek\t1\t2026-06-01\t-\t1\t0\t-\n' >"$BATS_TEST_TMPDIR/s.tsv"
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; SCHED=$1; sched_scan until 2026-06-10 "" 2026-06-20; printf "%s\n" "${SCAN[@]}" | cut -f13' _ "$BATS_TEST_TMPDIR/s.tsv"
    [ "$output" = $'2026-06-01\n2026-06-08\n2026-06-15' ]
}
