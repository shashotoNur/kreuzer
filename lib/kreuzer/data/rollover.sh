# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# data/rollover.sh - spread a month's leftover or overspend over later months
#
# Depends on : data/store.sh (ROLL BUDG QUOTAS store_months store_atomic)
# Provides   : rollover_calc rollover_adj rollover_get rollover_set
# Out-vars   : RINST RRES RBASE RADJ RN RFILES
#
# meta/rollover.tsv columns: month, target (T for the total budget, or a
# category id), months. One line is one decision: the result of that month for
# that target is paid out in N equal installments over the N months after it.
# Nothing here is written to the budget or quota records. Installments are
# always computed from the files, so editing an old entry updates every later
# month.
#
# Result of a month = (base + installments received) - spent, both taken
# before any clamping, so a deduction too large to fit stays owed and shows up
# in that month's result. Installments are integer cents: the remainder goes
# to the first one.

RINST=0; RRES=0; RBASE=0; RADJ=0; RN=0; RFILES=()

# rollover_min TARGET -> RMIN : the earliest month with a decision for TARGET
# (empty when there is none). Months before it cannot affect any installment.
rollover_min() {
  RMIN=""
  [[ -s $ROLL ]] || return 0
  RMIN=$(awk -F'\t' -v t="$1" '$2 == t && $3 > 0 && (m == "" || $1 < m) { m = $1 } END { print m }' "$ROLL")
}

# rollover_files MONTH excl|incl MINMONTH -> RFILES : month files from MINMONTH
# up to (or through) MONTH.
rollover_files() {
  local f b
  RFILES=()
  while IFS= read -r f; do
    b=${f##*/}; b=${b%.tsv}
    [[ $b < $3 ]] && continue
    if [[ $b < $1 ]] || [[ $2 == incl && $b == "$1" ]]; then RFILES+=("$f"); fi
  done < <(store_months)
}

# rollover_calc MONTH TARGET 0|1 -> RINST (installment due in MONTH) and, with 1
# as the last argument, RRES (the result of MONTH) and RBASE (its base budget).
rollover_calc() {
  local out incl=excl
  [[ $3 == 1 ]] && incl=incl
  rollover_min "$2"; rollover_files "$1" "$incl" "${RMIN:-$1}"
  out=$(awk -F'\t' -v target="$2" -v x="$1" -v res="$3" '
    function mi(s) { return substr(s, 1, 4) * 12 + substr(s, 6, 2) - 1 }
    function ms(i) { return sprintf("%04d-%02d", int(i / 12), i % 12 + 1) }
    function base(m,   k, best, v) {
      best = ""; v = 0
      if (target == "T") { for (k in bud) if (k <= m && k > best) { best = k; v = bud[k] } }
      else { for (k in quo) if (k <= m && k > best) { best = k; v = quo[k] } }
      return v }
    FILENAME == ARGV[1] { if (target == "T" && $1 != "") bud[$1] = $2; next }
    FILENAME == ARGV[2] { if (target != "T" && $2 == target) quo[$1] = $3; next }
    FILENAME == ARGV[3] { if ($2 == target && $3 > 0) rn[$1] = $3 + 0; next }
    $4 == "E" && $10 !~ /^[0-9]+$/ && (target == "T" || $6 == target) { sp[substr($2, 1, 7)] += $5 }
    END {
      xi = mi(x); start = xi
      for (k in rn) if (mi(k) < start) start = mi(k)
      for (i = start; i < xi; i++) {
        m = ms(i); r = base(m) + inst[i] - sp[m]
        if (m in rn) {
          n = rn[m]; q = int(r / n); rem = r - q * n
          for (j = 1; j <= n; j++) inst[i + j] += q + (j == 1 ? rem : 0)
        }
      }
      out = inst[xi] + 0
      if (res) print out, base(x) + out - sp[x], base(x); else print out
    }' "$BUDG" "$QUOTAS" "$ROLL" "${RFILES[@]}")
  read -r RINST RRES RBASE <<<"$out"
}

# rollover_adj MONTH TARGET -> RADJ : what earlier decisions add to (or take
# from) this month's budget or quota. Costs nothing when none apply.
rollover_adj() {
  RADJ=0
  [[ -s $ROLL ]] || return 0
  awk -F'\t' -v m="$1" -v t="$2" '$1 < m && $2 == t { f = 1 } END { exit !f }' "$ROLL" || return 0
  rollover_calc "$1" "$2" 0
  RADJ=${RINST:-0}
}

# rollover_get MONTH TARGET -> RN (0 when there is no decision)
rollover_get() {
  RN=0
  if [[ -s $ROLL ]]; then RN=$(awk -F'\t' -v m="$1" -v t="$2" '$1 == m && $2 == t { print $3; exit }' "$ROLL"); fi
  RN=${RN:-0}
}

# rollover_set MONTH TARGET N : one line per month and target; 0 removes it.
rollover_set() {
  [[ -f $ROLL ]] || : >"$ROLL"
  awk -F'\t' -v m="$1" -v t="$2" '!($1 == m && $2 == t)' "$ROLL" | store_atomic "$ROLL"
  (($3 > 0)) && printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$ROLL"
  return 0
}