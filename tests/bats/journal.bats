#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Undo journal through the real launcher against a throwaway data directory.
# Ids start at 11 (the counter is seeded at 10).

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
add() { "$KZ" tx add -e -a "${1:-5}" -c Food -w Cash -d 03/11/2026 "${@:2}"; }

@test "undoing an add asks first, then removes it; redo restores it with the same id" {
    add
    kz undo
    [ "$status" -eq 1 ]
    [[ $output == *"removes 1 transaction"* && $output == *"--yes"* ]]
    [ "$(wc -l <"$D/2026-11.tsv")" = 1 ]
    kz undo --yes
    [ "$status" -eq 0 ]
    [ "$output" = "Undone: tx add" ]
    [ "$(wc -l <"$D/2026-11.tsv")" = 0 ]
    kz redo
    [ "$status" -eq 0 ]
    kz tx list --month 2026-11 --format tsv
    [[ $output == *$'11\t2026-11-03'* ]]
}

@test "undoing an edit needs no confirmation and restores the old file exactly" {
    add
    before=$(cksum <"$D/2026-11.tsv")
    "$KZ" tx edit 11 -a 8
    [ "$(cksum <"$D/2026-11.tsv")" != "$before" ]
    kz undo
    [ "$status" -eq 0 ]
    [ "$(cksum <"$D/2026-11.tsv")" = "$before" ]
}

@test "a new change after an undo discards the redo branch" {
    add 5
    kz undo --yes
    [ "$status" -eq 0 ]
    add 7
    kz redo
    [ "$status" -eq 1 ]
    [[ $output == *"Nothing to redo"* ]]
}

@test "deleting is not journaled: undo skips a step whose row is in the trash" {
    add
    "$KZ" tx delete 11 --yes
    kz undo --yes
    [ "$status" -eq 1 ]
    [[ $output == *"Skipped"* ]]
    kz undo
    [ "$status" -eq 1 ]
    [[ $output == *"Nothing to undo"* ]]
}

@test "a step is skipped when the record changed since" {
    add 5
    "$KZ" tx edit 11 -a 8
    "$KZ" tx edit 11 -a 9
    # Change the row behind the journal's back, then undo the last step.
    sed -i 's/\t900\t/\t950\t/' "$D/2026-11.tsv"
    kz undo
    [ "$status" -eq 1 ]
    [[ $output == *"changed since"* ]]
    kz undo
    [ "$status" -eq 1 ]
    [[ $output == *"Skipped"* ]]
}

@test "a subtree move is one step and needs no confirmation to undo" {
    add 100 -n dinner
    "$KZ" tx add -e -a 60 -p 11
    "$KZ" tx edit 11 -d 05/12/2026
    [ "$(wc -l <"$D/2026-12.tsv")" = 2 ]
    kz undo
    [ "$status" -eq 0 ]
    [ "$(wc -l <"$D/2026-11.tsv")" = 2 ]
    [ "$(wc -l <"$D/2026-12.tsv")" = 0 ]
    kz verify
    [ "$status" -eq 0 ]
}

@test "a transfer is one step" {
    "$KZ" tx transfer -a 10 --from-wallet Cash --to-wallet Bank -d 03/11/2026
    kz undo
    [ "$status" -eq 1 ]
    [[ $output == *"removes 2 transactions"* ]]
    kz undo --yes
    [ "$status" -eq 0 ]
    [ "$(wc -l <"$D/2026-11.tsv")" = 0 ]
}

@test "undoing a category add names what it removes" {
    "$KZ" category add Travel --expense
    kz undo
    [ "$status" -eq 1 ]
    [[ $output == *"removes category 'Travel'"* ]]
}

@test "quota changes undo to the previous quota" {
    "$KZ" category set-quota Food 200
    "$KZ" category set-quota Food 300 --yes
    kz undo
    [ "$status" -eq 0 ]
    kz category list --format tsv
    [[ $output == *$'3\texpense\tFood\t200.00'* ]]
}

@test "the journal keeps the last 50 steps" {
    for _ in $(seq 52); do "$KZ" tx add -e -a 1 -c Food -w Cash -d 03/11/2026; done
    [ "$(awk -F'\t' '!s[$1]++' "$D/meta/undo.log" | wc -l)" = 50 ]
    [ "$(<"$D/meta/undo.top")" = 50 ]
}

@test "budget set zero records a step and cleans up the snapshot" {
    "$KZ" budget set 0 --month 2026-11
    [ ! -e "$D/meta/.snap" ]
}
