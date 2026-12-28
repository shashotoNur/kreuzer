# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# forms/schedule.sh - schedule form and the confirm, skip and postpone actions
#
# Depends on : forms/entry.sh, domain/service.sh, data/schedule.sh, ui/form.sh
# Provides   : schedule_form schedule_validate schedule_confirm_form
#              schedule_ui_skip schedule_ui_postpone
# Globals    : SK
#
# Confirming does not have a form of its own: it opens the normal entry form,
# prefilled from the rule (ENTRY_SCHED and ENTRY_PRE, see forms/entry.sh), so the
# usual validation, quota and bound warnings and undo apply. The rule moves on
# in entry_form after the transaction is written.

SK=E

schedule_pick_categories() { entry_pick_categories "$SK"; }

schedule_cat_name() { awk -F'\t' -v i="$1" '$1 == i { print $3; exit }' "$CATS"; }

schedule_validate() {
    local c start end=-
    money_parse "${FV[0]}"
    c=$PM
    date_parse "${FV[5]}"
    start=$PD
    if [[ -n ${FV[6]} ]]; then
        date_parse "${FV[6]}" || {
            FERR="the end date must be DD/MM/YYYY, or empty"
            return 1
        }
        end=$PD
    fi
    svc_schedule_check "$SK" "$c" "${FID[1]}" "${FID[2]}" "${FV[4]}" "${FV[3]}" "$start" "$end" "${FV[7]}" ||
        {
            FERR=$SVC_ERR
            return 1
        }
}

schedule_form() { # [id]
    local id=${1:-} ttl="Add schedule" va="" vc="" vcid="" vw="" vwid="" ve=1 vu=week vs vend="" vl=1 vn=""
    local cents start end=- nt
    ((${#WB[@]})) || {
        canvas_flash "$C_WARN" "Create a wallet first (screen 5)"
        draw
        return 0
    }
    if [[ -n $id ]]; then
        svc_schedule_load "$id" || {
            canvas_flash "$C_BAD" "$SVC_ERR"
            draw
            return 0
        }
        SK=${SC[1]}
        ttl="Edit schedule"
        money_plain "${SC[2]}"
        va=${PL/./$DEC}
        vcid=${SC[3]}
        vc=$(schedule_cat_name "$vcid")
        vwid=${SC[4]}
        balances_name "$vwid" && vw=$WNM
        ve=${SC[7]}
        vu=${SC[6]}
        date_display "${SC[8]}"
        vs=$DMY
        if [[ ${SC[9]} != - ]]; then
            date_display "${SC[9]}"
            vend=$DMY
        fi
        vl=${SC[10]}
        vn=${SC[5]}
        [[ $vn == - ]] && vn=""
    else
        PICK=("I"$'\t'"Income" "E"$'\t'"Expense")
        widget_pick "Schedule type" 1 || {
            draw
            return 0
        }
        SK=$PICK_ID
        entry_default_date
        vs=$DMY
    fi
    category_has_kind "$SK" || {
        canvas_flash "$C_WARN" "Create a category of this type first (screen 4)"
        draw
        return 0
    }
    [[ $SK == I ]] && ttl+=" (income)" || ttl+=" (expense)"
    form_begin "$ttl" "" schedule_validate ""
    form_field Amount money "$va" "Amount of each occurrence"
    form_field Category "pick:schedule_pick_categories" "$vc" "Enter to choose" "$vcid"
    form_field Wallet "pick:entry_pick_wallet" "$vw" "Enter to choose" "$vwid"
    form_field Every text "$ve" "A whole number, 1/2 or 1/4 (no fractions of a day)"
    form_field Unit "choice:day|week|month" "$vu" "Enter cycles"
    form_field Start date "$vs" "Date of the first occurrence"
    form_field End otext "$vend" "DD/MM/YYYY, empty for no end"
    form_field Lead text "$vl" "Days before the date that it shows up as due"
    form_field Note otext "$vn" "Optional"
    if form_run; then
        money_parse "${FV[0]}"
        cents=$PM
        date_parse "${FV[5]}"
        start=$PD
        if [[ -n ${FV[6]} ]]; then
            date_parse "${FV[6]}"
            end=$PD
        fi
        svc_clean_note "${FV[8]}"
        nt=$SVC_NOTE
        if [[ -n $id ]]; then
            svc_schedule_edit "$id" "$cents" "${FID[1]}" "${FID[2]}" "$nt" "${FV[4]}" "${FV[3]}" "$start" "$end" "${FV[7]}"
        else
            svc_schedule_add "$SK" "$cents" "${FID[1]}" "${FID[2]}" "$nt" "${FV[4]}" "${FV[3]}" "$start" "$end" "${FV[7]}"
        fi || {
            journal_discard
            canvas_flash "$C_BAD" "Not saved: $SVC_ERR"
            draw
            return 0
        }
        canvas_flash "$C_OK" "Saved."
        refresh
    else
        draw
    fi
}

# schedule_confirm_form ID : the entry form, prefilled with the next occurrence.
schedule_confirm_form() {
    local cn wn=""
    svc_schedule_load "$1" && svc_schedule_next "$1" || {
        canvas_flash "$C_BAD" "$SVC_ERR"
        draw
        return 1
    }
    cn=$(schedule_cat_name "${SC[3]}")
    balances_name "${SC[4]}" && wn=$WNM
    ENTRY_SCHED=$1
    ENTRY_PRE=("${SC[2]}" "${SC[3]}" "$cn" "${SC[4]}" "$wn" "${SN[12]}" "${SC[5]}")
    entry_form "${SC[1]}"
    ENTRY_SCHED=""
    ENTRY_PRE=()
}

schedule_ui_skip() { # id
    journal_begin "schedule skip"
    if svc_schedule_skip "$1"; then
        date_display "${SN[12]}"
        canvas_flash "$C_OK" "Skipped $DMY"
        refresh
        return 0
    fi
    journal_discard
    canvas_flash "$C_BAD" "$SVC_ERR"
    draw
    return 1
}

schedule_ui_postpone() { # id
    svc_schedule_load "$1" && svc_schedule_next "$1" || {
        canvas_flash "$C_BAD" "$SVC_ERR"
        draw
        return 1
    }
    date_display "${SN[12]}"
    widget_prompt "Postpone $DMY to (DD/MM/YYYY): " "" || {
        draw
        return 1
    }
    text_trim "$PROMPT_RES"
    svc_parse_date "$TRIM" || {
        canvas_flash "$C_BAD" "$SVC_ERR"
        draw
        return 1
    }
    journal_begin "schedule postpone"
    if svc_schedule_postpone "$1" "$SVC_DATE"; then
        canvas_flash "$C_OK" "Postponed."
        refresh
        return 0
    fi
    journal_discard
    canvas_flash "$C_BAD" "$SVC_ERR"
    draw
    return 1
}
