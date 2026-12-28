# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# domain/balances.sh - wallet balances and net worth
#
# Depends on : data/store.sh, money_format
# Provides   : balances_load balances_get balances_name
# Globals    : WB NW NW_TXT WMAX
# Out-vars   : WBN WBB WBL WBU WNM
#
# meta/wallets.tsv columns: id, name, opening_cents, opening_date, lower, upper, sort_order
# WB rows: id, name, balance, lower, upper (sorted by sort_order)

# Balance = opening balance plus every movement on or after the opening date,
# children excluded. Per-file sums are cached by inode, size and mtime: writers
# only append or replace, so an unchanged key means unchanged content. The cache
# is dropped when the wallets file changes, as opening dates decide what counts.
declare -gA BAL_KEY=() BAL_SUM=()
BAL_WKEY=""

balances_load() {
    local -a mf chg=() wid=() wnm=() wop=() wlo=() wup=() wso=()
    local i s y name key f w k id nm op od lo up so b rows=""
    mapfile -t mf < <(store_months)
    key=$(stat -c '%i %s %.9Y' "$WALS" 2>/dev/null)
    if [[ $key != "$BAL_WKEY" ]]; then
        BAL_KEY=()
        BAL_SUM=()
        BAL_WKEY=$key
    fi
    while IFS=$'\t' read -r id nm op od lo up so; do
        [[ -n $id ]] || continue
        wid+=("$id")
        wnm+=("$nm")
        wop+=("$op")
        wlo+=("$lo")
        wup+=("$up")
        wso+=("$so")
    done <"$WALS"
    if ((${#mf[@]})); then
        while read -r i s y name; do
            key="$i $s $y"
            [[ ${BAL_KEY["$name"]:-} == "$key" ]] || {
                chg+=("$name")
                BAL_KEY["$name"]=$key
            }
        done < <(stat -c '%i %s %.9Y %n' "${mf[@]}")
    fi
    if ((${#chg[@]})); then
        for f in "${chg[@]}"; do for id in "${wid[@]}"; do BAL_SUM["$f|$id"]=0; done; done
        while IFS=$'\t' read -r f w s; do BAL_SUM["$f|$w"]=$s; done < <(awk -F'\t' '
      FILENAME == ARGV[1] { if ($1 != "") od[$1] = $4; next }
      { w = $7; if (!(w in od) || $10 ~ /^[0-9]+$/ || $2 < od[w]) next
          d = $5; if ($4 == "E" || $4 == "TO") d = -d; t[FILENAME SUBSEP w] += d }
      END { for (k in t) { split(k, a, SUBSEP); print a[1] "\t" a[2] "\t" t[k] } }' "$WALS" "${chg[@]}")
    fi
    for k in "${!wid[@]}"; do
        id=${wid[k]}
        b=${wop[k]}
        for f in "${mf[@]}"; do
            s=${BAL_SUM["$f|$id"]:-0}
            b=$((b + s))
        done
        rows+="${wso[k]}"$'\t'"$id"$'\t'"${wnm[k]}"$'\t'"$b"$'\t'"${wlo[k]}"$'\t'"${wup[k]}"$'\n'
    done
    WB=()
    [[ -n $rows ]] && mapfile -t WB < <(printf '%s' "$rows" | sort -t$'\t' -k1,1n -k2,2n | cut -f2-)
    NW=0
    WMAX=1
    local line
    for line in "${WB[@]}"; do
        IFS=$'\t' read -r id nm b lo up <<<"$line"
        NW=$((NW + b))
        ((b > WMAX)) && WMAX=$b
    done
    money_format "$NW"
    NW_TXT=$M
}

# balances_get ID -> WBN WBB WBL WBU (name, balance, lower, upper); status 1 if unknown.
balances_get() {
    local l id
    for l in "${WB[@]}"; do
        IFS=$'\t' read -r id WBN WBB WBL WBU <<<"$l"
        [[ $id == "$1" ]] && return 0
    done
    WBN=""
    return 1
}

# balances_name ID -> WNM (wallet name only)
balances_name() {
    local l id x
    WNM=""
    for l in "${WB[@]}"; do
        IFS=$'\t' read -r id x _ <<<"$l"
        [[ $id == "$1" ]] && {
            WNM=$x
            return 0
        }
    done
    return 1
}
