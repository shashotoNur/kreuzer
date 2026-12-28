# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# app/actions.sh - application controller: reload, navigation, actions, main loop
#
# Depends on : ui/*, screens/*, forms/*, data/*, config/keys.sh (KEYMAP)
# Provides   : refresh nav_goto_screen nav_shift_month nav_shift_day nav_viz_scroll
#              action_add action_edit action_delete action_move action_sort
#              action_sort_reverse action_search action_toggle_node action_toggle_all
#              action_add_child action_history action_rollover dispatch main_loop
#
# The only layer that connects input to behaviour. Screens and forms never call
# each other directly; they are reached from dispatch by action name.

# ------------------------------------------------------------------ reload and navigation

# The one place that reloads data. Bumping DVER first invalidates every chart
# cache (their keys include it), so callers only need to call refresh after a
# write and the charts are correct.
refresh() {
    journal_commit
    DVER=$((DVER + 1))
    balances_load
    "screen_${SCREEN}_load"
    draw_clamp_selection
    draw
}

nav_goto_screen() {
    SCREEN=$1
    SEL=0
    TOPROW=0
    MODE=list
    refresh
}

# Month arithmetic goes through date(1) so year rollover and month lengths are
# not reimplemented. The 1st is used so "-1 month" can never skip a short month.
nav_shift_month() {
    MONTH=$(date -d "$MONTH-01 $1 month" +%Y-%m)
    SEL=0
    TOPROW=0
}

nav_shift_day() {
    DAY=$(date -d "$DAY $1 day" +%F)
    SEL=0
    TOPROW=0
}

# ------------------------------------------------------------------ records

action_add() {
    case $SCREEN in
        categories) category_form ;;
        scheduled) action_sched add ;;
        wallets) wallet_form ;;
        budget) budget_form ;;
        trash)
            canvas_flash "$C_DIM" "Nothing to add here"
            draw
            ;;
        *)
            PICK=("I"$'\t'"Income" "E"$'\t'"Expense" "T"$'\t'"Transfer")
            # Starts on Expense, the most common entry.
            if widget_pick "Add" 1; then
                case $PICK_ID in
                    I | E) entry_form "$PICK_ID" ;;
                    T) transfer_form ;;
                esac
            else
                draw
            fi
            ;;
    esac
}

action_edit() {
    local row=${ROWS_DATA[SEL]:-} id dt kind cents cat wal note tr cid wid
    case $SCREEN in
        transactions | search | daily)
            [[ -n $row ]] || return 0
            IFS=$'\t' read -r id dt kind cents cat wal note tr cid wid <<<"$row"
            # A transfer is edited as a whole, whichever of its rows is selected.
            if [[ $tr != - ]]; then transfer_form "$row"; else entry_form "$kind" "$row" "${ROWS_PAR[SEL]:--}"; fi
            ;;
        categories) [[ -n $row ]] && category_form "$row" ;;
        scheduled) action_sched edit ;;
        wallets) [[ -n $row ]] && wallet_form "$row" ;;
        budget) budget_form ;;
    esac
}

action_delete() {
    local row=${ROWS_DATA[SEL]:-} id dt kind cents cat wal note tr cid wid kd nm sp q msg
    [[ -n $row ]] || return 0
    case $SCREEN in
        transactions | search | daily)
            IFS=$'\t' read -r id dt kind cents cat wal note tr cid wid <<<"$row"
            msg="Move this transaction to the trash?"
            ((${ROWS_NCH[SEL]:-0} > 0)) && msg="Move this entry and its sub-entries to the trash?"
            [[ $tr != - ]] && msg="Move this transfer, with its linked entries, to the trash?"
            widget_confirm "$msg" || {
                draw
                return 0
            }
            trash_tx "$id" "${dt%% *}" "$tr"
            canvas_flash "$C_OK" "Moved to trash."
            refresh
            ;;
        categories)
            IFS=$'\t' read -r id kd nm sp q <<<"$row"
            widget_confirm "Move category '$nm' to trash? Its transactions will show DELETED." || {
                draw
                return 0
            }
            trash_meta "$CATS" C "$id"
            canvas_flash "$C_OK" "Moved to trash."
            refresh
            ;;
        scheduled) action_sched delete ;;
        wallets)
            IFS=$'\t' read -r id nm sp q cid <<<"$row"
            widget_confirm "Move wallet '$nm' to trash? Its transactions will show DELETED." || {
                draw
                return 0
            }
            trash_meta "$WALS" W "$id"
            canvas_flash "$C_OK" "Moved to trash."
            refresh
            ;;
    esac
}

# ------------------------------------------------------------------ order, sort and search

# action_move -1|1 : swap the selected item with its neighbour in the stored order.
# Only meaningful in the manual, non-reversed order: any other order is a view
# of the data, not the stored sequence, so a swap there would look arbitrary.
action_move() {
    local n=${#ROWS_DATA[@]} t=$((SEL + $1)) file sc a b
    case $SCREEN in
        categories)
            [[ $CATSORT == manual ]] && ((! CATREV)) || {
                canvas_flash "$C_WARN" "Set sort to manual to reorder"
                draw
                return 0
            }
            file=$CATS
            sc=4
            ;;
        wallets)
            [[ $WALSORT == manual ]] && ((! WALREV)) || {
                canvas_flash "$C_WARN" "Set sort to manual to reorder"
                draw
                return 0
            }
            file=$WALS
            sc=7
            ;;
        *) return 0 ;;
    esac
    ((t >= 0 && t < n)) || return 0
    a=${ROWS_DATA[SEL]%%$'\t'*}
    b=${ROWS_DATA[t]%%$'\t'*}
    journal_begin "reorder $SCREEN"
    store_swap_sort "$file" "$sc" "$a" "$b"
    SEL=$t
    refresh
}

action_sort() {
    case $SCREEN in
        transactions | search | daily) list_cycle TXSORT date amount category wallet type ;;
        categories) list_cycle CATSORT manual name total kind ;;
        wallets) list_cycle WALSORT manual name balance ;;
        *) return 0 ;;
    esac
    SEL=0
    TOPROW=0
    refresh
}

action_sort_reverse() {
    case $SCREEN in
        transactions | search | daily) TXREV=$((1 - TXREV)) ;;
        categories) CATREV=$((1 - CATREV)) ;;
        wallets) WALREV=$((1 - WALREV)) ;;
        *) return 0 ;;
    esac
    SEL=0
    TOPROW=0
    refresh
}

action_search() {
    widget_prompt "Search (from: to: min: max: /regex/): " "$QUERY" || {
        draw
        return 0
    }
    text_trim "$PROMPT_RES"
    QUERY=$TRIM
    SCREEN=search
    SEL=0
    TOPROW=0
    MODE=list
    refresh
}

# ------------------------------------------------------------------ sub-entries

# o : expand or collapse the selected entry.
action_toggle_node() {
    local id=${ROWS_DATA[SEL]%%$'\t'*}
    case $SCREEN in
        transactions | daily) ;;
        search)
            canvas_flash "$C_DIM" "Search always shows matches expanded"
            draw
            return 0
            ;;
        *) return 0 ;;
    esac
    [[ -n ${ROWS_DATA[SEL]:-} ]] || return 0
    ((${ROWS_NCH[SEL]:-0} > 0)) || {
        canvas_flash "$C_DIM" "No sub-entries here"
        draw
        return 0
    }
    if [[ -n ${TX_EXP[$id]:-} ]]; then unset "TX_EXP[$id]"; else TX_EXP[$id]=1; fi
    refresh
}

# O : expand or collapse everything (clears the single toggles).
action_toggle_all() {
    case $SCREEN in transactions | daily) ;; *) return 0 ;; esac
    EXP_ALL=$((1 - EXP_ALL))
    TX_EXP=()
    refresh
}

# A : add a sub-entry under the selected entry.
action_add_child() {
    local row=${ROWS_DATA[SEL]:-} id dt kind cents cat wal note tr cid wid
    case $SCREEN in
        transactions | daily | search) ;;
        *)
            canvas_flash "$C_DIM" "Select a transaction first"
            draw
            return 0
            ;;
    esac
    [[ -n $row ]] || return 0
    IFS=$'\t' read -r id dt kind cents cat wal note tr cid wid <<<"$row"
    [[ $tr == - && ($kind == I || $kind == E) ]] || {
        canvas_flash "$C_WARN" "Transfers cannot have sub-entries"
        draw
        return 0
    }
    entry_form "$kind" "" "$id"
}

# ------------------------------------------------------------------ history and rollover

# u and U : undo or redo the last recorded data change. Anything that removes
# something asks first and says what.
action_history() { # undo|redo
    local rc
    journal_prepare "$1"
    rc=$?
    if ((rc != 0)); then
        canvas_flash "$C_WARN" "$JMSG"
        draw
        return 0
    fi
    if ((JNEED)) && ! widget_confirm "$JPLAN"; then
        draw
        return 0
    fi
    journal_apply "$1"
    canvas_flash "$C_OK" "$JMSG"
    refresh
}

# R : on the Budget screen roll over the selected month's result, on the
# Categories screen the selected category's result for the viewed month. The
# prompt shows the amount and takes the number of months.
action_rollover() {
    local row=${ROWS_DATA[SEL]:-} m target id kd nm sp q dir n
    [[ -n $row ]] || return 0
    case $SCREEN in
        budget)
            m=${row%%$'\t'*}
            target=T
            ;;
        categories)
            IFS=$'\t' read -r id kd nm sp q <<<"$row"
            [[ $kd == E ]] || {
                canvas_flash "$C_WARN" "Only expense categories have a quota to roll over"
                draw
                return 0
            }
            m=$MONTH
            target=$id
            ;;
        *)
            canvas_flash "$C_DIM" "Open the Budget or Categories screen to roll over"
            draw
            return 0
            ;;
    esac
    rollover_calc "$m" "$target" 1
    if ((RBASE <= 0)); then
        canvas_flash "$C_WARN" "No budget is set for $m"
        draw
        return 0
    fi
    if ((RRES == 0)); then
        canvas_flash "$C_WARN" "Nothing is left over or overspent in $m"
        draw
        return 0
    fi
    money_format "${RRES#-}"
    if ((RRES > 0)); then dir="left over"; else dir="overspent"; fi
    rollover_get "$m" "$target"
    widget_prompt "$m: $M $dir. Roll over how many months? (0-12) " "$((RN > 0 ? RN : 1))" || {
        draw
        return 0
    }
    n=$PROMPT_RES
    [[ $n =~ ^[0-9]+$ ]] && ((n <= 12)) || {
        canvas_flash "$C_BAD" "Enter a whole number from 0 to 12"
        draw
        return 0
    }
    journal_begin "rollover $m"
    if svc_rollover_set "$m" "$target" "$n"; then
        if ((n == 0)); then canvas_flash "$C_OK" "Rollover removed."; else canvas_flash "$C_OK" "Rolled over $n month(s)."; fi
        refresh
    else
        journal_discard
        canvas_flash "$C_BAD" "$SVC_ERR"
        draw
    fi
}

# ------------------------------------------------------------------ dispatch and main loop

# Maps an action name (from KEYMAP) to its handler. Plain navigation redraws
# only; anything that changes data or the viewed period goes through refresh.
dispatch() {
    local a=$1 i
    case $a in
        up)
            draw_move_selection -1
            draw
            ;;
        down)
            draw_move_selection 1
            draw
            ;;
        top)
            SEL=0
            draw_clamp_selection
            draw
            ;;
        bottom)
            SEL=$((${#ROWS_DATA[@]} - 1))
            draw_clamp_selection
            draw
            ;;
        page_up)
            draw_move_selection -$((LV / 2 > 0 ? LV / 2 : 1))
            draw
            ;;
        page_down)
            draw_move_selection $((LV / 2 > 0 ? LV / 2 : 1))
            draw
            ;;
        select | edit) action_edit ;;
        back) [[ $SCREEN == dashboard ]] || nav_goto_screen dashboard ;;
        next_screen)
            for i in "${!SCREENS[@]}"; do [[ ${SCREENS[i]} == "$SCREEN" ]] && break; done
            nav_goto_screen "${SCREENS[(i + 1) % ${#SCREENS[@]}]}"
            ;;
        goto_*) nav_goto_screen "${a#goto_}" ;;
        prev_month)
            nav_shift_month -1
            refresh
            ;;
        next_month)
            nav_shift_month +1
            refresh
            ;;
        # Left and right step days on the Daily screen and months everywhere else.
        prev_day)
            if [[ $SCREEN == daily ]]; then nav_shift_day -1; else nav_shift_month -1; fi
            refresh
            ;;
        next_day)
            if [[ $SCREEN == daily ]]; then nav_shift_day +1; else nav_shift_month +1; fi
            refresh
            ;;
        add) action_add ;;
        add_income) entry_form I ;;
        add_expense) entry_form E ;;
        add_transfer) transfer_form ;;
        add_child) action_add_child ;;
        toggle_node) action_toggle_node ;;
        toggle_all) action_toggle_all ;;
        delete) action_delete ;;
        move_up) action_move -1 ;;
        move_down) action_move 1 ;;
        sort) action_sort ;;
        sort_reverse) action_sort_reverse ;;
        search) action_search ;;
        rollover) action_rollover ;;
        sched_confirm) action_sched confirm ;;
        sched_skip) action_sched skip ;;
        sched_postpone) action_sched postpone ;;
        horizon) action_horizon ;;
        calc) calc_open ;;
        undo) action_history undo ;;
        redo) action_history redo ;;
        restore) screen_trash_act restore ;;
        purge) screen_trash_act purge ;;
        empty_trash) screen_trash_act empty ;;
        toggle_viz)
            SHOWVIZ=$((1 - SHOWVIZ))
            draw
            ;;
        settings) settings_form ;;
        help)
            widget_help
            draw
            ;;
        quit) QUIT=1 ;;
    esac
}

# nav_viz_scroll KEY_OR_ACTION : scroll the full-screen chart view. Status 0 when
# the key was a scrolling key. The offset is clamped by draw_viz_scrolled.
nav_viz_scroll() {
    local half=$((BH / 2))
    ((half < 1)) && half=1
    case $1 in
        WHEELUP) VSCROLL=$((VSCROLL - 3)) ;;
        WHEELDOWN) VSCROLL=$((VSCROLL + 3)) ;;
        PGUP) VSCROLL=$((VSCROLL - BH)) ;;
        PGDN) VSCROLL=$((VSCROLL + BH)) ;;
        HOME | top) VSCROLL=0 ;;
        END | bottom) VSCROLL=$((VH - BH)) ;;
        up) VSCROLL=$((VSCROLL - 1)) ;;
        down) VSCROLL=$((VSCROLL + 1)) ;;
        page_up) VSCROLL=$((VSCROLL - half)) ;;
        page_down) VSCROLL=$((VSCROLL + half)) ;;
        *) return 1 ;;
    esac
    draw
    return 0
}

main_loop() {
    local act
    refresh
    due_review
    while ((! QUIT)); do
        input_read_key
        MSG=""
        case $KEY in
            RESIZE)
                draw_clamp_selection
                draw
                continue
                ;;
            IGNORE) continue ;;
            EOF) break ;;
        esac
        # With the charts shown full-screen there is no list to move in, so the
        # movement keys scroll the charts instead.
        if ((VIZFULL)) && nav_viz_scroll "$KEY"; then continue; fi
        # Paging, Home/End and the wheel are fixed keys, not actions: they have no
        # letter equivalent worth reserving, so they are not rebindable.
        case $KEY in
            WHEELUP)
                draw_move_selection -3
                draw
                continue
                ;;
            WHEELDOWN)
                draw_move_selection 3
                draw
                continue
                ;;
            PGUP)
                draw_move_selection $((-LV))
                draw
                continue
                ;;
            PGDN)
                draw_move_selection "$LV"
                draw
                continue
                ;;
            HOME)
                dispatch top
                continue
                ;;
            END)
                dispatch bottom
                continue
                ;;
        esac
        act=${KEYMAP[$KEY]:-}
        if [[ -n $act ]]; then
            if ((VIZFULL)) && nav_viz_scroll "$act"; then continue; fi
            dispatch "$act"
            journal_discard
        else draw; fi
    done
}
