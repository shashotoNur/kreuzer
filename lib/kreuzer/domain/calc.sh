# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# domain/calc.sh - calculator: expression evaluator and saved entries
#
# Depends on : data/store.sh (CALC store_atomic)
# Provides   : calc_eval calc_load calc_save calc_add calc_remove
# Globals    : CALC_AWK CALC_S CALC_N CALC_E CALC_R CALC_ANS CALC_ST CALC_RES CALC_ERR
#
# meta/calc.tsv, one entry per line: side (L or R), note ("-" for none),
# expression, result (two decimals). File order is the order in which entries
# were sent, so "ans" is the result of the last line.
#
# The expression is user text. It reaches awk only through the environment, as
# data to be tokenised and parsed. No code is built from it, nothing is passed
# to bash arithmetic or eval, and every accepted token is a number, one of
# + - * / ^ ( ) %, or the word ans. Anything else is an error.

CALC_S=()
CALC_N=()
CALC_E=()
CALC_R=()
CALC_ANS=0
CALC_ST=empty
CALC_RES=""
CALC_ERR=""

# Grammar, loosest binding first:
#   expr    = term { (+|-) term }
#   term    = unary { (*|/) unary }
#   unary   = (-|+) unary | power
#   power   = postfix [ ^ unary ]      right-associative, so -2^2 is -4, 2^3^2 is 512
#   postfix = primary { % }            n% means n/100
#   primary = number | ans | ( expr )
CALC_AWK='
function fail(m) { if (err == "") err = m; return 0 }
function pexpr(   v, op, w) {
    v = pterm()
    while (err == "" && (tk[p] == "+" || tk[p] == "-")) { op = tk[p++]; w = pterm(); v = (op == "+") ? v + w : v - w }
    return v
}
function pterm(   v, op, w) {
    v = punary()
    while (err == "" && (tk[p] == "*" || tk[p] == "/")) {
        op = tk[p++]; w = punary()
        if (op == "*") v = v * w
        else { if (w == 0) return fail("division by zero"); v = v / w }
    }
    return v
}
function punary() {
    if (tk[p] == "-") { p++; return -punary() }
    if (tk[p] == "+") { p++; return punary() }
    return ppower()
}
function ppower(   v, w) {
    v = ppostfix()
    if (err == "" && tk[p] == "^") { p++; w = punary(); v = pw(v, w) }
    return v
}
function pw(b, e) {
    if (b < 0 && e != int(e)) return fail("a negative number cannot be raised to a fraction")
    if (b == 0 && e < 0) return fail("division by zero")
    return b ^ e
}
function ppostfix(   v) {
    v = pprimary()
    while (err == "" && tk[p] == "%") { p++; v = v / 100 }
    return v
}
function pprimary(   t, v) {
    t = tk[p]
    if (t == "") return fail("unexpected end of the expression")
    if (t == "(") {
        p++; v = pexpr()
        if (err == "") { if (tk[p] != ")") return fail("missing )"); p++ }
        return v
    }
    if (t == "ans") { p++; return ans }
    if (t ~ /^[0-9.]/) { p++; return t + 0 }
    return fail("unexpected " t)
}
BEGIN {
    s = ENVIRON["KZ_EXPR"]; ans = ENVIRON["KZ_ANS"] + 0; n = length(s)
    if (n > 200) { print "err\ttoo long"; exit }
    i = 1; nt = 0
    while (i <= n) {
        c = substr(s, i, 1)
        if (c == " ") { i++; continue }
        if (c ~ /[0-9.]/) {
            j = i; while (substr(s, j, 1) ~ /[0-9]/) j++
            if (substr(s, j, 1) == ".") { j++; while (substr(s, j, 1) ~ /[0-9]/) j++ }
            num = substr(s, i, j - i)
            if (num !~ /[0-9]/) { print "err\tunexpected ."; exit }
            tk[++nt] = num; i = j; continue
        }
        if (c ~ /[-+*\/^()%]/) { tk[++nt] = c; i++; continue }
        if (substr(s, i, 3) == "ans" && substr(s, i + 3, 1) !~ /[A-Za-z0-9_]/) { tk[++nt] = "ans"; i += 3; continue }
        print "err\tunexpected character"; exit
    }
    if (nt == 0) { print "empty"; exit }
    p = 1; v = pexpr()
    if (err == "" && p <= nt) fail("unexpected " tk[p])
    if (err == "" && (v != v || v > 1e15 || v < -1e15)) fail("the result is out of range")
    if (err != "") { print "err\t" err; exit }
    r = sprintf("%.2f", v)
    if (r == "-0.00") r = "0.00"
    print "ok\t" r
}'

# calc_eval EXPRESSION -> CALC_ST (ok, empty or err), CALC_RES, CALC_ERR.
# LC_ALL=C keeps the decimal point a point and makes awk see bytes, so any
# non-ASCII character is simply "unexpected".
calc_eval() {
    local out
    CALC_ST=err
    CALC_RES=""
    CALC_ERR="the calculator is unavailable"
    out=$(KZ_EXPR=$1 KZ_ANS=${CALC_ANS:-0} LC_ALL=C awk "$CALC_AWK" 2>/dev/null </dev/null) || return 0
    case $out in
        ok$'\t'*)
            CALC_ST=ok
            CALC_RES=${out#*$'\t'}
            CALC_ERR=""
            ;;
        err$'\t'*) CALC_ERR=${out#*$'\t'} ;;
        empty)
            CALC_ST=empty
            CALC_ERR=""
            ;;
    esac
}

calc_load() {
    local s n e r c
    CALC_S=()
    CALC_N=()
    CALC_E=()
    CALC_R=()
    CALC_ANS=0
    if [[ -f $CALC ]]; then
        while IFS=$'\t' read -r s n e r; do
            [[ $s == L || $s == R ]] && [[ -n $e && $r =~ ^-?[0-9]+\.[0-9]{2}$ ]] || continue
            CALC_S+=("$s")
            CALC_N+=("${n:--}")
            CALC_E+=("$e")
            CALC_R+=("$r")
        done <"$CALC"
    fi
    c=${#CALC_R[@]}
    ((c)) && CALC_ANS=${CALC_R[c - 1]}
    return 0
}

calc_save() {
    local i
    for i in "${!CALC_S[@]}"; do
        printf '%s\t%s\t%s\t%s\n' "${CALC_S[i]}" "${CALC_N[i]}" "${CALC_E[i]}" "${CALC_R[i]}"
    done | store_atomic "$CALC"
}

# calc_add SIDE NOTE EXPRESSION RESULT : appends, keeps the newest 200, sets ans.
calc_add() {
    local n d
    CALC_S+=("$1")
    CALC_N+=("${2//$'\t'/ }")
    CALC_E+=("${3//$'\t'/ }")
    CALC_R+=("$4")
    CALC_ANS=$4
    n=${#CALC_S[@]}
    if ((n > 200)); then
        d=$((n - 200))
        CALC_S=("${CALC_S[@]:d}")
        CALC_N=("${CALC_N[@]:d}")
        CALC_E=("${CALC_E[@]:d}")
        CALC_R=("${CALC_R[@]:d}")
    fi
}

calc_remove() { # index
    local c
    unset "CALC_S[$1]" "CALC_N[$1]" "CALC_E[$1]" "CALC_R[$1]"
    CALC_S=("${CALC_S[@]}")
    CALC_N=("${CALC_N[@]}")
    CALC_E=("${CALC_E[@]}")
    CALC_R=("${CALC_R[@]}")
    c=${#CALC_R[@]}
    CALC_ANS=0
    ((c)) && CALC_ANS=${CALC_R[c - 1]}
    return 0
}
