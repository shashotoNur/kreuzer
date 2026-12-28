#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Calculator: evaluator table, injection attempts, saved entries, key binding.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    export NO_COLOR=1 LC_ALL=C.UTF-8
}

@test "evaluator: results table (ans is 21.5)" {
    cat >"$BATS_TEST_TMPDIR/table" <<'EOF'
1+2*3|ok|7.00
(1+2)*3|ok|9.00
10/4|ok|2.50
2^10|ok|1024.00
2^3^2|ok|512.00
-2^2|ok|-4.00
2^-1|ok|0.50
200+10%|ok|200.10
50%|ok|0.50
0.1+0.2|ok|0.30
.5*2|ok|1.00
5.+1|ok|6.00
ans*2|ok|43.00
  7 - -3 |ok|10.00
-(2+3)|ok|-5.00
2*-3|ok|-6.00
1/3|ok|0.33
2/3|ok|0.67
100-99.99|ok|0.01
-0.001|ok|0.00
--2|ok|2.00
|empty|
   |empty|
5/0|err|division by zero
1+|err|unexpected end of the expression
(1+2|err|missing )
2 3|err|unexpected 3
1.2.3|err|unexpected .3
abc|err|unexpected character
answer|err|unexpected character
1e3|err|unexpected character
$(echo hi)|err|unexpected character
(-8)^0.5|err|a negative number cannot be raised to a fraction
0^-1|err|division by zero
9^9^9|err|the result is out of range
)|err|unexpected )
()|err|unexpected )
*2|err|unexpected *
EOF
    run bash -c '
    source "$ROOT/lib/kreuzer/main.sh"; bad=0; CALC_ANS=21.5
    while IFS="|" read -r e want result; do
        calc_eval "$e"; got="$CALC_ST|$CALC_RES$CALC_ERR"
        want="$want|$result"
        [[ $got == "$want" ]] || { echo "[$e] got $got want $want"; bad=1; }
    done <"$1"
    exit $bad' _ "$BATS_TEST_TMPDIR/table"
    [ "$status" -eq 0 ]
}

@test "evaluator: a very long expression is refused" {
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; e=$(printf "1+%.0s" {1..101})1; calc_eval "$e"; echo "$CALC_ST $CALC_ERR"'
    [ "$output" = "err too long" ]
}

@test "evaluator: injection attempts are errors and have no side effect" {
    cd "$BATS_TEST_TMPDIR"
    run bash -c '
    source "$ROOT/lib/kreuzer/main.sh"; bad=0
    for e in "\$(touch pwned)" "\`touch pwned\`" "a[\$(touch pwned)]" "1;touch pwned" "1\"; system(\"touch pwned\"); \"" \
             "x[0]" "1 \\ 2" "ENVIRON[\"HOME\"]" "1 > pwned" "system(\"touch pwned\")"; do
      calc_eval "$e"
      [[ $CALC_ST == err ]] || { echo "accepted: $e"; bad=1; }
    done
    [[ -e pwned ]] && { echo "side effect"; bad=1; }
    exit $bad'
    [ "$status" -eq 0 ]
    [ ! -e pwned ]
}

@test "entries survive a restart and ans is the last one" {
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; CALC=$1
    calc_load; calc_add L "a	b" "1+2" 3.00; calc_add R - "ans*2" 6.00; calc_save
    CALC_S=(); calc_load; echo "${#CALC_S[@]} $CALC_ANS ${CALC_N[0]} ${CALC_E[1]}"; cat "$CALC"' _ "$BATS_TEST_TMPDIR/calc.tsv"
    [ "${lines[0]}" = "2 6.00 a b ans*2" ]
    [ "${lines[1]}" = $'L\ta b\t1+2\t3.00' ]
}

@test "at most 200 entries are kept, and removing the last one moves ans back" {
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"
    for i in $(seq 205); do calc_add L - "$i" "$i.00"; done
    echo "${#CALC_S[@]} ${CALC_E[0]} $CALC_ANS"
    calc_remove 199; echo "$CALC_ANS"'
    [ "${lines[0]}" = "200 6 205.00" ]
    [ "${lines[1]}" = "204.00" ]
}

@test "hand-edited bad lines are skipped" {
    printf 'X\t-\t1\t1.00\nL\t-\t\t1.00\nL\t-\t1+1\tabc\nL\t-\t2+2\t4.00\n' >"$BATS_TEST_TMPDIR/calc.tsv"
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; CALC=$1; calc_load; echo "${#CALC_S[@]} $CALC_ANS"' _ "$BATS_TEST_TMPDIR/calc.tsv"
    [ "$output" = "1 4.00" ]
}

@test "the = key is bound, and a binding of = survives the config file" {
    run "$ROOT/bin/kreuzer" --dump-keys
    [[ $output == *"calc=="* ]]
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; CONF_DIR=$1; CONF_FILE=$1/k.conf; config_write; KEYDEF[calc]=x; config_load; echo "${KEYDEF[calc]}"' _ "$BATS_TEST_TMPDIR"
    [ "$output" = "=" ]
}
