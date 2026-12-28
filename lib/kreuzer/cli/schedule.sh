# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/schedule.sh - kreuzer schedule list|add|edit|delete|confirm|skip|postpone, kreuzer due
#
# Depends on : cli/args.sh, domain/service.sh, data/schedule.sh
# Provides   : cli_schedule_* cli_due cli_names_load
# Globals    : CNAMES WNAMES

declare -gA CNAMES=() WNAMES=()

cli_names_load() {
    local id a b
    CNAMES=()
    WNAMES=()
    while IFS=$'\t' read -r id a b _; do [[ -n $id ]] && CNAMES[$id]=$b; done <"$CATS"
    while IFS=$'\t' read -r id a _; do [[ -n $id ]] && WNAMES[$id]=$a; done <"$WALS"
}

# cli_schedule_print next|due : list or due view, in the chosen format.
cli_schedule_print() {
    local today line kw sg dsp st
    local -a f
    printf -v today '%(%F)T' -1
    sched_scan "$1" "$today"
    if [[ $1 == due && ${#SCAN[@]} -eq 0 && ${OPT[format]:-table} == table ]]; then
        echo "nothing due"
        return 0
    fi
    cli_names_load
    {
        if [[ $1 == next ]]; then
            printf 'id\tkind\tamount\tcategory\twallet\tevery\tunit\tnext\tdays\tlead\tend\tnote\n'
        else printf 'id\tkind\tamount\tcategory\twallet\tdate\tdays\tstatus\tnote\n'; fi
        for line in "${SCAN[@]}"; do
            IFS=$'\t' read -ra f <<<"$line"
            if [[ ${f[1]} == I ]]; then
                kw=income
                sg=${f[2]}
            else
                kw=expense
                sg=$((-f[2]))
            fi
            cli_money_out "$sg"
            dsp=${f[12]}
            if [[ $dsp != - && ${OPT[format]:-table} == table ]]; then dsp="${dsp:8:2}/${dsp:5:2}/${dsp:0:4}"; fi
            if [[ $1 == next ]]; then
                printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "${f[0]}" "$kw" "$CLI_AMT" \
                    "${CNAMES[${f[3]}]:-DELETED}" "${WNAMES[${f[4]}]:-DELETED}" "${f[7]}" "${f[6]}" "$dsp" "${f[13]}" "${f[10]}" "${f[9]}" "${f[5]}"
            else
                if ((f[13] < 0)); then st=overdue; elif ((f[13] == 0)); then st=today; else st=upcoming; fi
                printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "${f[0]}" "$kw" "$CLI_AMT" \
                    "${CNAMES[${f[3]}]:-DELETED}" "${WNAMES[${f[4]}]:-DELETED}" "$dsp" "${f[13]}" "$st" "${f[5]}"
            fi
        done
    } | cli_emit
}

cli_schedule_list() { cli_schedule_print next; }

# Read-only, so it works while the interface is open.
cli_due() {
    cli_parse "$@" || cli_usage_err "$CLI_ERR"
    case ${OPT[format]:-table} in table | tsv | json) ;; *) cli_usage_err "unknown format '${OPT[format]}' (table, tsv or json)" ;; esac
    store_open_read
    cli_require_format
    cli_schedule_print due
}

cli_schedule_add() {
    local kind cents cat wal note=- start end=- lead
    if [[ -n ${OPT[income]:-} && -n ${OPT[expense]:-} ]]; then cli_usage_err "give only one of --income and --expense"; fi
    if [[ -n ${OPT[income]:-} ]]; then kind=I; elif [[ -n ${OPT[expense]:-} ]]; then
        kind=E
    else cli_usage_err "give --income or --expense"; fi
    [[ -n ${OPT[amount]:-} && -n ${OPT[category]:-} && -n ${OPT[wallet]:-} && -n ${OPT[every]:-} && -n ${OPT[unit]:-} ]] ||
        cli_usage_err "a schedule needs --amount, --category, --wallet, --every and --unit"
    svc_parse_amount "${OPT[amount]}" || cli_fail "$SVC_ERR"
    cents=$PM
    svc_find_category "${OPT[category]}" "$kind" || cli_fail "$SVC_ERR"
    cat=$SVC_ID
    svc_find_wallet "${OPT[wallet]}" || cli_fail "$SVC_ERR"
    wal=$SVC_ID
    svc_parse_date "${OPT[start]:-today}" || cli_fail "$SVC_ERR"
    start=$SVC_DATE
    if [[ -n ${OPT[end]:-} && ${OPT[end]} != none ]]; then
        svc_parse_date "${OPT[end]}" || cli_fail "$SVC_ERR"
        end=$SVC_DATE
    fi
    lead=${OPT[lead]:-1}
    if [[ -n ${OPT[note]:-} ]]; then
        svc_clean_note "${OPT[note]}"
        note=$SVC_NOTE
    fi
    svc_schedule_add "$kind" "$cents" "$cat" "$wal" "$note" "${OPT[unit],,}" "${OPT[every]}" "$start" "$end" "$lead" || cli_fail "$SVC_ERR"
    echo "added schedule $NID"
}

cli_schedule_edit() {
    local id=${ARGS[0]:-} cents="" cat="" wal="" note="" unit="" iv="" start="" end="" lead=""
    [[ -n $id ]] || cli_usage_err "missing schedule id"
    [[ ${OPT[amount]+x}${OPT[category]+x}${OPT[wallet]+x}${OPT[note]+x}${OPT[unit]+x}${OPT[every]+x}${OPT[start]+x}${OPT[end]+x}${OPT[lead]+x} ]] ||
        cli_usage_err "nothing to change (use --amount, --category, --wallet, --note, --unit, --every, --start, --end or --lead)"
    svc_schedule_load "$id" || cli_fail "$SVC_ERR"
    if [[ -n ${OPT[amount]+x} ]]; then
        svc_parse_amount "${OPT[amount]}" || cli_fail "$SVC_ERR"
        cents=$PM
    fi
    if [[ -n ${OPT[category]+x} ]]; then
        svc_find_category "${OPT[category]}" "${SC[1]}" || cli_fail "$SVC_ERR"
        cat=$SVC_ID
    fi
    if [[ -n ${OPT[wallet]+x} ]]; then
        svc_find_wallet "${OPT[wallet]}" || cli_fail "$SVC_ERR"
        wal=$SVC_ID
    fi
    if [[ -n ${OPT[note]+x} ]]; then
        svc_clean_note "${OPT[note]}"
        note=$SVC_NOTE
    fi
    [[ -n ${OPT[unit]+x} ]] && unit=${OPT[unit],,}
    [[ -n ${OPT[every]+x} ]] && iv=${OPT[every]}
    if [[ -n ${OPT[start]+x} ]]; then
        svc_parse_date "${OPT[start]}" || cli_fail "$SVC_ERR"
        start=$SVC_DATE
    fi
    if [[ -n ${OPT[end]+x} ]]; then
        if [[ ${OPT[end]} == none ]]; then end=-; else
            svc_parse_date "${OPT[end]}" || cli_fail "$SVC_ERR"
            end=$SVC_DATE
        fi
    fi
    [[ -n ${OPT[lead]+x} ]] && lead=${OPT[lead]}
    svc_schedule_edit "$id" "$cents" "$cat" "$wal" "$note" "$unit" "$iv" "$start" "$end" "$lead" || cli_fail "$SVC_ERR"
    echo "updated schedule $id"
}

cli_schedule_delete() {
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing schedule id"
    svc_schedule_load "${ARGS[0]}" || cli_fail "$SVC_ERR"
    cli_confirm "Move schedule ${ARGS[0]} to the trash? It can be restored there."
    svc_schedule_delete "${ARGS[0]}" || cli_fail "$SVC_ERR"
    echo "moved to the trash"
}

cli_schedule_confirm() {
    local id=${ARGS[0]:-} cents="" d=""
    [[ -n $id ]] || cli_usage_err "missing schedule id"
    if [[ -n ${OPT[amount]:-} ]]; then
        svc_parse_amount "${OPT[amount]}" || cli_fail "$SVC_ERR"
        cents=$PM
    fi
    if [[ -n ${OPT[date]:-} ]]; then
        svc_parse_date "${OPT[date]}" || cli_fail "$SVC_ERR"
        d=$SVC_DATE
    fi
    svc_schedule_confirm "$id" "$cents" "$d" || cli_fail "$SVC_ERR"
    date_display "$SC_BOOKED"
    echo "booked transaction $NID on $DMY"
    alerts_check "$SVC_MONTH" "$SVC_CAT" "$SVC_WAL" "" "${SC[1]}"
    cli_alerts
}

cli_schedule_skip() {
    [[ -n ${ARGS[0]:-} ]] || cli_usage_err "missing schedule id"
    svc_schedule_skip "${ARGS[0]}" || cli_fail "$SVC_ERR"
    date_display "${SN[12]}"
    echo "skipped $DMY"
}

cli_schedule_postpone() {
    [[ -n ${ARGS[0]:-} && -n ${ARGS[1]:-} ]] || cli_usage_err "usage: schedule postpone ID DATE"
    svc_parse_date "${ARGS[1]}" || cli_fail "$SVC_ERR"
    svc_schedule_postpone "${ARGS[0]}" "$SVC_DATE" || cli_fail "$SVC_ERR"
    date_display "$SVC_DATE"
    echo "postponed to $DMY"
}
