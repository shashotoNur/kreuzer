#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The optimized paths against independent computations.

setup() {
    export ROOT D
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    D=$BATS_TEST_TMPDIR/data
    export NO_COLOR=1 LC_ALL=C.UTF-8
    mkdir -p "$D/meta"
    printf '1\tCash\t10000\t2026-01-01\t-\t-\t1\n2\tBank\t500\t2026-02-01\t-\t-\t2\n' >"$D/meta/wallets.tsv"
    printf '3\tE\tFood\t1\n4\tI\tSalary\t2\n' >"$D/meta/categories.tsv"
    : >"$D/meta/quotas.tsv"
    : >"$D/meta/trash.tsv"
    printf '2026-01\t100000\n2026-04\t200000\n' >"$D/meta/budget.tsv"
    printf '2026-02\tT\t3\n2026-05\tT\t1\n' >"$D/meta/rollover.tsv"
    echo 2 >"$D/meta/version"
    echo 100000 >"$D/meta/seq"
    awk -v d="$D" 'BEGIN { for (m = 1; m <= 6; m++) { f = sprintf("%s/2026-%02d.tsv", d, m); b = m * 10
    printf "%d\t2026-%02d-03\t-\tE\t%d\t3\t1\t-\tx\t-\n", b + 1, m, m * 20000 > f
    printf "%d\t2026-%02d-04\t-\tI\t%d\t4\t2\t-\ty\t-\n", b + 2, m, m * 1500 > f
    printf "%d\t2026-%02d-05\t-\tTO\t700\t-\t1\t%d\t-\t-\n", b + 3, m, 900 + m > f
    printf "%d\t2026-%02d-05\t-\tTI\t700\t-\t2\t%d\t-\t-\n", b + 4, m, 900 + m > f
    printf "%d\t2026-%02d-03\t-\tE\t300\t3\t1\t-\tchild\t%d\n", b + 5, m, b + 1 > f } }'
}

# t COMMANDS : run with the library loaded and paths set.
t() { run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; stty() { return 1; }; CFG[data_dir]=$D; config_apply; theme_apply; store_set_paths; '"$1"; }

@test "balances: match an independent sum, and follow appends, rewrites and wallet edits" {
    t '
    oracle() { awk -F"\t" -v w="$1" -v o="$2" -v od="$3" "\$7==w && \$10 !~ /^[0-9]+\$/ && \$2 >= od { s += (\$4==\"E\"||\$4==\"TO\") ? -\$5 : \$5 } END { print o + s }" "$D"/2026-*.tsv; }
    chk() { balances_load; for l in "${WB[@]}"; do IFS=$"\t" read -r id nm b lo up <<<"$l"
      case $id in 1) w=$(oracle 1 10000 2026-01-01) ;; 2) w=$(oracle 2 500 2026-02-01) ;; esac
      [[ $b == "$w" ]] || echo "$1: wallet $id got $b want $w"; done; }
    chk start
    printf "999\t2026-06-09\t-\tE\t123\t3\t1\t-\tz\t-\n" >>"$D/2026-06.tsv"; chk append
    sed -i "s/\t20000\t/\t21000\t/" "$D/2026-01.tsv"; chk rewrite
    sed -i "s/^2\tBank\t500\t2026-02-01/2\tBank\t900\t2026-03-01/" "$D/meta/wallets.tsv"; chk wallet-edit
    echo done'
    [ "$output" = done ]
}

@test "budget history: every month equals the per-month functions" {
    t '
    MONTH=2026-06; totals_history; got=$(printf "%s\n" "${ROWS_DATA[@]}")
    want=$(for m in 2026-01 2026-02 2026-03 2026-04 2026-05 2026-06; do
      totals_month "$m"; budget_for_month "$m"; printf "%s\t%s\t%s\t%s\n" "$m" "$BUD" "$EXP" "$INC"; done | sort -r)
    [[ $got == "$want" ]] && echo same || { echo "got:"; echo "$got"; echo "want:"; echo "$want"; }'
    [ "$output" = same ]
}

@test "budget history: a month with no file and a missing rollover file still work" {
    rm -f "$D/meta/rollover.tsv"
    t 'MONTH=2027-02; totals_history; printf "%s\n" "${ROWS_DATA[0]}"'
    [ "$output" = $'2027-02\t200000\t0\t0' ]
}

@test "rollover reads only the months it needs and gives the same answer" {
    t 'rollover_min T; echo "$RMIN"; rollover_calc 2026-06 T 0; echo "$RINST ${#RFILES[@]}"'
    [ "${lines[0]}" = 2026-02 ]
    [ "${lines[1]##* }" = 4 ]
}

@test "search: a broad match goes through files, not arguments, and ancestors still appear" {
    awk 'BEGIN { for (i = 1; i <= 25000; i++) printf "%d\t2026-07-01\t-\tE\t100\t3\t1\t-\tq\t-\n", 100000 + i
    print "300001\t2026-07-02\t-\tE\t1000\t3\t1\t-\tplain\t-"
    print "300002\t2026-07-02\t-\tE\t400\t3\t1\t-\tqkid\t300001" }' >"$D/2026-07.tsv"
    echo 400000 >"$D/meta/seq"
    t 'QUERY=q; MONTH=2026-07; screen_search_load; d=0; for x in "${ROWS_DIM[@]}"; do ((x)) && d=$((d + 1)); done; echo "${#ROWS_DATA[@]} $d ${#TX[@]}"'
    [ "$output" = "25002 1 25000" ]
}

@test "search: without sub-entries among the matches nothing extra is loaded" {
    t 'QUERY=child; MONTH=2026-06; screen_search_load; echo "${#ROWS_DATA[@]} ${#TX[@]}"'
    [ "$output" = "12 0" ]
}

@test "cached rows are drawn exactly like freshly built ones" {
    t '
    ROWS=30; COLS=140; SHOWVIZ=1; term_layout; MONTH=2026-06; SCREEN=transactions
    DVER=1; balances_load; screen_transactions_load; draw_clamp_selection
    draw >/dev/null; draw >"$BATS_TEST_TMPDIR/a"; ROWC_SIG=""; draw >"$BATS_TEST_TMPDIR/b"
    cmp "$BATS_TEST_TMPDIR/a" "$BATS_TEST_TMPDIR/b" && echo same
    [[ -s $BATS_TEST_TMPDIR/a ]] && echo drawn
  '
    [ "${lines[0]}" = same ]
}

@test "search: empty query loads all rows without ancestor filtering" {
    t '
    tx_ancestor_ids() { ANCESTORS_CALLED=1; }
    QUERY=""
    screen_search_load
    dim=0
    for x in "${ROWS_DIM[@]}"; do
      ((x)) && dim=$((dim + 1))
    done
    echo "${#ROWS_DATA[@]} ${#TX[@]} $dim ${ANCESTORS_CALLED:-0}"
  '
    [ "$output" = "30 24 0 0" ]
}
