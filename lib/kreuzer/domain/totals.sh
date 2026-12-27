# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# domain/totals.sh - monthly totals and per-category spending against quotas
#
# Depends on : data/store.sh, data/budget.sh
# Provides   : totals_load_categories totals_month totals_quota_sum
# Globals    : CS
# Out-vars   : INC EXP QS
#
# CS rows: id, kind, name, spent, quota (sorted by sort_order)
# Only I and E rows count here. Transfer legs and transfer fees are separate
# kinds or categories, so moving money between wallets never inflates income
# or expenses.

totals_load_categories() { # month -> CS
  local f="$DATA/$1.tsv"; [[ -f $f ]] || f=/dev/null
  mapfile -t CS < <(awk -F'\t' -v OFS='\t' -v m="$1" '
    FILENAME==ARGV[1] { if ($1=="") next; kind[$1]=$2; nm[$1]=$3; so[$1]=$4; next }
    FILENAME==ARGV[2] { if ($1<=m && (!($2 in qe) || $1>=qe[$2])) { qe[$2]=$1; q[$2]=$3 } next }
    ($4=="I" || $4=="E") && $10 !~ /^[0-9]+$/ { s[$6]+=$5 }
    END { for (c in kind) print so[c], c, kind[c], nm[c], s[c]+0, q[c]+0 }' "$CATS" "$QUOTAS" "$f" |
    sort -t$'\t' -k1,1n -k2,2n | cut -f2-)
  totals_apply_rollover "$1"
}

totals_month() { # month -> INC EXP
  local f="$DATA/$1.tsv"; INC=0; EXP=0
  [[ -f $f ]] || return 0
  read -r INC EXP < <(awk -F'\t' '$4=="I" && $10 !~ /^[0-9]+$/ {i+=$5} $4=="E" && $10 !~ /^[0-9]+$/ {e+=$5} END{print i+0, e+0}' "$f")
}

# totals_quota_sum ARRAYNAME -> QS : total of expense quotas in a CS-shaped array.
# Takes the array by name so previews can pass their own copy without touching CS.
totals_quota_sum() {
  local -n _q=$1; local l id kd nm sp q
  QS=0
  for l in "${_q[@]}"; do
    IFS=$'\t' read -r id kd nm sp q <<<"$l"
    [[ $kd == E ]] && QS=$((QS + q))
  done
}

# Category quotas get the same adjustment as the total budget, for the
# categories that have a rollover decision in an earlier month.
totals_apply_rollover() { # month
  local -A rt=()
  local id i kd nm sp q
  [[ -s $ROLL ]] || return 0
  while IFS= read -r id; do rt[$id]=1; done < <(awk -F'\t' -v m="$1" '$1 < m && $2 != "T" { print $2 }' "$ROLL")
  ((${#rt[@]})) || return 0
  for i in "${!CS[@]}"; do
    IFS=$'\t' read -r id kd nm sp q <<<"${CS[i]}"
    [[ -n ${rt[$id]:-} ]] && ((q > 0)) || continue
    rollover_adj "$1" "$id"
    q=$((q + RADJ)); ((q < 1)) && q=1
    CS[i]="$id"$'\t'"$kd"$'\t'"$nm"$'\t'"$sp"$'\t'"$q"
  done
}

# totals_history -> ROWS_DATA ("month budget spent income", newest first).
# One awk pass for every month. The effective budget is worked out the same way
# as budget_for_month plus rollover_calc, but for all months at once: walk the
# months in order, take each decision's result (budget with installments minus
# spending, before clamping) and spread it over the following months. The
# budget and rollover files are read in BEGIN, so a missing file is just empty.
totals_history() {
  local -a mf
  mapfile -t mf < <(store_months)
  ((${#mf[@]})) || mf=(/dev/null)
  mapfile -t ROWS_DATA < <(awk -F'\t' -v OFS='\t' -v bf="$BUDG" -v rf="$ROLL" -v cur="$MONTH" '
    function mi(s) { return substr(s, 1, 4) * 12 + substr(s, 6, 2) - 1 }
    function ms(i) { return sprintf("%04d-%02d", int(i / 12), i % 12 + 1) }
    function base(m,   k, best, v) { best = ""; v = 0; for (k in bud) if (k <= m && k > best) { best = k; v = bud[k] } return v }
    BEGIN {
      while ((getline l < bf) > 0) { split(l, a, "\t"); if (a[1] != "") { bud[a[1]] = a[2] + 0; mon[a[1]] = 1 } }
      while ((getline l < rf) > 0) { split(l, a, "\t"); if (a[2] == "T" && a[3] + 0 > 0) rn[a[1]] = a[3] + 0 }
      mon[cur] = 1
    }
    {
      m = FILENAME; sub(/.*\//, "", m); sub(/\.tsv$/, "", m)
      if (m ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]$/) mon[m] = 1
      if ($1 != "" && $10 !~ /^[0-9]+$/) { if ($4 == "E") ex[m] += $5; else if ($4 == "I") inc[m] += $5 }
    }
    END {
      maxi = 0; start = -1
      for (m in mon) if (mi(m) > maxi) maxi = mi(m)
      for (m in rn) if (start < 0 || mi(m) < start) start = mi(m)
      if (start >= 0) for (i = start; i <= maxi; i++) {
        m = ms(i); r = base(m) + inst[i] - ex[m]
        if (m in rn) { n = rn[m]; q = int(r / n); rem = r - q * n; for (j = 1; j <= n; j++) inst[i + j] += q + (j == 1 ? rem : 0) }
      }
      for (m in mon) { b = base(m); if (b > 0) { b += inst[mi(m)]; if (b < 1) b = 1 } print m, b, ex[m] + 0, inc[m] + 0 }
    }' "${mf[@]}" | sort -r)
}