#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The tree builder behind the transaction lists: order, depth, dimming, and the
# top-level-only rows handed to the charts.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    export NO_COLOR=1 LC_ALL=C.UTF-8
    export D=$BATS_TEST_TMPDIR/data
    mkdir -p "$D/meta"
    : >"$D/meta/categories.tsv"
    : >"$D/meta/wallets.tsv"
    printf '5\t2026-11-03\t-\tE\t10000\t2\t1\t-\tdinner\t-\n6\t2026-11-03\t-\tE\t6000\t2\t1\t-\tpizza\t5\n7\t2026-11-03\t-\tE\t4000\t2\t1\t-\tdrinks\t5\n8\t2026-11-04\t-\tE\t500\t2\t1\t-\tcoffee\t-\n' >"$D/2026-11.tsv"
}

t() { run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; CFG[data_dir]="$D"; config_apply; store_set_paths; TXSORT=date; TXREV=0; '"$1"; }

@test "collapsed: only top-level rows, with child counts" {
    t 'tx_filter_clear; screen_tx_tree all "$D/2026-11.tsv"; printf "%s|" "${ROWS_DEPTH[@]}"; echo; printf "%s|" "${ROWS_NCH[@]}"; echo; echo "${#TX[@]}"'
    [ "${lines[0]}" = "1|1|" ]
    [ "${lines[1]}" = "2|0|" ]
    [ "${lines[2]}" = 2 ]
}

@test "expanded: children follow their parent, charts still get top-level rows only" {
    t 'EXP_ALL=1; tx_filter_clear; screen_tx_tree all "$D/2026-11.tsv"; printf "%s|" "${ROWS_DEPTH[@]}"; echo; printf "%s|" "${ROWS_PAR[@]}"; echo; echo "${#ROWS_DATA[@]} ${#TX[@]}"'
    [ "${lines[0]}" = "1|2|2|1|" ]
    [ "${lines[1]}" = "-|5|5|-|" ]
    [ "${lines[2]}" = "4 2" ]
}

@test "a single toggle expands one node" {
    t 'TX_EXP[5]=1; tx_filter_clear; screen_tx_tree all "$D/2026-11.tsv"; echo "${#ROWS_DATA[@]}"'
    [ "$output" = 4 ]
}

@test "search: a matching child shows under its dimmed parent and the charts get nothing" {
    t 'tx_parse_query pizza; screen_tx_tree search "$D/2026-11.tsv"; printf "%s|" "${ROWS_DEPTH[@]}"; echo; printf "%s|" "${ROWS_DIM[@]}"; echo; echo "${#TX[@]}"'
    [ "${lines[0]}" = "1|2|" ]
    [ "${lines[1]}" = "1|0|" ]
    [ "${lines[2]}" = 0 ]
}

@test "no files gives empty lists" {
    t 'screen_tx_tree all; echo "${#ROWS_DATA[@]} ${#TX[@]}"'
    [ "$output" = "0 0" ]
}
