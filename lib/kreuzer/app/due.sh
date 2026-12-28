# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# app/due.sh - reminder popup at start-up, and the scheduled-screen actions
#
# Depends on : forms/schedule.sh, data/schedule.sh, ui/widgets.sh, cli_names_load
# Provides   : due_review due_collect due_overlay due_act action_sched action_horizon
# Globals    : DUE_L DUE_MORE DUE_SEL
#
# The popup shows the first pending occurrence of each rule inside its lead
# window. Confirm, skip and postpone act on exactly that one, and the list is
# rebuilt after every action, so a rule with several overdue occurrences comes
# back until all of them are dealt with. Esc or q means "later": nothing changes.

DUE_L=()
DUE_SEL=0
declare -gA DUE_MORE=()

due_collect() {
    local today line id
    local -A seen=()
    DUE_L=()
    DUE_MORE=()
    printf -v today '%(%F)T' -1
    sched_scan due "$today"
    for line in "${SCAN[@]}"; do
        id=${line%%$'\t'*}
        if [[ -z ${seen[$id]:-} ]]; then
            seen[$id]=1
            DUE_L+=("$line")
        else DUE_MORE[$id]=$((${DUE_MORE[$id]:-0} + 1)); fi
    done
}

due_overlay() {
    local n=${#DUE_L[@]} w=$((COLS - 6)) h vis i r c top=0 sg st col line k1 k2 k3
    local -a f
    ((w > 72)) && w=72
    ((w < 24)) && w=24
    vis=$n
    ((vis > ROWS - 9)) && vis=$((ROWS - 9))
    ((vis < 1)) && vis=1
    h=$((vis + 5))
    r=$(((ROWS - h) / 2 + 1))
    c=$(((COLS - w) / 2 + 1))
    ((DUE_SEL >= vis)) && top=$((DUE_SEL - vis + 1))
    canvas_box "$r" "$c" "$h" "$w" "Scheduled transactions due"
    for ((i = top; i < n && i < top + vis; i++)); do
        IFS=$'\t' read -ra f <<<"${DUE_L[i]}"
        if [[ ${f[1]} == I ]]; then sg=${f[2]}; else sg=$((-f[2])); fi
        money_format "$sg"
        ((sg >= 0)) && M="+$M"
        if ((f[13] < 0)); then
            st="overdue ${f[13]#-}d"
            col=$C_BAD
        elif ((f[13] == 0)); then
            st="today"
            col=$C_WARN
        else
            st="in ${f[13]}d"
            col=$C_ACC
        fi
        line="${C_DIM}${f[12]:8:2}/${f[12]:5:2}${RST}  ${col}$st${RST}  ${C_TXT}$M  ${CNAMES[${f[3]}]:-DELETED}"
        [[ ${f[5]} != - ]] && line+=" · ${f[5]}"
        ((${DUE_MORE[${f[0]}]:-0} > 0)) && line+="  (+${DUE_MORE[${f[0]}]} more)"
        canvas_fit "$line${RST}" $((w - 4))
        if ((i == DUE_SEL)); then
            canvas_highlight $((r + 2 + i - top)) $((c + 2)) $((w - 4)) "$FIT"
        else canvas_put $((r + 2 + i - top)) $((c + 2)) "$FIT"; fi
    done
    input_key_label "${KEYDEF[sched_confirm]%%,*}"
    k1=$KN
    input_key_label "${KEYDEF[sched_skip]%%,*}"
    k2=$KN
    input_key_label "${KEYDEF[sched_postpone]%%,*}"
    k3=$KN
    text_clip "$k1 confirm  $k2 skip  $k3 postpone  Esc later" $((w - 4))
    canvas_put $((r + h - 2)) $((c + 2)) "${C_DIM}$CLIP${RST}"
}

due_act() { # confirm|skip|postpone
    local id=${DUE_L[DUE_SEL]%%$'\t'*}
    OVERLAY=""
    case $1 in
        confirm) schedule_confirm_form "$id" ;;
        skip) schedule_ui_skip "$id" ;;
        postpone) schedule_ui_postpone "$id" ;;
    esac
    due_collect
    ((DUE_SEL >= ${#DUE_L[@]})) && DUE_SEL=$((${#DUE_L[@]} - 1))
    ((DUE_SEL < 0)) && DUE_SEL=0
    OVERLAY=due_overlay
    return 0
}

due_review() {
    local act
    [[ -s $SCHED ]] || return 0
    cli_names_load
    due_collect
    ((${#DUE_L[@]})) || return 0
    DUE_SEL=0
    OVERLAY=due_overlay
    while ((${#DUE_L[@]})); do
        draw
        input_read_key
        MSG=""
        case $KEY in
            RESIZE | IGNORE) continue ;;
            EOF | ESC) break ;;
        esac
        act=${KEYMAP[$KEY]:-}
        case $KEY in ENTER) act=sched_confirm ;; WHEELUP) act=up ;; WHEELDOWN) act=down ;; esac
        case $act in
            up) ((DUE_SEL > 0)) && DUE_SEL=$((DUE_SEL - 1)) ;;
            down) ((DUE_SEL < ${#DUE_L[@]} - 1)) && DUE_SEL=$((DUE_SEL + 1)) ;;
            quit | back) break ;;
            sched_confirm) due_act confirm ;;
            sched_skip) due_act skip ;;
            sched_postpone) due_act postpone ;;
        esac
    done
    OVERLAY=""
    refresh
}

# add, edit, delete, confirm, skip, postpone on the Scheduled screen.
action_sched() {
    local row=${ROWS_DATA[SEL]:-} id
    [[ $SCREEN == scheduled ]] || {
        canvas_flash "$C_DIM" "Open the Scheduled screen first"
        draw
        return 0
    }
    if [[ $1 == add ]]; then
        schedule_form
        return 0
    fi
    [[ -n $row ]] || return 0
    id=${row%%$'\t'*}
    case $1 in
        edit) schedule_form "$id" ;;
        delete)
            widget_confirm "Move this schedule to the trash? It can be restored there." || {
                draw
                return 0
            }
            svc_schedule_delete "$id" || {
                canvas_flash "$C_BAD" "$SVC_ERR"
                draw
                return 0
            }
            canvas_flash "$C_OK" "Moved to trash."
            refresh
            ;;
        confirm) schedule_confirm_form "$id" ;;
        skip) schedule_ui_skip "$id" ;;
        postpone) schedule_ui_postpone "$id" ;;
    esac
}

# f on the Wallets screen: now, end of this month, +1 month, +3 months, a date.
action_horizon() {
    [[ $SCREEN == wallets ]] || {
        canvas_flash "$C_DIM" "Open the Wallets screen to see future balances"
        draw
        return 0
    }
    case $HZ in
        now) HZ=eom ;;
        eom) HZ=m1 ;;
        m1) HZ=m3 ;;
        m3)
            if widget_prompt "Project until (DD/MM/YYYY, empty for now): " ""; then
                text_trim "$PROMPT_RES"
                if [[ -z $TRIM ]]; then
                    HZ=now
                elif svc_parse_date "$TRIM"; then
                    HZ=custom
                    HZ_DATE=$SVC_DATE
                else
                    canvas_flash "$C_BAD" "$SVC_ERR"
                    HZ=now
                fi
            else HZ=now; fi
            ;;
        *) HZ=now ;;
    esac
    refresh
}
