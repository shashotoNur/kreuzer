#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Service rules and the noun-verb CLI, through the real launcher against a
# throwaway data directory. Ids start at 11 (the counter is seeded at 10).

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    KZ=$ROOT/bin/kreuzer
    export NO_COLOR=1 LC_ALL=C.UTF-8
    export XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/conf
    D=$BATS_TEST_TMPDIR/data
    mkdir -p "$XDG_CONFIG_HOME/kreuzer" "$D/meta"
    printf '[general]\ndata_dir=%s\ncurrency=$\n' "$D" >"$XDG_CONFIG_HOME/kreuzer/kreuzer.conf"
    printf '1\tCash\t10000\t2026-01-01\t-\t-\t1\n2\tBank\t0\t2026-01-01\t-\t-\t2\n' >"$D/meta/wallets.tsv"
    printf '3\tE\tFood\t1\n4\tI\tSalary\t2\n' >"$D/meta/categories.tsv"
    echo 2 >"$D/meta/version"
    echo 10 >"$D/meta/seq"
}

kz() { run "$KZ" "$@"; }

# dinner : parent 11 (100.00) with children 12 (pizza 60) and 13 (drinks 40).
dinner() {
    "$KZ" tx add -e -a 100 -c Food -w Cash -d 03/11/2026 -n dinner
    "$KZ" tx add -e -a 60 -p 11 -n pizza
    "$KZ" tx add -e -a 40 -p 11 -n drinks
}

@test "a sub-entry may fill its parent exactly but not exceed it" {
    kz tx add -e -a 100 -c Food -w Cash -d 03/11/2026 -n dinner
    [ "$status" -eq 0 ]
    [ "$output" = "added transaction 11" ]
    kz tx add -e -a 60 -p 11 -n pizza
    [ "$status" -eq 0 ]
    kz tx add -e -a 41 -p 11
    [ "$status" -eq 1 ]
    [[ $output == *'left in entry 11 ($40.00)'* ]]
    kz tx add -e -a 40 -p 11
    [ "$status" -eq 0 ]
    kz verify
    [ "$status" -eq 0 ]
}

@test "a sub-entry takes the parent's date and wallet and does not count in totals" {
    "$KZ" tx add -e -a 100 -c Food -w Cash -d 03/11/2026 -n dinner
    kz tx add -e -a 60 -p 11 -w Bank -d 09/11/2026
    [ "$status" -eq 0 ]
    kz tx list --children --month 2026-11 --format tsv
    [[ $output == *$'12\t2026-11-03\t-\tE\t-60.00\tFood\tCash\t11\t-'* ]]
    kz wallet list
    [[ $output != *'-$'* ]]
    kz budget show --month 2026-11
    [[ $output == *'$100.00'* ]]
    [[ $output != *'$160.00'* ]]
}

@test "a parent cannot shrink below its sub-entries" {
    dinner
    kz tx edit 11 -a 50
    [ "$status" -eq 1 ]
    [[ $output == *'below the total of its sub-entries ($100.00)'* ]]
}

@test "moving a parent moves its sub-entries, and a sub-entry cannot move alone" {
    dinner
    kz tx edit 11 -d 05/12/2026
    [ "$status" -eq 0 ]
    [ "$(wc -l <"$D/2026-12.tsv")" = 3 ]
    [ "$(wc -l <"$D/2026-11.tsv")" = 0 ]
    kz verify
    [ "$status" -eq 0 ]
    kz tx edit 12 -d 06/12/2026
    [ "$status" -eq 1 ]
    [[ $output == *"follows its parent"* ]]
}

@test "re-parenting and detaching" {
    "$KZ" tx add -e -a 100 -c Food -w Cash -d 03/11/2026 -n dinner
    "$KZ" tx add -e -a 30 -c Food -w Cash -d 04/11/2026 -n coffee
    kz tx edit 12 -p 11
    [ "$status" -eq 0 ]
    kz tx show 12
    [[ $output == *"03/11/2026"* ]]
    kz tx edit 11 -p 12
    [ "$status" -eq 1 ]
    [[ $output == *"inside entry 11"* || $output == *"is inside"* ]]
    kz tx edit 12 -p none
    [ "$status" -eq 0 ]
    kz verify
    [ "$status" -eq 0 ]
}

@test "deleting a parent trashes its subtree; restoring a child brings back its ancestors only" {
    dinner
    kz tx delete 11 --yes
    [ "$status" -eq 0 ]
    [ "$output" = "moved 3 row(s) to the trash" ]
    [ "$(wc -l <"$D/2026-11.tsv")" = 0 ]
    tid=$("$KZ" trash list --format tsv | awk -F'\t' '/pizza/ { print $1 }')
    kz trash restore "$tid"
    [ "$status" -eq 0 ]
    [ "$(wc -l <"$D/2026-11.tsv")" = 2 ]
    [ "$("$KZ" trash list --format tsv | wc -l)" = 2 ]
    kz verify
    [ "$status" -eq 0 ]
}

@test "purging a parent purges its trashed sub-entries" {
    dinner
    "$KZ" tx delete 11 --yes
    tid=$("$KZ" trash list --format tsv | awk -F'\t' '/dinner/ { print $1 }')
    kz trash purge "$tid" --yes
    [ "$status" -eq 0 ]
    [ "$("$KZ" trash list --format tsv | wc -l)" = 1 ]
}

@test "a restore that would overfill the parent is refused" {
    "$KZ" tx add -e -a 100 -c Food -w Cash -d 03/11/2026 -n dinner
    "$KZ" tx add -e -a 60 -p 11 -n pizza
    "$KZ" tx delete 12 --yes
    "$KZ" tx edit 11 -a 50
    tid=$("$KZ" trash list --format tsv | awk -F'\t' '/pizza/ { print $1 }')
    kz trash restore "$tid"
    [ "$status" -eq 1 ]
    [[ $output == *"above its amount"* ]]
}

@test "category, wallet and budget commands" {
    kz category add Travel --expense
    [ "$status" -eq 0 ]
    [ "$output" = "added category 11" ]
    kz category add travel --expense
    [ "$status" -eq 1 ]
    [[ $output == *"already exists"* ]]
    kz category set-quota Travel 200
    [ "$status" -eq 0 ]
    kz category list --format tsv
    [[ $output == *$'11\texpense\tTravel\t200.00\t0.00'* ]]
    kz wallet add Savings --open 50 --lower=-10 --upper 500
    [ "$status" -eq 0 ]
    [ "$output" = "added wallet 12" ]
    kz wallet list --format tsv
    [[ $output == *$'12\tSavings\t50.00\t-10.00\t500.00'* ]]
    kz budget set 1000 --month 2026-11
    [ "$status" -eq 0 ]
    kz budget show --month 2026-11 --format tsv
    [[ $output == *$'budget\t1000.00'* ]]
}

@test "usage errors exit 2, failures exit 1" {
    kz tx add -a 5
    [ "$status" -eq 2 ]
    kz tx frobnicate
    [ "$status" -eq 2 ]
    kz tx list --bogus
    [ "$status" -eq 2 ]
    kz tx delete 999 --yes
    [ "$status" -eq 1 ]
    [[ $output == *"no transaction 999"* ]]
}

@test "reading works while the interface holds the lock, writing does not" {
    exec 8>"$D/.lock"
    flock -n 8
    kz tx list
    [ "$status" -eq 0 ]
    kz tx add -e -a 1 -c Food -w Cash
    [ "$status" -eq 1 ]
    [[ $output == *"another kreuzer instance"* ]]
    flock -u 8
}
