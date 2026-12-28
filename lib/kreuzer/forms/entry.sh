# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# forms/entry.sh - income and expense form (also sub-entries), shared form helpers
#
# Depends on : ui/form.sh, domain/service.sh, domain/alerts.sh, viz/entry.sh
# Provides   : entry_form entry_preview entry_validate entry_pick_wallet
#              entry_pick_categories entry_pick_income entry_pick_expense
#              entry_pick_parent entry_default_date entry_save_done
# Globals    : FKIND OLD_M OLD_AMT OLD_WAL OLD_ID OLD_PID FPAR LASTW EPN EPA
#
# Three modes share one form: add (top-level), add sub-entry (FPAR is the
# parent id) and edit (OLD_ID, with OLD_PID the parent it had: an id or "none").
# A sub-entry takes its date and wallet from its parent, so those two fields
# are read-only ("fixed") in its form. Forms never reload data themselves:
# after a write they call entry_save_done, which goes through refresh.

ENTRY_SCHED=""
ENTRY_PRE=()
FKIND=""
OLD_M=""
OLD_AMT=0
OLD_WAL=""
OLD_ID=""
OLD_PID="none"
FPAR=""
LASTW=""
EPN=none
EPA=""

# Pickers fill PICK with "id<TAB>label". Passed to form_field as pick:FN.
entry_pick_wallet() {
    local l id nm x
    PICK=()
    for l in "${WB[@]}"; do
        IFS=$'\t' read -r id nm x <<<"$l"
        PICK+=("$id"$'\t'"$nm")
    done
}
entry_pick_categories() {
    category_list "$1"
    PICK=("${CATL[@]}")
}
entry_pick_income() { entry_pick_categories I; }
entry_pick_expense() { entry_pick_categories E; }

# Candidates for the Parent field: same kind, same month file, not part of the
# entry's own subtree (that would make a loop), never transfer rows.
entry_pick_parent() {
    local f="$DATA/$OLD_M.tsv" ids id dt cents note
    PICK=("none"$'\t'"(none, top level)")
    [[ -f $f ]] || return 0
    ids=" $(tx_subtree_ids "$f" "$OLD_ID") "
    while IFS=$'\t' read -r id dt cents note; do
        [[ $ids == *" $id "* ]] && continue
        money_format "$cents"
        [[ $note == - ]] && note=""
        PICK+=("$id"$'\t'"$id  ${dt:8:2}/${dt:5:2}  $M  $note")
    done < <(awk -F'\t' -v k="$FKIND" '$4==k && $8=="-" { print $1 "\t" $2 "\t" $5 "\t" $9 }' "$f")
}

# Default date of a new entry: the viewed day on the Daily screen, otherwise
# today. Always shown for confirmation, never silently applied.
entry_default_date() { # -> DMY
    local t
    printf -v t '%(%F)T' -1
    if [[ $SCREEN == daily ]]; then
        date_display "$DAY"
    else
        date_display "$t"
    fi
}

# A save may land in a month other than the one on screen (the date field is
# free), so say where it went; otherwise the entry would seem to vanish.
entry_save_done() { # iso_date
    local m=${1:0:7} msg="Saved."
    [[ $m == "$MONTH" || $SCREEN == search || $SCREEN == daily ]] || msg="Saved in $m (not the month shown)."
    canvas_flash "$C_OK" "$msg"
    refresh
    widget_alerts
}

# entry_parent_now -> EPN : the parent the form currently describes, an id or "none".
entry_parent_now() {
    if [[ -n $FPAR ]]; then
        EPN=$FPAR
    elif [[ -n $OLD_ID ]]; then
        EPN=${FID[6]:-none}
    else
        EPN=none
    fi
}

# entry_parent_arg -> EPA : what svc_tx_edit expects ("" keeps, "-" detaches).
entry_parent_arg() {
    entry_parent_now
    if [[ $EPN == "$OLD_PID" ]]; then EPA=""; elif [[ $EPN == none ]]; then EPA=-; else EPA=$EPN; fi
}

# Live preview under the form. A sub-entry is part of its parent's amount, so it
# changes no total, balance or quota: only the room left in the parent is shown.
# When editing, only the change against the old values counts (OLD_*), and an
# entry that stops or starts being a sub-entry adds or removes its whole amount.
entry_preview() {
    local na=0 d l id kd nm sp q nb a b col msg="" oe=0 ne rem after lab
    entry_parent_now
    ENT_MONTH=$MONTH
    ENT_CAT=${FID[1]}
    ENT_WAL=${FID[2]}
    ENT_WAL2=""
    money_parse "${FV[0]}" && na=$PM
    date_parse "${FV[3]}" && ENT_MONTH=${PD:0:7}
    [[ -n $OLD_ID && $OLD_PID == none ]] && oe=$OLD_AMT
    ne=$na
    [[ $EPN != none ]] && ne=0
    ENT_AMT=$ne
    [[ $ENT_MONTH == "$OLD_M" ]] && ENT_AMT=$((ne - oe))
    preview_load
    PVL=()
    if balances_get "$ENT_WAL"; then
        d=$ne
        [[ $ENT_WAL == "$OLD_WAL" ]] && d=$((ne - oe))
        [[ $FKIND == E ]] && d=$((-d))
        if ((d != 0)) || [[ $EPN == none ]]; then
            nb=$((WBB + d))
            money_format "$WBB"
            a=$M
            money_format "$nb"
            b=$M
            col=$C_TXT
            if [[ $WBL != - ]] && ((nb <= WBL)); then
                col=$C_WARN
                msg="  below lower bound"
            fi
            if [[ $WBU != - ]] && ((nb >= WBU)); then
                col=$C_OK
                msg="  upper bound reached"
            fi
            PVL+=("${C_DIM}$WBN${RST}  $a → ${col}$b${RST}${C_DIM}$msg${RST}")
        fi
    fi
    if [[ $FKIND == E ]]; then
        for l in "${ENT_CS[@]}"; do
            IFS=$'\t' read -r id kd nm sp q <<<"$l"
            [[ $id == "$ENT_CAT" ]] || continue
            if ((q > 0 && sp + ENT_AMT > q)); then
                money_format $((sp + ENT_AMT - q))
                PVL+=("${C_WARN}$nm would be over its quota by $M${RST}")
            fi
        done
        if ((ENT_BUD > 0 && ENT_EXP + ENT_AMT > ENT_BUD)); then
            money_format $((ENT_EXP + ENT_AMT - ENT_BUD))
            PVL+=("${C_WARN}The monthly budget would be exceeded by $M${RST}")
        fi
    fi
    if [[ $EPN != none ]] && tx_find "$EPN"; then
        tx_children_sum "$TF_FILE" "$EPN" "$OLD_ID"
        rem=$((TF[4] - TC_SUM))
        after=$((rem - na))
        lab=${TF[8]}
        [[ $lab == - ]] && lab="entry $EPN"
        money_format "$rem"
        a=$M
        if ((after >= 0)); then
            money_format "$after"
            PVL+=("${C_DIM}Left in $lab${RST}  $a → ${C_TXT}$M${RST}")
        else
            money_format $((-after))
            PVL+=("${C_WARN}Left in $lab: $a, this is $M too much${RST}")
        fi
    fi
}

# Form-level check, so a refusal (an amount above what the parent has left, or
# below the sum of its own sub-entries) shows on [ Save ] and keeps the input.
entry_validate() {
    local c d rc=0
    money_parse "${FV[0]}"
    c=$PM
    if [[ -z $OLD_ID ]]; then
        [[ -n $FPAR ]] || return 0
        tx_find "$FPAR" || {
            FERR="the parent entry no longer exists"
            return 1
        }
        svc_fit "$TF_FILE" "$FPAR" "${TF[4]}" "" "$c" || {
            FERR=$SVC_ERR
            return 1
        }
        return 0
    fi
    date_parse "${FV[3]}"
    d=$PD
    entry_parent_arg
    SVC_DRY=1
    svc_tx_edit "$OLD_ID" "$c" "${FID[1]}" "${FID[2]}" "$d" "${FV[4]:--}" "" "$EPA" || {
        FERR=$SVC_ERR
        rc=1
    }
    SVC_DRY=0
    return $rc
}

# entry_form KIND [ROW] [PARENT_ID] : add (no row), add a sub-entry (no row, a
# parent id) or edit (a tx_load row; the third argument is then its current
# parent id, "-" for none).
entry_form() {
    local kind=$1 row=${2:-} pid=${3:--} id="" dt k cents cat wal note tr cid wid d t nt ttl pk vz od="" tm
    local va="" vc="" vcid="" vw="" vwid="" vnt="" vtm="" vd fixed=0 vpar="(none, top level)" pdate pcat pwal plab
    ((${#WB[@]})) || {
        canvas_flash "$C_WARN" "Create a wallet first (screen 5)"
        draw
        return 0
    }
    FPAR=""
    OLD_PID=none
    if [[ -n $row ]]; then
        IFS=$'\t' read -r id dt k cents cat wal note tr cid wid <<<"$row"
        kind=$k
    elif [[ $pid != - ]]; then
        tx_find "$pid" || {
            canvas_flash "$C_BAD" "Entry $pid no longer exists"
            draw
            return 0
        }
        kind=${TF[3]}
        pdate=${TF[1]}
        pcat=${TF[5]}
        pwal=${TF[6]}
        plab=${TF[8]}
        [[ $plab == - ]] && plab="entry $pid"
        FPAR=$pid
        fixed=1
    fi
    category_has_kind "$kind" || {
        canvas_flash "$C_WARN" "Create a category of this type first (screen 4)"
        draw
        return 0
    }
    FKIND=$kind
    OLD_M=""
    OLD_AMT=0
    OLD_WAL=""
    OLD_ID=""
    if [[ $kind == I ]]; then
        ttl="Add income"
        pk=entry_pick_income
        vz=viz_entry_income
    else
        ttl="Add expense"
        pk=entry_pick_expense
        vz=viz_entry_expense
    fi
    entry_default_date
    vd=$DMY
    printf -v vtm '%(%H:%M)T' -1
    IFS=$'\t' read -r vwid vw _ <<<"${WB[0]}"
    # The last used wallet is preselected: people tend to enter in runs.
    [[ -n $LASTW ]] && balances_name "$LASTW" && {
        vwid=$LASTW
        vw=$WNM
    }
    if [[ -n $FPAR ]]; then
        ttl="Add sub-entry to $plab"
        date_display "$pdate"
        vd=$DMY
        vcid=$pcat
        vc=$(awk -F'\t' -v i="$pcat" '$1==i { print $3 }' "$CATS")
        [[ -n $vc ]] || vcid=""
        vwid=$pwal
        balances_name "$pwal" && vw=$WNM
    fi
    # Confirming a scheduled item: the form opens prefilled from the rule.
    if [[ -n $ENTRY_SCHED && ${#ENTRY_PRE[@]} -ge 7 ]]; then
        money_plain "${ENTRY_PRE[0]}"
        va=${PL/./$DEC}
        vcid=${ENTRY_PRE[1]}
        vc=${ENTRY_PRE[2]}
        vwid=${ENTRY_PRE[3]}
        vw=${ENTRY_PRE[4]}
        date_display "${ENTRY_PRE[5]}"
        vd=$DMY
        vnt=${ENTRY_PRE[6]}
        [[ $vnt == - ]] && vnt=""
        vtm=""
        ttl="Confirm scheduled ${ttl#Add }"
    fi
    if [[ -n $id ]]; then
        ttl=${ttl/Add/Edit}
        od=${dt%% *}
        tm=${dt#* }
        [[ $tm == - ]] && tm=""
        [[ $note == - ]] && note=""
        date_display "$od"
        vd=$DMY
        money_plain "$cents"
        va=${PL/./$DEC}
        vtm=$tm
        vnt=$note
        # A DELETED category or wallet must be chosen again; there is nothing to keep.
        vc=$cat
        vcid=$cid
        [[ $cat == DELETED ]] && {
            vc=""
            vcid=""
        }
        vw=$wal
        vwid=$wid
        [[ $wal == DELETED ]] && {
            vw=""
            vwid=""
        }
        OLD_M=${od:0:7}
        OLD_AMT=$cents
        OLD_WAL=$wid
        OLD_ID=$id
        if [[ $pid != - ]]; then
            fixed=1
            OLD_PID=$pid
            vpar="entry $pid"
        fi
    fi
    form_begin "$ttl" entry_preview entry_validate "$vz"
    form_field Amount money "$va" "Amount, for example 12.50"
    form_field Category "pick:$pk" "$vc" "Enter to choose, type a letter to jump" "$vcid"
    if ((fixed)); then
        form_field Wallet fixed "$vw" "Taken from the parent entry" "$vwid"
        form_field Date fixed "$vd" "Taken from the parent entry"
    else
        form_field Wallet "pick:entry_pick_wallet" "$vw" "Enter to choose" "$vwid"
        form_field Date date "$vd" "Arrows: segment and value. Digits: type. t: today. c: calendar"
    fi
    form_field Time time "$vtm" "Arrows: segment and value. n: now. c or Delete: clear"
    form_field Note otext "$vnt" "Optional"
    [[ -n $id ]] && form_field Parent "pick:entry_pick_parent" "$vpar" "Enter to move it under another entry, or detach it" "$OLD_PID"
    if form_run; then
        money_parse "${FV[0]}"
        cents=$PM
        date_parse "${FV[3]}"
        d=$PD
        t=${FV[4]}
        [[ -n $t ]] || t=-
        nt=${FV[5]//$'\t'/ }
        [[ -n $nt ]] || nt=-
        if [[ -n $id ]]; then
            entry_parent_arg
            svc_tx_edit "$id" "$cents" "${FID[1]}" "${FID[2]}" "$d" "$t" "$nt" "$EPA" ||
                {
                    canvas_flash "$C_BAD" "Not saved: $SVC_ERR"
                    draw
                    return 0
                }
        elif [[ -n $FPAR ]]; then
            svc_tx_add "$kind" "$cents" "${FID[1]}" "${FID[2]}" "$d" "$t" "$nt" "$FPAR" ||
                {
                    canvas_flash "$C_BAD" "Not saved: $SVC_ERR"
                    draw
                    return 0
                }
            # Show the new child: expanding is what the user wants to see after adding.
            if ((EXP_ALL)); then unset "TX_EXP[$FPAR]"; else TX_EXP[$FPAR]=1; fi
        else
            tx_save "" "" "$d" "$t" "$kind" "$cents" "${FID[1]}" "${FID[2]}" "$nt"
        fi
        [[ -n $ENTRY_SCHED ]] && sched_advance "$ENTRY_SCHED"
        ((fixed)) || LASTW=${FID[2]}
        # Sub-entries are part of their parent, so they cannot trip a bound or quota.
        entry_parent_now
        if [[ $EPN == none ]]; then
            alerts_check "${d:0:7}" "${FID[1]}" "${FID[2]}" "" "$kind"
        else
            ALERTS=()
        fi
        entry_save_done "$d"
    else
        draw
    fi
}
