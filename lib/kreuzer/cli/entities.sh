# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/entities.sh - kreuzer category|wallet|budget|trash commands
#
# Depends on : cli/args.sh, domain/service.sh, domain/totals.sh, domain/balances.sh
# Provides   : cli_category_* cli_wallet_* cli_budget_* cli_trash_*

# ------------------------------------------------------------------ categories
cli_category_list() {
    local m line id kd nm sp q
    cli_month
    m=$CLI_MONTH
    totals_load_categories "$m"
    {
        printf 'id\tkind\tname\tquota\tspent\n'
        for line in "${CS[@]}"; do
            IFS=$'\t' read -r id kd nm sp q <<<"$line"
            if [[ $kd == I ]]; then kd=income; else kd=expense; fi
            cli_money_out "$sp"
            sp=$CLI_AMT
            if ((q > 0)); then
                cli_money_out "$q"
                q=$CLI_AMT
            else q=-; fi
            printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$kd" "$nm" "$q" "$sp"
        done
    } | cli_emit
}

cli_category_add() {
    local kind
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing category name"
    if [[ -n ${OPT[income]:-} && -n ${OPT[expense]:-} ]]; then cli_usage_err "give only one of --income and --expense"; fi
    if [[ -n ${OPT[income]:-} ]]; then kind=I; elif [[ -n ${OPT[expense]:-} ]]; then
        kind=E
    else cli_usage_err "give --income or --expense"; fi
    svc_category_add "$kind" "${ARGS[0]}" || cli_fail "$SVC_ERR"
    echo "added category $NID"
}

cli_category_rename() {
    [[ -n ${ARGS[0]:-} && -n ${ARGS[1]:-} ]] || cli_usage_err "usage: category rename CATEGORY NEW_NAME"
    svc_find_category "${ARGS[0]}" || cli_fail "$SVC_ERR"
    svc_category_rename "$SVC_ID" "${ARGS[1]}" || cli_fail "$SVC_ERR"
    echo "renamed"
}

cli_category_set_quota() {
    local cur=0 line id kd nm sp q m new cid
    [[ -n ${ARGS[0]:-} && -n ${ARGS[1]:-} ]] || cli_usage_err "usage: category set-quota CATEGORY AMOUNT (0 removes the quota)"
    svc_find_category "${ARGS[0]}" || cli_fail "$SVC_ERR"
    cid=$SVC_ID
    svc_parse_amount "${ARGS[1]}" || cli_fail "$SVC_ERR"
    new=$PM
    printf -v m '%(%Y-%m)T' -1
    totals_load_categories "$m"
    for line in "${CS[@]}"; do
        IFS=$'\t' read -r id kd nm sp q <<<"$line"
        [[ $id == "$cid" ]] && cur=$q
    done
    if ((cur > 0 && new != cur)); then cli_confirm "Changing a quota is discouraged: it blurs month comparisons. Change anyway?"; fi
    svc_category_quota "$cid" "$new" || cli_fail "$SVC_ERR"
    echo "quota set from $m on"
    alerts_quota_budget "$m"
    cli_alerts
}

cli_category_delete() {
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing category"
    svc_find_category "${ARGS[0]}" || cli_fail "$SVC_ERR"
    cli_confirm "Move category '$SVC_NAME' to the trash? Its transactions will show DELETED until it is restored."
    svc_category_delete "$SVC_ID" || cli_fail "$SVC_ERR"
    echo "moved to the trash"
}

# ------------------------------------------------------------------ wallets
cli_wallet_list() {
    local line id nm b lo up
    balances_load
    {
        printf 'id\tname\tbalance\tlower\tupper\n'
        for line in "${WB[@]}"; do
            IFS=$'\t' read -r id nm b lo up <<<"$line"
            cli_money_out "$b"
            b=$CLI_AMT
            if [[ $lo != - ]]; then
                cli_money_out "$lo"
                lo=$CLI_AMT
            fi
            if [[ $up != - ]]; then
                cli_money_out "$up"
                up=$CLI_AMT
            fi
            printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$nm" "$b" "$lo" "$up"
        done
    } | cli_emit
}

# cli_bound TEXT -> PM or CLI_B="-" : an optional signed amount; none clears it.
cli_bound() {
    case ${1,,} in
        "" | none | -) CLI_B=- ;;
        *)
            svc_parse_amount_signed "$1" || cli_fail "$SVC_ERR"
            CLI_B=$PM
            ;;
    esac
}

cli_wallet_add() {
    local open=0 od lo=- up=-
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing wallet name"
    if [[ -n ${OPT[open]:-} ]]; then
        svc_parse_amount_signed "${OPT[open]}" || cli_fail "$SVC_ERR"
        open=$PM
    fi
    svc_parse_date "${OPT[open-date]:-today}" || cli_fail "$SVC_ERR"
    od=$SVC_DATE
    if [[ -n ${OPT[lower]:-} ]]; then
        cli_bound "${OPT[lower]}"
        lo=$CLI_B
    fi
    if [[ -n ${OPT[upper]:-} ]]; then
        cli_bound "${OPT[upper]}"
        up=$CLI_B
    fi
    svc_wallet_add "${ARGS[0]}" "$open" "$od" "$lo" "$up" || cli_fail "$SVC_ERR"
    echo "added wallet $NID"
}

cli_wallet_edit() {
    local id nm open od lo up
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing wallet"
    [[ ${OPT[name]+x}${OPT[open]+x}${OPT[open-date]+x}${OPT[lower]+x}${OPT[upper]+x} ]] ||
        cli_usage_err "nothing to change (use --name, --open, --open-date, --lower or --upper)"
    svc_find_wallet "${ARGS[0]}" || cli_fail "$SVC_ERR"
    id=$SVC_ID
    wallet_get "$id" || cli_fail "no wallet $id"
    nm=$WG_NAME
    open=$WG_OPEN
    od=$WG_DATE
    lo=$WG_LO
    up=$WG_UP
    [[ -n ${OPT[name]+x} ]] && nm=${OPT[name]}
    if [[ -n ${OPT[open]+x} ]]; then
        svc_parse_amount_signed "${OPT[open]}" || cli_fail "$SVC_ERR"
        open=$PM
    fi
    if [[ -n ${OPT[open-date]+x} ]]; then
        svc_parse_date "${OPT[open-date]}" || cli_fail "$SVC_ERR"
        od=$SVC_DATE
    fi
    if [[ -n ${OPT[lower]+x} ]]; then
        cli_bound "${OPT[lower]}"
        lo=$CLI_B
    fi
    if [[ -n ${OPT[upper]+x} ]]; then
        cli_bound "${OPT[upper]}"
        up=$CLI_B
    fi
    svc_wallet_update "$id" "$nm" "$open" "$od" "$lo" "$up" || cli_fail "$SVC_ERR"
    echo "updated wallet $id"
}

cli_wallet_delete() {
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing wallet"
    svc_find_wallet "${ARGS[0]}" || cli_fail "$SVC_ERR"
    cli_confirm "Move wallet '$SVC_NAME' to the trash? Its transactions will show DELETED until it is restored."
    svc_wallet_delete "$SVC_ID" || cli_fail "$SVC_ERR"
    echo "moved to the trash"
}

# ------------------------------------------------------------------ budget

cli_budget_set() {
    local new cur
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "usage: budget set AMOUNT [--month YYYY-MM] (0 removes the budget)"
    svc_parse_amount "${ARGS[0]}" || cli_fail "$SVC_ERR"
    new=$PM
    cli_month
    budget_base_month "$CLI_MONTH"
    cur=$BUD
    if ((cur > 0 && new != cur)); then cli_confirm "Changing the budget is discouraged: it blurs month comparisons. Change anyway?"; fi
    svc_budget_set "$CLI_MONTH" "$new" || cli_fail "$SVC_ERR"
    echo "budget set from $CLI_MONTH on"
    alerts_quota_budget "$CLI_MONTH"
    cli_alerts
}

cli_budget_show() {
    local b base radj=0
    cli_month
    budget_base_month "$CLI_MONTH"
    base=$BUD
    b=$base
    if ((base > 0)); then
        rollover_adj "$CLI_MONTH" T
        radj=$RADJ
        b=$((base + radj))
        ((b < 1)) && b=1
    fi
    totals_month "$CLI_MONTH"
    {
        printf 'field\tvalue\n'
        printf 'month\t%s\n' "$CLI_MONTH"
        if ((base > 0)); then
            cli_money_out "$b"
            printf 'budget\t%s\n' "$CLI_AMT"
        else printf 'budget\t-\n'; fi
        if ((base > 0 && radj != 0)); then
            cli_money_out "$base"
            printf 'base\t%s\n' "$CLI_AMT"
            cli_money_out "$radj"
            printf 'rollover\t%s\n' "$CLI_AMT"
        fi
        cli_money_out "$EXP"
        printf 'spent\t%s\n' "$CLI_AMT"
        cli_money_out "$INC"
        printf 'income\t%s\n' "$CLI_AMT"
        if ((base > 0)); then
            if ((EXP <= b)); then
                cli_money_out $((b - EXP))
                printf 'unused\t%s\n' "$CLI_AMT"
            else
                cli_money_out $((EXP - b))
                printf 'over\t%s\n' "$CLI_AMT"
            fi
        fi
    } | cli_emit
}

# budget rollover MONTH MONTHS [--category X] : 0 removes the decision.
cli_budget_rollover() {
    local target=T
    [[ -n ${ARGS[0]:-} && -n ${ARGS[1]:-} ]] || cli_usage_err "usage: budget rollover MONTH MONTHS [--category CATEGORY] (MONTHS 0 undoes it)"
    if [[ -n ${OPT[category]:-} ]]; then
        svc_find_category "${OPT[category]}" E || cli_fail "$SVC_ERR"
        target=$SVC_ID
    fi
    svc_rollover_set "${ARGS[0]}" "$target" "${ARGS[1]}" || cli_fail "$SVC_ERR"
    echo "saved"
}

# ------------------------------------------------------------------ trash
cli_trash_list() {
    local row tid ts kind src r1 r2 r3 r4 r5 r6 r7 r8 r9 r10 d desc sg
    {
        printf 'id\tdeleted\ttype\titem\n'
        while IFS= read -r row; do
            IFS=$'\t' read -r tid ts kind src r1 r2 r3 r4 r5 r6 r7 r8 r9 r10 <<<"$row"
            printf -v d '%(%Y-%m-%d %H:%M)T' "$ts"
            case $kind in
                T)
                    sg=$r5
                    [[ $r4 == E || $r4 == TO ]] && sg=$((-r5))
                    cli_money_out "$sg"
                    desc="${r2:8:2}/${r2:5:2}/${r2:0:4} $CLI_AMT"
                    [[ $r9 != - ]] && desc+=" $r9"
                    [[ -n $r10 && $r10 != - ]] && desc+=" (sub-entry of $r10)"
                    [[ $r8 != - ]] && desc+=" (transfer)"
                    kind=transaction
                    ;;
                C)
                    desc=$r3
                    kind=category
                    ;;
                W)
                    desc=$r2
                    kind=wallet
                    ;;
                S)
                    desc="$r6 every $r8 $r7"
                    kind=schedule
                    ;;
            esac
            printf '%s\t%s\t%s\t%s\n' "$tid" "$d" "$kind" "$desc"
        done < <(sort -t$'\t' -k2,2nr "$TRASH")
    } | cli_emit
}

cli_trash_restore() {
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing trash id"
    svc_trash_restore "${ARGS[0]}" || cli_fail "$SVC_ERR"
    echo "restored"
}

cli_trash_purge() {
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing trash id"
    svc_trash_row "${ARGS[0]}" || cli_fail "$SVC_ERR"
    cli_confirm "Delete trash item ${ARGS[0]} forever (with any trashed sub-entries)?"
    svc_trash_purge "${ARGS[0]}" || cli_fail "$SVC_ERR"
    echo "deleted forever"
}

cli_trash_empty() {
    cli_confirm "Empty the whole trash? This cannot be undone."
    svc_trash_empty
    echo "trash emptied"
}
