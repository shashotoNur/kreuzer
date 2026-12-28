# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/draw.sh - frame renderer: header, sidebar or tab bar, list, form, footer
#
# Depends on : ui/canvas.sh, ui/term.sh, ui/widgets.sh (widget_edit_view),
#              input_key_label, screen_title and screen_<name>_row / _viz, KEYDEF
# Provides   : draw draw_update_labels draw_clamp_selection draw_move_selection
# Globals    : MONTH_LABEL DAY_LABEL LBL_M LBL_D
#
# draw() only renders cached data (ROWS_DATA, TX, WB, ...). Reloading is the job of
# refresh (app/actions.sh), so moving the cursor never starts awk.

MONTH_LABEL=""
DAY_LABEL=""
LBL_M=""
LBL_D=""

# Month and day names come from date(1), which forks, so they are recomputed
# only when the value changed. LC_ALL=C keeps them English: the rest of the
# interface is English, and a localized month name would mix languages.
draw_update_labels() {
    if [[ $LBL_M != "$MONTH" ]]; then
        MONTH_LABEL=$(LC_ALL=C date -d "$MONTH-01" '+%B %Y')
        LBL_M=$MONTH
    fi
    if [[ $LBL_D != "$DAY" ]]; then
        DAY_LABEL=$(LC_ALL=C date -d "$DAY" '+%a %d/%m/%Y')
        LBL_D=$DAY
    fi
}

# Header parts are dropped from least to most important when the width runs out:
# the "Net worth:" label, then the amount, then the version.
draw_header() {
    local nav="" name=$APP ver=" $VERSION" label="Net worth: " val=$NW_TXT nx nend rx lend
    case $SCREEN in
        daily) nav="‹ $DAY_LABEL ›" ;;
        dashboard | transactions | categories | budget) nav="‹ $MONTH_LABEL ›" ;;
    esac
    text_clip "$nav" $((COLS - 2))
    nav=$CLIP
    ((COLS < 70)) && ver=""
    lend=$((1 + ${#name} + ${#ver}))
    nx=$(((COLS - ${#nav}) / 2))
    ((nx < 1)) && nx=1
    nend=$((nx + ${#nav}))
    rx=$((COLS - ${#label} - ${#val}))
    if ((${#nav})); then
        ((nend + 1 > rx)) && {
            label=""
            rx=$((COLS - ${#val}))
        }
        ((nend + 1 > rx)) && {
            val=""
            rx=$COLS
        }
        if ((nx <= lend + 1)); then
            ver=""
            lend=$((1 + ${#name}))
        fi
        if ((nx <= lend + 1)); then
            name=""
            ver=""
        fi
    else
        ((lend + 1 > rx)) && {
            label=""
            rx=$((COLS - ${#val}))
        }
        ((lend + 1 > rx)) && {
            val=""
            rx=$COLS
        }
    fi
    canvas_put 1 2 "${BOLD}${C_ACC}$name${RST}${C_DIM}$ver${RST}"
    ((${#nav})) && canvas_put 1 "$nx" "${C_TXT}$nav${RST}"
    [[ -n $val ]] && canvas_put 1 "$rx" "${C_DIM}$label${RST}${C_ACC}$val${RST}"
    canvas_put 2 1 "${C_DIM}$HR${RST}"
}

# Sidebar shortcuts come from KEYDEF, so rebinding a screen key updates the label.
draw_sidebar() {
    local i r s
    for i in "${!SCREENS[@]}"; do
        s=${SCREENS[i]}
        r=$((BY0 + i))
        input_key_label "${KEYDEF[goto_$s]%%,*}"
        if [[ $s == "$SCREEN" ]]; then
            text_pad "$KN ${SCR_LABEL[i]}" $((SW - 1))
            canvas_highlight "$r" 1 "$SW" " ${BOLD}${C_ACC}$PAD${RST}"
        else
            canvas_put "$r" 2 "${C_DIM}$KN${RST} ${C_TXT}${SCR_LABEL[i]}${RST}"
        fi
    done
    for ((r = BY0; r <= BY1; r++)); do canvas_put "$r" $((SW + 1)) "${C_DIM}│${RST}"; done
    canvas_put 2 $((SW + 1)) "${C_DIM}┬${RST}"
}

# One-line replacement for the sidebar on narrow terminals. The window of tabs
# slides right until the active tab is fully visible, and arrows mark hidden ones.
draw_tabs() {
    local i s=0 n=${#SCREENS[@]} avail=$((COLS - 3)) w=0 col=2 act=0
    local -a txt=() wid=()
    for ((i = 0; i < n; i++)); do
        input_key_label "${KEYDEF[goto_${SCREENS[i]}]%%,*}"
        txt[i]="$KN ${SCR_LABEL[i]}"
        wid[i]=$((${#txt[i]} + 2))
        [[ ${SCREENS[i]} == "$SCREEN" ]] && act=$i
    done
    for ((i = 0; i <= act; i++)); do w=$((w + wid[i])); done
    while ((s < act && w > avail)); do
        w=$((w - wid[s]))
        s=$((s + 1))
    done
    ((s)) && canvas_put 3 1 "${C_DIM}‹${RST}"
    for ((i = s; i < n; i++)); do
        if ((col + wid[i] - 1 > COLS - 2)); then
            canvas_put 3 $((COLS - 1)) "${C_DIM}›${RST}"
            break
        fi
        if ((i == act)); then
            canvas_highlight 3 "$col" "${wid[i]}" " ${BOLD}${C_ACC}${txt[i]}${RST} "
        else
            canvas_put 3 "$col" " ${C_DIM}${txt[i]}${RST} "
        fi
        col=$((col + wid[i]))
    done
}

# draw_markers COL UPROW DOWNROW HAS_ABOVE HAS_BELOW : scroll hints at the edge.
draw_markers() {
    ((${4})) && canvas_put "$2" "$1" "${C_ACC}▲${RST}"
    ((${5})) && canvas_put "$3" "$1" "${C_ACC}▼${RST}"
    return 0
}

# Full-screen charts (narrow terminals): VH is a virtual height, so the charts
# are laid out at a usable size and scrolled through the window.
draw_viz_scrolled() {
    local max=$((VH - BH))
    ((max < 0)) && max=0
    ((VSCROLL > max)) && VSCROLL=$max
    ((VSCROLL < 0)) && VSCROLL=0
    CVIEW=1
    draw_viz
    CVIEW=0
    draw_markers $((COLS - 1)) "$BY0" "$BY1" $((VSCROLL > 0)) $((VSCROLL < max))
}

# Rendered rows are kept per index. Everything a row depends on is in the
# signature: refresh bumps DVER whenever the data, the tree state or the
# horizon change, and the layout flags cover resizes. A cursor move or a scroll
# then only paints; it never formats a row twice.
ROWC=()
ROWC2=()
ROWC_SIG=""

# Only the visible slice of ROWS_DATA is formatted, so large months stay fast.
# Every row goes through canvas_fit, so a row wider than the list is clipped by
# cells instead of running into the chart pane or off the screen.
draw_list() {
    local n=${#ROWS_DATA[@]} i r=$((BY0 + 2)) pos="" sig
    screen_title
    ((SELECTABLE && n)) && pos="$((SEL + 1))/$n"
    text_clip "$TL" $((LW - ${#pos} - 1))
    canvas_put "$BY0" "$LX" "${BOLD}${C_ACC}$CLIP${RST}"
    [[ -n $pos ]] && canvas_put "$BY0" $((LX + LW - ${#pos})) "${C_DIM}$pos${RST}"
    if [[ -n $CH ]]; then
        text_clip "$CH" "$LW"
        canvas_put $((BY0 + 1)) "$LX" "${C_DIM}$CLIP${RST}"
    fi
    if ((n == 0)); then
        canvas_put "$r" "$LX" "${C_DIM}Nothing here yet.${RST}"
        return 0
    fi
    sig="$DVER|$n|$LW|$RH|$TXTIME|$TXWAL|$SCREEN|${HZ:-}|$ASCII"
    if [[ $sig != "$ROWC_SIG" ]]; then
        ROWC=()
        ROWC2=()
        ROWC_SIG=$sig
    fi
    for ((i = TOPROW; i < n && i < TOPROW + LV; i++)); do
        if [[ -n ${ROWC[i]+x} ]]; then
            RR=${ROWC[i]}
            RR2=${ROWC2[i]}
        else
            RR2=""
            ROW_I=$i
            "screen_${SCREEN}_row" "${ROWS_DATA[i]}"
            canvas_fit "$RR" "$LW"
            RR=$FIT
            if ((RH == 2)); then
                canvas_fit "$RR2" "$LW"
                RR2=$FIT
            fi
            ROWC[i]=$RR
            ROWC2[i]=$RR2
        fi
        if ((SELECTABLE && i == SEL)); then
            canvas_highlight "$r" "$LX" "$LW" "$RR"
            ((RH == 2)) && canvas_highlight $((r + 1)) "$LX" "$LW" "$RR2"
        else
            canvas_put "$r" "$LX" "$RR"
            ((RH == 2)) && canvas_put $((r + 1)) "$LX" "$RR2"
        fi
        r=$((r + RH))
    done
    draw_markers $((LX + LW - 1)) $((BY0 + 1)) "$BY1" $((TOPROW > 0)) $((TOPROW + LV < n))
}

# The form is laid out on a logical page: title, fields, [ Save ], the hint of
# the current field, then the preview lines. The page scrolls so the cursor row
# is always visible, and on [ Save ] it shows as much of the tail as fits, since
# the preview (balance, quota and budget effects) sits below.
draw_form() {
    local n=${#FL[@]} i r=$BY0 lab val vw=$((LW - 16)) t line cur tail want
    ((vw < 1)) && vw=1
    # The preview is rebuilt only after a value change.
    if ((FDIRTY)); then
        FDIRTY=0
        PVL=()
        [[ -n $FPREVFN ]] && "$FPREVFN"
    fi
    cur=$((BY0 + 2 + FCUR))
    tail=$((BY0 + 5 + n + ${#PVL[@]}))
    VSCROLL=0
    ((cur > BY1)) && VSCROLL=$((cur - BY1))
    if ((FCUR == n)); then
        want=$((tail - BY1))
        ((want > cur - BY0)) && want=$((cur - BY0))
        ((want > VSCROLL)) && VSCROLL=$want
    fi
    CVIEW=1
    text_clip "$FTITLE" "$LW"
    canvas_put "$r" "$LX" "${BOLD}${C_ACC}$CLIP${RST}"
    r=$((r + 2))
    for ((i = 0; i < n; i++)); do
        text_pad "${FL[i]}" 13
        lab=$PAD
        t=${FA[i]%%:*}
        if ((i == EDIT)); then
            if ((SEGON)); then datetime_view; else widget_edit_view "$vw"; fi
            val=$EV
        else
            val=${FV[i]}
            [[ $t == choice ]] && val="‹ $val ›"
            if [[ -z $val ]]; then case $t in pick) val="(choose)" ;; time) val="--:--" ;; *) val="-" ;; esac; fi
            val=${val:0:vw}
        fi
        line="${C_DIM}$lab${RST} ${C_TXT}$val${RST}"
        if ((i == FCUR)); then
            canvas_highlight "$r" "$LX" "$LW" "$line"
        else
            canvas_put "$r" "$LX" "$line"
        fi
        r=$((r + 1))
    done
    line="${C_ACC}[ Save ]${RST}"
    if ((FCUR == n)); then
        canvas_highlight "$r" "$LX" "$LW" "$line"
    else
        canvas_put "$r" "$LX" "$line"
    fi
    r=$((r + 2))
    if ((FCUR < n)) && [[ -n ${FH[FCUR]} ]]; then
        text_clip "${FH[FCUR]}" "$LW"
        canvas_put "$r" "$LX" "${C_DIM}$CLIP${RST}"
    fi
    r=$((r + 2))
    for line in "${PVL[@]}"; do
        canvas_fit "$line" "$LW"
        canvas_put "$r" "$LX" "$FIT"
        r=$((r + 1))
    done
    CVIEW=0
    draw_markers $((LX + LW - 1)) "$BY0" "$BY1" $((VSCROLL > 0)) $((tail > BY1 + VSCROLL))
}

# While a form is open and names a chart function, that one is drawn instead of
# the screen's own chart. This is how entry forms show live previews.
draw_viz() {
    local vf="screen_${SCREEN}_viz"
    [[ $MODE == form && -n $FVIZ ]] && vf=$FVIZ
    declare -F "$vf" >/dev/null || return 0
    "$vf"
}

draw_msgline() {
    local r=$((ROWS - 1))
    if [[ -n $PROMPT ]]; then
        widget_edit_view $((COLS - ${#PROMPT} - 4))
        canvas_put "$r" 2 "${C_ACC}$PROMPT${RST}${C_TXT}$EV${RST}"
    elif [[ -n $MSG ]]; then canvas_put "$r" 2 "$MSG"; fi
}

# Hints are given as action:label pairs; the key shown is whatever is bound now.
# Hints that do not fit are dropped from the right, so Help and Quit always show.
draw_footer() {
    local specs=() s a lab k left="" used=0 w item hk qk
    if [[ $MODE == form ]]; then
        specs=(up:Move select:Edit back:Cancel)
    else
        case $SCREEN in
            dashboard) specs=(add_income:Income add_expense:Expense add_transfer:Transfer prev_month:Prev next_month:Next toggle_viz:Charts settings:Settings) ;;
            transactions | search) specs=(add:Add edit:Edit delete:Delete add_child:Sub toggle_node:Expand sort:Sort sort_reverse:Reverse search:Search prev_month:Prev next_month:Next undo:Undo calc:Calc toggle_viz:Charts) ;;
            daily) specs=(add:Add edit:Edit delete:Delete add_child:Sub toggle_node:Expand prev_day:Prev next_day:Next sort:Sort undo:Undo calc:Calc toggle_viz:Charts) ;;
            categories | wallets) specs=(add:Add edit:Edit delete:Delete move_up:Up move_down:Down sort:Sort sort_reverse:Reverse undo:Undo calc:Calc toggle_viz:Charts) ;;
            budget) specs=(edit:Set rollover:Roll prev_month:Prev next_month:Next undo:Undo calc:Calc toggle_viz:Charts) ;;
            scheduled) specs=(add:Add edit:Edit delete:Delete sched_confirm:Confirm sched_skip:Skip sched_postpone:Postpone) ;;
            trash) specs=(restore:Restore purge:Delete empty_trash:Empty) ;;
        esac
    fi
    input_key_label "${KEYDEF[help]%%,*}"
    hk=$KN
    input_key_label "${KEYDEF[quit]%%,*}"
    qk=$KN
    w=$((COLS - ${#hk} - ${#qk} - 16))
    for s in "${specs[@]}"; do
        a=${s%%:*}
        lab=${s#*:}
        k=${KEYDEF[$a]%%,*}
        [[ -n $k ]] || continue
        input_key_label "$k"
        item="$KN $lab"
        ((used + ${#item} + 2 > w)) && break
        left+="${C_ACC}$KN${RST} ${C_DIM}$lab${RST}  "
        used=$((used + ${#item} + 2))
    done
    canvas_put "$ROWS" 2 "$left"
    canvas_put "$ROWS" $((COLS - ${#hk} - ${#qk} - 12)) "${C_ACC}$hk${RST} ${C_DIM}Help${RST}  ${C_ACC}$qk${RST} ${C_DIM}Quit${RST}"
}

# The whole frame is built in BUF and written once, wrapped in synchronized-output
# markers (mode 2026) so terminals that support it show the frame atomically.
draw() {
    local r
    ((RESIZED)) && {
        RESIZED=0
        term_layout
    }
    draw_update_labels
    term_panes
    BUF=$'\e[?2026h\e[H\e[2J'
    if ((TOOSMALL)); then
        text_clip "Too small, need 20x8" $((COLS - 1))
        canvas_put $((ROWS / 2 + 1)) 1 "${C_WARN}$CLIP${RST}"
        printf '%s' "$BUF"$'\e[?2026l'
        return 0
    fi
    draw_header
    if ((TABS)); then draw_tabs; else draw_sidebar; fi
    if ((VIZFULL)); then
        draw_viz_scrolled
    else
        if [[ $MODE == form ]]; then draw_form; else draw_list; fi
        if ((VIZON)); then
            for ((r = BY0; r <= BY1; r++)); do
                canvas_put "$r" $((VX - 2)) $'\e['$((COLS - VX + 3))'X'
                canvas_put "$r" $((VX - 2)) "${C_DIM}│${RST}"
            done
            canvas_put 2 $((VX - 2)) "${C_DIM}┬${RST}"
            draw_viz
        fi
    fi
    draw_msgline
    draw_footer
    [[ -n $OVERLAY ]] && "$OVERLAY"
    BUF+=$'\e[?2026l'
    ((ASCII)) && canvas_to_ascii
    printf '%s' "$BUF"
}

# Keeps the selection inside the list and the visible window consistent with the
# current height. After a resize the window is also pulled back so a taller
# terminal does not show blank space below the last row.
draw_clamp_selection() {
    local n=${#ROWS_DATA[@]}
    term_panes
    ((SEL >= n)) && SEL=$((n - 1))
    ((SEL < 0)) && SEL=0
    ((SEL < TOPROW)) && TOPROW=$SEL
    ((SEL >= TOPROW + LV)) && TOPROW=$((SEL - LV + 1))
    ((TOPROW + LV > n)) && TOPROW=$((n - LV))
    ((TOPROW < 0)) && TOPROW=0
    return 0
}

draw_move_selection() {
    SEL=$((SEL + $1))
    local n=${#ROWS_DATA[@]}
    ((SEL >= n)) && SEL=$((n - 1))
    ((SEL < 0)) && SEL=0
    draw_clamp_selection
}
