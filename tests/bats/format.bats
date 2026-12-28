#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Data format 2: migration from format 1, and the consistency checker.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    KZ=$ROOT/bin/kreuzer
    export NO_COLOR=1 LC_ALL=C.UTF-8
    export XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/conf
    D=$BATS_TEST_TMPDIR/data
    mkdir -p "$XDG_CONFIG_HOME/kreuzer" "$D/meta"
    printf '[general]\ndata_dir=%s\ncurrency=$\n' "$D" >"$XDG_CONFIG_HOME/kreuzer/kreuzer.conf"
    echo 10 >"$D/meta/seq"
}

# migrate : run the real startup migration against $D.
migrate() {
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; config_load; config_apply; store_set_paths; touch "$TRASH"; store_init; migrate_run'
}

# rows FILE LINE... : write month rows, one argument per line (tabs as \t).
rows() {
    local f=$1; shift
    printf '%b\n' "$@" >"$D/$f"
    echo 2 >"$D/meta/version"
}

@test "migration adds the column, converts trash, writes the version, keeps a backup" {
    printf '1\t2026-11-03\t-\tE\t1250\t2\t1\t-\tlunch\n' >"$D/2026-11.tsv"
    printf '9\t1700000000\tT\t2026-11.tsv\t5\t2026-11-01\t-\tE\t100\t2\t1\t-\tx\n' >"$D/meta/trash.tsv"
    migrate
    [ "$status" -eq 0 ]
    [ "$(awk -F'\t' '{print NF}' "$D/2026-11.tsv")" = 10 ]
    [ "$(awk -F'\t' '{print NF}' "$D/meta/trash.tsv")" = 14 ]
    [ "$(<"$D/meta/version")" = 2 ]
    compgen -G "$D.pre-v2.*.tar.gz" >/dev/null
}

@test "migration is idempotent and silent the second time" {
    printf '1\t2026-11-03\t-\tE\t1250\t2\t1\t-\tlunch\n' >"$D/2026-11.tsv"
    migrate
    [ "$status" -eq 0 ]
    migrate
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    [ "$(awk -F'\t' '{print NF}' "$D/2026-11.tsv")" = 10 ]
}

@test "an empty data directory gets the version and no backup" {
    migrate
    [ "$status" -eq 0 ]
    [ "$(<"$D/meta/version")" = 2 ]
    ! compgen -G "$D.pre-v2.*.tar.gz" >/dev/null
}

@test "data from a newer format is refused" {
    echo 3 >"$D/meta/version"
    migrate
    [ "$status" -eq 1 ]
    [[ $output == *"newer than this"* ]]
}

@test "verify refuses unmigrated data" {
    run "$KZ" verify
    [ "$status" -eq 1 ]
    [[ $output == *"not in format 2"* ]]
}

@test "verify accepts clean data, including children that fill the parent exactly" {
    rows 2026-11.tsv '1\t2026-11-03\t-\tE\t1000\t2\t1\t-\tdinner\t-' \
        '2\t2026-11-03\t-\tE\t600\t2\t1\t-\tpizza\t1' '3\t2026-11-03\t-\tE\t400\t2\t1\t-\tdrinks\t1'
    run "$KZ" verify
    [ "$status" -eq 0 ]
    [ "$output" = "ok: 3 transactions in 1 files" ]
}

@test "verify reports children that add up to more than the parent" {
    rows 2026-11.tsv '1\t2026-11-03\t-\tE\t1000\t2\t1\t-\tdinner\t-' \
        '2\t2026-11-03\t-\tE\t600\t2\t1\t-\ta\t1' '3\t2026-11-03\t-\tE\t500\t2\t1\t-\tb\t1'
    run "$KZ" verify
    [ "$status" -eq 1 ]
    [[ $output == *"sub-entries total 1100, above its amount 1000"* ]]
}

@test "verify reports a missing parent" {
    rows 2026-11.tsv '2\t2026-11-03\t-\tE\t600\t2\t1\t-\ta\t99'
    run "$KZ" verify
    [ "$status" -eq 1 ]
    [[ $output == *"parent 99 does not exist"* ]]
}

@test "verify reports a parent loop" {
    rows 2026-11.tsv '1\t2026-11-03\t-\tE\t100\t2\t1\t-\ta\t2' '2\t2026-11-03\t-\tE\t100\t2\t1\t-\tb\t1'
    run "$KZ" verify
    [ "$status" -eq 1 ]
    [[ $output == *"parent chain loops"* ]]
}

@test "verify reports kind, date and wallet mismatches between parent and child" {
    rows 2026-11.tsv '1\t2026-11-03\t-\tE\t1000\t2\t1\t-\ta\t-' '2\t2026-11-04\t-\tI\t100\t2\t5\t-\tb\t1'
    run "$KZ" verify
    [ "$status" -eq 1 ]
    [[ $output == *"kind differs"* ]]
    [[ $output == *"date differs"* ]]
    [[ $output == *"wallet differs"* ]]
}

@test "verify reports duplicate ids, wrong column counts and ids above the counter" {
    rows 2026-11.tsv '1\t2026-11-03\t-\tE\t100\t2\t1\t-\ta\t-' '1\t2026-11-03\t-\tE\t100\t2\t1\t-\tb\t-' \
        '3\t2026-11-03\t-\tE\t100' '50\t2026-11-03\t-\tE\t100\t2\t1\t-\tc\t-'
    run "$KZ" verify
    [ "$status" -eq 1 ]
    [[ $output == *"duplicate id 1"* ]]
    [[ $output == *"expected 10 columns, found 5"* ]]
    [[ $output == *"above the id counter 10"* ]]
}

@test "verify reports a transfer with only one leg" {
    rows 2026-11.tsv '1\t2026-11-03\t-\tTO\t100\t-\t1\t7\t-\t-'
    run "$KZ" verify
    [ "$status" -eq 1 ]
    [[ $output == *"transfer 7: expected exactly one TO and one TI row"* ]]
}

@test "verify accepts a complete transfer with a fee" {
    rows 2026-11.tsv '1\t2026-11-03\t-\tTO\t100\t-\t1\t7\t-\t-' '2\t2026-11-03\t-\tTI\t100\t-\t2\t7\t-\t-' \
        '3\t2026-11-03\t-\tE\t5\t4\t1\t7\t-\t-'
    run "$KZ" verify
    [ "$status" -eq 0 ]
}
