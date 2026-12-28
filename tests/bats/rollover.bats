#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Rollover through the real launcher. Expected values are worked out by hand in
# the comments. Months are in the past, so the tests do not depend on the date.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    KZ=$ROOT/bin/kreuzer
    export NO_COLOR=1 LC_ALL=C.UTF-8
    export XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/conf
    D=$BATS_TEST_TMPDIR/data
    mkdir -p "$XDG_CONFIG_HOME/kreuzer" "$D/meta"
    printf '[general]\ndata_dir=%s\ncurrency=$\n' "$D" >"$XDG_CONFIG_HOME/kreuzer/kreuzer.conf"
    printf '1\tCash\t1000000\t2026-01-01\t-\t-\t1\n' >"$D/meta/wallets.tsv"
    printf '3\tE\tFood\t1\n' >"$D/meta/categories.tsv"
    echo 2 >"$D/meta/version"
    echo 10 >"$D/meta/seq"
}

kz() { run "$KZ" "$@"; }
spend() { "$KZ" tx add -e -a "$1" -c Food -w Cash -d "$2" >/dev/null 2>&1; }
bud() { "$KZ" budget show --month "$1" --format tsv | awk -F'\t' '$1 == "budget" { print $2 }'; }

@test "overspend is spread over three months, and later months are untouched" {
    "$KZ" budget set 500 --month 2026-08 >/dev/null
    spend 800 15/08/2026 # result 500 - 800 = -300, so -100 a month
    kz budget rollover 2026-08 3
    [ "$status" -eq 0 ]
    [ "$(bud 2026-08)" = 500.00 ]
    [ "$(bud 2026-09)" = 400.00 ]
    [ "$(bud 2026-10)" = 400.00 ]
    [ "$(bud 2026-11)" = 400.00 ]
    [ "$(bud 2026-12)" = 500.00 ]
}

@test "a leftover raises the next budgets and the cents add up exactly" {
    "$KZ" budget set 100 --month 2026-08 >/dev/null
    kz budget rollover 2026-08 3
    [ "$status" -eq 0 ] # +100.00 = 10000 cents over 3: 3334, 3333, 3333
    [ "$(bud 2026-09)" = 133.34 ]
    [ "$(bud 2026-10)" = 133.33 ]
    [ "$(bud 2026-11)" = 133.33 ]
}

@test "results are measured against the reduced budget, and decisions combine" {
    "$KZ" budget set 500 --month 2026-08 >/dev/null
    spend 800 15/08/2026
    "$KZ" budget rollover 2026-08 3 >/dev/null # -100 in Sep, Oct, Nov
    spend 700 10/09/2026                       # Sep budget 400, result -300
    "$KZ" budget rollover 2026-09 1 >/dev/null # -300 in Oct
    [ "$(bud 2026-10)" = 100.00 ]              # 500 - 100 - 300
    [ "$(bud 2026-11)" = 400.00 ]
}

@test "the effective budget never goes below one cent, and the debt stays owed" {
    "$KZ" budget set 100 --month 2026-08 >/dev/null
    spend 800 15/08/2026 # -700 into September
    "$KZ" budget rollover 2026-08 1 >/dev/null
    [ "$(bud 2026-09)" = 0.01 ]
    [ "$(bud 2026-10)" = 100.00 ]
    kz budget show --month 2026-09 --format tsv
    [[ $output == *$'rollover\t-700.00'* && $output == *$'base\t100.00'* ]]
}

@test "editing last month's spending changes this month's budget" {
    "$KZ" budget set 500 --month 2026-08 >/dev/null
    spend 800 15/08/2026
    "$KZ" budget rollover 2026-08 3 >/dev/null
    spend 100 20/08/2026 # result -400.00: -133.34, -133.33, -133.33
    [ "$(bud 2026-09)" = 366.66 ]
    [ "$(bud 2026-10)" = 366.67 ]
}

@test "category quotas roll over the same way" {
    printf '2026-01\t3\t20000\n' >"$D/meta/quotas.tsv"
    spend 250 15/08/2026 # quota 200, result -50
    kz budget rollover 2026-08 2 --category Food
    [ "$status" -eq 0 ]
    kz category list --month 2026-09 --format tsv
    [[ $output == *$'3\texpense\tFood\t175.00\t0.00'* ]]
    kz category list --month 2026-08 --format tsv
    [[ $output == *$'Food\t200.00\t250.00'* ]]
}

@test "0 removes the decision" {
    "$KZ" budget set 100 --month 2026-08 >/dev/null
    "$KZ" budget rollover 2026-08 3 >/dev/null
    kz budget rollover 2026-08 0
    [ "$status" -eq 0 ]
    [ "$(bud 2026-09)" = 100.00 ]
    [ ! -s "$D/meta/rollover.tsv" ]
}

@test "bad requests are refused" {
    kz budget rollover 2026-08 3
    [ "$status" -eq 1 ]
    [[ $output == *"no budget is set"* ]]
    "$KZ" budget set 100 --month 2026-08 >/dev/null
    spend 100 15/08/2026
    kz budget rollover 2026-08 3
    [ "$status" -eq 1 ]
    [[ $output == *"nothing is left over"* ]]
    kz budget rollover 2026-08 13
    [ "$status" -eq 1 ]
    [[ $output == *"0 to 12"* ]]
    kz budget rollover 2099-01 2
    [ "$status" -eq 1 ]
    [[ $output == *"has not happened yet"* ]]
    kz budget rollover 2026-08 2 --category Salary
    [ "$status" -eq 1 ]
}

@test "a rollover can be undone" {
    "$KZ" budget set 100 --month 2026-08 >/dev/null
    "$KZ" budget rollover 2026-08 3 >/dev/null
    kz undo --yes
    [ "$status" -eq 0 ]
    [ "$(bud 2026-09)" = 100.00 ]
}
