# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/tx.sh - kreuzer tx add|transfer|list|show|edit|delete
#
# Depends on : cli/args.sh, domain/service.sh, data/transactions.sh, data/trash.sh
# Provides   : cli_tx_add cli_tx_transfer cli_tx_list cli_tx_show cli_tx_edit cli_tx_delete

cli_tx_add() {
    local kind cat="" wal="" d="" t note=- par=${OPT[parent]:--} cents
    if [[ -n ${OPT[income]:-} && -n ${OPT[expense]:-} ]]; then cli_usage_err "give only one of --income and --expense"; fi
    if [[ -n ${OPT[income]:-} ]]; then kind=I; elif [[ -n ${OPT[expense]:-} ]]; then
        kind=E
    else cli_usage_err "give --income or --expense"; fi
    [[ -n ${OPT[amount]:-} ]] || cli_usage_err "missing --amount"
    svc_parse_amount "${OPT[amount]}" || cli_fail "$SVC_ERR"
    cents=$PM
    [[ $par == none ]] && par=-
    svc_parse_time "${OPT[time]:-}" || cli_fail "$SVC_ERR"
    t=$SVC_TIME
    if [[ -n ${OPT[note]:-} ]]; then
        svc_clean_note "${OPT[note]}"
        note=$SVC_NOTE
    fi
    if [[ $par == - ]]; then
        [[ -n ${OPT[category]:-} && -n ${OPT[wallet]:-} ]] || cli_usage_err "--category and --wallet are required (or --parent)"
        svc_find_category "${OPT[category]}" "$kind" || cli_fail "$SVC_ERR"
        cat=$SVC_ID
        svc_find_wallet "${OPT[wallet]}" || cli_fail "$SVC_ERR"
        wal=$SVC_ID
        svc_parse_date "${OPT[date]:-today}" || cli_fail "$SVC_ERR"
        d=$SVC_DATE
    elif [[ -n ${OPT[category]:-} ]]; then
        svc_find_category "${OPT[category]}" "$kind" || cli_fail "$SVC_ERR"
        cat=$SVC_ID
    fi
    svc_tx_add "$kind" "$cents" "$cat" "$wal" "$d" "$t" "$note" "$par" || cli_fail "$SVC_ERR"
    echo "added transaction $NID"
    alerts_check "$SVC_MONTH" "$SVC_CAT" "$SVC_WAL" "" "$kind"
    cli_alerts
}

cli_tx_transfer() {
    local cents from to fee=0 d t note=-
    [[ -n ${OPT[amount]:-} && -n ${OPT[from-wallet]:-} && -n ${OPT[to-wallet]:-} ]] ||
        cli_usage_err "a transfer needs --amount, --from-wallet and --to-wallet"
    svc_parse_amount "${OPT[amount]}" || cli_fail "$SVC_ERR"
    cents=$PM
    svc_find_wallet "${OPT[from-wallet]}" || cli_fail "$SVC_ERR"
    from=$SVC_ID
    svc_find_wallet "${OPT[to-wallet]}" || cli_fail "$SVC_ERR"
    to=$SVC_ID
    if [[ -n ${OPT[fee]:-} ]]; then
        svc_parse_amount "${OPT[fee]}" || cli_fail "$SVC_ERR"
        fee=$PM
    fi
    svc_parse_date "${OPT[date]:-today}" || cli_fail "$SVC_ERR"
    d=$SVC_DATE
    svc_parse_time "${OPT[time]:-}" || cli_fail "$SVC_ERR"
    t=$SVC_TIME
    if [[ -n ${OPT[note]:-} ]]; then
        svc_clean_note "${OPT[note]}"
        note=$SVC_NOTE
    fi
    svc_transfer_add "$cents" "$from" "$to" "$fee" "$d" "$t" "$note" || cli_fail "$SVC_ERR"
    echo "added transfer"
    if ((fee > 0)); then alerts_check "$SVC_MONTH" "$FEEC" "$from" "$to" E; else alerts_check "$SVC_MONTH" "" "$from" "$to" T; fi
    cli_alerts
}

cli_tx_list() {
    local row id dt kind cents cat wal note tr cid wid par d t sg cfil="" wfil="" m
    local -a files
    tx_filter_clear
    if [[ -n ${OPT[category]:-} ]]; then
        svc_find_category "${OPT[category]}" || cli_fail "$SVC_ERR"
        cfil=$SVC_ID
    fi
    if [[ -n ${OPT[wallet]:-} ]]; then
        svc_find_wallet "${OPT[wallet]}" || cli_fail "$SVC_ERR"
        wfil=$SVC_ID
    fi
    if [[ -n ${OPT[min]:-} ]]; then
        svc_parse_amount "${OPT[min]}" || cli_fail "$SVC_ERR"
        F_MIN=$PM
    fi
    if [[ -n ${OPT[max]:-} ]]; then
        svc_parse_amount "${OPT[max]}" || cli_fail "$SVC_ERR"
        F_MAX=$PM
    fi
    if [[ -n ${OPT[since]:-} ]]; then
        svc_parse_date "${OPT[since]}" || cli_fail "$SVC_ERR"
        F_FROM=$SVC_DATE
    fi
    if [[ -n ${OPT[until]:-} ]]; then
        svc_parse_date "${OPT[until]}" || cli_fail "$SVC_ERR"
        F_TO=$SVC_DATE
    fi
    [[ -n ${OPT[text]:-} ]] && F_TEXT=${OPT[text]}
    [[ -n ${OPT[children]:-} ]] && F_CHILDREN=1
    if [[ -n ${OPT[month]:-} || -z $F_FROM$F_TO ]]; then
        cli_month
        m=$CLI_MONTH
        [[ -f $DATA/$m.tsv ]] && files=("$DATA/$m.tsv") || files=()
    else
        mapfile -t files < <(store_months)
    fi
    TXSORT="date"
    TXREV=0
    if ((${#files[@]})); then tx_load "${files[@]}"; else TX=(); fi
    {
        printf 'id\tdate\ttime\tkind\tamount\tcategory\twallet\tparent\tnote\n'
        for row in "${TX[@]}"; do
            par=""
            IFS=$'\t' read -r id dt kind cents cat wal note tr cid wid par <<<"$row"
            [[ -n $cfil && $cid != "$cfil" ]] && continue
            [[ -n $wfil && $wid != "$wfil" ]] && continue
            d=${dt%% *}
            t=${dt#* }
            sg=$cents
            [[ $kind == E || $kind == TO ]] && sg=$((-cents))
            cli_money_out "$sg"
            [[ ${OPT[format]:-table} != table ]] || d="${d:8:2}/${d:5:2}/${d:0:4}"
            printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$d" "$t" "$kind" "$CLI_AMT" "$cat" "$wal" "${par:--}" "$note"
        done
    } | cli_emit
}

cli_tx_show() {
    local id=${ARGS[0]:-} file kind d t note par cents cid wid cat wal kw n sum left line amt nt
    [[ -n $id ]] || cli_usage_err "missing transaction id"
    svc_tx_load "$id" || cli_fail "$SVC_ERR"
    file=$TF_FILE
    kind=${TF[3]}
    d=${TF[1]}
    t=${TF[2]}
    cents=${TF[4]}
    cid=${TF[5]}
    wid=${TF[6]}
    note=${TF[8]}
    par=${TF[9]}
    cat=$(awk -F'\t' -v i="$cid" '$1==i { print $3; f = 1 } END { if (!f) print (i == "-" ? "-" : "DELETED") }' "$CATS")
    wal=$(awk -F'\t' -v i="$wid" '$1==i { print $2; f = 1 } END { if (!f) print "DELETED" }' "$WALS")
    case $kind in I) kw=income ;; E) kw=expense ;; TO) kw="transfer out" ;; *) kw="transfer in" ;; esac
    money_format "$cents"
    printf '%-10s%s\n%-10s%s\n%-10s%s\n%-10s%s\n%-10s%s\n%-10s%s %s\n%-10s%s\n%-10s%s\n' \
        id "$id" kind "$kw" amount "$M" category "$cat" wallet "$wal" date "${d:8:2}/${d:5:2}/${d:0:4}" "$t" note "$note" parent "$par"
    if [[ ${TF[7]} == - ]]; then
        tx_children_sum "$file" "$id"
        n=$TC_N
        sum=$TC_SUM
        if ((n > 0)); then
            left=$((cents - sum))
            money_format "$left"
            printf 'sub-entries: %s, %s left\n' "$n" "$M"
            while IFS=$'\t' read -r line amt nt; do
                money_format "$amt"
                printf '  %s  %s  %s\n' "$line" "$M" "$nt"
            done < <(awk -F'\t' -v root="$id" '
        { amt[$1] = $5; note[$1] = $9; par[$1] = $10; ord[++n] = $1 }
        function walk(p, d,   i, k) {
            for (i = 1; i <= n; i++) { k = ord[i]
                if (par[k] == p) { printf "%s%s\t%s\t%s\n", sprintf("%*s", d * 2 - 2, ""), k, amt[k], note[k]; walk(k, d + 1) } } }
        END { walk(root, 1) }' "$file")
        fi
    fi
}

cli_tx_edit() {
    local id=${ARGS[0]:-} cents="" cat="" wal="" d="" t="" note="" par="" kind
    [[ -n $id ]] || cli_usage_err "missing transaction id"
    [[ ${OPT[amount]+x}${OPT[category]+x}${OPT[wallet]+x}${OPT[date]+x}${OPT[time]+x}${OPT[note]+x}${OPT[parent]+x} ]] ||
        cli_usage_err "nothing to change (use --amount, --category, --wallet, --date, --time, --note or --parent)"
    svc_tx_load "$id" || cli_fail "$SVC_ERR"
    kind=${TF[3]}
    [[ $kind == I || $kind == E ]] || cli_fail "entry $id belongs to a transfer; delete it and add it again"
    if [[ -n ${OPT[amount]+x} ]]; then
        svc_parse_amount "${OPT[amount]}" || cli_fail "$SVC_ERR"
        cents=$PM
    fi
    if [[ -n ${OPT[category]+x} ]]; then
        svc_find_category "${OPT[category]}" "$kind" || cli_fail "$SVC_ERR"
        cat=$SVC_ID
    fi
    if [[ -n ${OPT[wallet]+x} ]]; then
        svc_find_wallet "${OPT[wallet]}" || cli_fail "$SVC_ERR"
        wal=$SVC_ID
    fi
    if [[ -n ${OPT[date]+x} ]]; then
        svc_parse_date "${OPT[date]}" || cli_fail "$SVC_ERR"
        d=$SVC_DATE
    fi
    if [[ -n ${OPT[time]+x} ]]; then
        svc_parse_time "${OPT[time]}" || cli_fail "$SVC_ERR"
        t=$SVC_TIME
    fi
    if [[ -n ${OPT[note]+x} ]]; then
        svc_clean_note "${OPT[note]}"
        note=$SVC_NOTE
    fi
    if [[ -n ${OPT[parent]+x} ]]; then
        par=${OPT[parent]}
        [[ $par == none ]] && par=-
    fi
    svc_tx_edit "$id" "$cents" "$cat" "$wal" "$d" "$t" "$note" "$par" || cli_fail "$SVC_ERR"
    echo "updated transaction $id"
    alerts_check "$SVC_MONTH" "$SVC_CAT" "$SVC_WAL" "" "$kind"
    cli_alerts
}

cli_tx_delete() {
    local id=${ARGS[0]:-} n=1 d tr msg ids
    local -a w
    [[ -n $id ]] || cli_usage_err "missing transaction id"
    svc_tx_load "$id" || cli_fail "$SVC_ERR"
    d=${TF[1]}
    tr=${TF[7]}
    msg="Move entry $id to the trash?"
    if [[ $tr == - ]]; then
        ids=$(tx_subtree_ids "$TF_FILE" "$id")
        read -ra w <<<"$ids"
        n=${#w[@]}
        ((n > 1)) && msg="Move entry $id and its $((n - 1)) sub-entries to the trash?"
    else msg="Move this transfer, with its linked rows, to the trash?"; fi
    cli_confirm "$msg"
    trash_tx "$id" "$d" "$tr" || cli_fail "could not trash entry $id"
    echo "moved $TRASH_N row(s) to the trash"
}
