# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/calc.sh - calculator overlay
#
# Depends on : domain/calc.sh, ui/widgets.sh (widget_edit_view, widget_edit_insert),
#              ui/canvas.sh, input_read_key
# Provides   : calc_open calc_overlay
# Globals    : CALC_SIDE CALC_ACTIVE CALC_NOTE CALC_EXPR CALC_SEL CALC_DN CALC_DE CALC_LASTK
#
# The line editor's EBUF and EPOS always hold the active field. CALC_NOTE and
# CALC_EXPR are kept in step with them after every key, so the overlay can show
# both fields without touching the editor state of the active one.

CALC_SIDE=L
CALC_ACTIVE=e
CALC_NOTE=""
CALC_EXPR=""
CALC_SEL=-1
CALC_DN=""
CALC_DE=""
CALC_LASTK=""

calc_load_ebuf() {
    if [[ $CALC_ACTIVE == e ]]; then EBUF=$CALC_EXPR; else EBUF=$CALC_NOTE; fi
    EPOS=${#EBUF}
}
calc_store_active() { if [[ $CALC_ACTIVE == e ]]; then CALC_EXPR=$EBUF; else CALC_NOTE=$EBUF; fi; }

calc_switch() {
    calc_store_active
    if [[ $CALC_ACTIVE == e ]]; then CALC_ACTIVE=n; else CALC_ACTIVE=e; fi
    calc_load_ebuf
}

# One awk process per change of expression or ans, not per redraw.
calc_update() {
    local k="$CALC_EXPR|$CALC_ANS"
    [[ $k == "$CALC_LASTK" ]] && return 0
    CALC_LASTK=$k
    calc_eval "$CALC_EXPR"
}

calc_restore_draft() {
    ((CALC_SEL >= 0)) || return 0
    CALC_NOTE=$CALC_DN
    CALC_EXPR=$CALC_DE
    CALC_SEL=-1
    calc_load_ebuf
}

calc_flip() {
    calc_restore_draft
    if [[ $CALC_SIDE == L ]]; then CALC_SIDE=R; else CALC_SIDE=L; fi
}

# Up and Down walk through the active column, like shell history: the first Up
# remembers what was typed, and Down past the newest entry brings it back.
calc_pick() { # -1 older, 1 newer
    local i j pos=-1 note
    local -a idx=()
    for i in "${!CALC_S[@]}"; do [[ ${CALC_S[i]} == "$CALC_SIDE" ]] && idx+=("$i"); done
    ((${#idx[@]})) || return 0
    if ((CALC_SEL < 0)); then
        (($1 < 0)) || return 0
        calc_store_active
        CALC_DN=$CALC_NOTE
        CALC_DE=$CALC_EXPR
        pos=${#idx[@]}
    else
        for j in "${!idx[@]}"; do ((idx[j] == CALC_SEL)) && pos=$j; done
    fi
    pos=$((pos + $1))
    ((pos < 0)) && pos=0
    if ((pos >= ${#idx[@]})); then
        CALC_SEL=-1
        CALC_NOTE=$CALC_DN
        CALC_EXPR=$CALC_DE
    else
        CALC_SEL=${idx[pos]}
        note=${CALC_N[CALC_SEL]}
        [[ $note == - ]] && note=""
        CALC_NOTE=$note
        CALC_EXPR=${CALC_E[CALC_SEL]}
    fi
    calc_load_ebuf
}

calc_delete() {
    if ((CALC_SEL < 0)); then
        canvas_flash "$C_DIM" "Select an entry with Up first"
        return 0
    fi
    calc_remove "$CALC_SEL"
    calc_save
    calc_restore_draft
    CALC_SEL=-1
    CALC_LASTK=""
}

calc_send() { # L or R
    local note
    calc_store_active
    text_trim "$CALC_EXPR"
    CALC_EXPR=$TRIM
    calc_update
    case $CALC_ST in
        ok) ;;
        empty)
            canvas_flash "$C_DIM" "Type an expression first"
            return 0
            ;;
        *)
            canvas_flash "$C_WARN" "Not sent: $CALC_ERR"
            return 0
            ;;
    esac
    text_trim "${CALC_NOTE//$'\t'/ }"
    note=${TRIM:--}
    calc_add "$1" "$note" "$CALC_EXPR" "$CALC_RES"
    calc_save
    CALC_SIDE=$1
    CALC_SEL=-1
    CALC_NOTE=""
    CALC_EXPR=""
    CALC_ACTIVE=e
    calc_load_ebuf
}

# ------------------------------------------------------------------ drawing
calc_column() { # side row col width maxrows
    local sd=$1 row=$2 col=$3 wd=$4 mx=$5 i k n start ml=0 rw lw lab res line title mark=" "
    local -a idx=()
    for i in "${!CALC_S[@]}"; do [[ ${CALC_S[i]} == "$sd" ]] && idx+=("$i"); done
    n=${#idx[@]}
    if [[ $sd == L ]]; then title=Left; else title=Right; fi
    [[ $sd == "$CALC_SIDE" ]] && mark="›"
    canvas_put "$row" "$col" "${C_ACC}$mark${RST}${BOLD}${C_ACC}$title${RST}"
    for i in "${idx[@]}"; do ((${#CALC_R[i]} > ml)) && ml=${#CALC_R[i]}; done
    rw=$ml
    ((rw > wd / 2)) && rw=$((wd / 2))
    ((rw < 4)) && rw=4
    lw=$((wd - rw - 1))
    ((lw < 1)) && lw=1
    start=$((n - mx))
    ((start < 0)) && start=0
    for k in "${!idx[@]}"; do
        if ((idx[k] == CALC_SEL)); then
            ((k < start)) && start=$k
            ((k >= start + mx)) && start=$((k - mx + 1))
        fi
    done
    for ((k = start; k < n && k < start + mx; k++)); do
        i=${idx[k]}
        lab=${CALC_E[i]}
        [[ ${CALC_N[i]} != - ]] && lab="${CALC_N[i]}: $lab"
        text_pad "$lab" "$lw"
        text_rpad "${CALC_R[i]}" "$rw"
        line="${C_TXT}$PAD${RST} ${C_ACC}$RP${RST}"
        if ((i == CALC_SEL)); then
            canvas_highlight $((row + 1 + k - start)) "$col" "$wd" "$line"
        else
            canvas_put $((row + 1 + k - start)) "$col" "$line"
        fi
    done
}

calc_overlay() {
    local w=$((COLS - 4)) h=$((ROWS - 4)) r c colw half i
    local inner rw nw ew x ry
    if ((ROWS < 10 || COLS < 30)); then
        canvas_put $((ROWS / 2)) 1 "${C_WARN}Window too small for the calculator${RST}"
        return 0
    fi
    ((w > 90)) && w=90
    ((h > 24)) && h=24
    r=$(((ROWS - h) / 2 + 1))
    c=$(((COLS - w) / 2 + 1))
    canvas_box "$r" "$c" "$h" "$w" "Calculator - ans $CALC_ANS"
    if ((w >= 50)); then
        colw=$(((w - 3) / 2))
        calc_column L $((r + 1)) $((c + 1)) "$colw" $((h - 5))
        calc_column R $((r + 1)) $((c + 2 + colw)) $((w - 3 - colw)) $((h - 5))
        for ((i = r + 1; i <= r + h - 4; i++)); do canvas_put "$i" $((c + 1 + colw)) "${C_DIM}│${RST}"; done
    else
        half=$(((h - 4) / 2))
        calc_column L $((r + 1)) $((c + 1)) $((w - 2)) $((half - 1))
        calc_column R $((r + 1 + half)) $((c + 1)) $((w - 2)) $((h - 4 - half - 1))
    fi
    text_clip "←/→ send  Enter send  Tab field  ↑/↓ history  S-Tab column  ^X delete  Esc close" $((w - 4))
    canvas_put $((r + h - 3)) $((c + 2)) "${C_DIM}$CLIP${RST}"
    # input row: note | expression  result
    inner=$((w - 4))
    rw=$((inner / 3))
    ((rw > 24)) && rw=24
    nw=$(((inner - rw) / 3))
    ((nw < 6)) && nw=6
    ew=$((inner - rw - nw - 4))
    ((ew < 4)) && ew=4
    ry=$((r + h - 2))
    x=$((c + 2))
    if [[ $CALC_ACTIVE == n ]]; then
        widget_edit_view "$nw"
        canvas_put "$ry" "$x" "${C_TXT}$EV${RST}"
    elif [[ -n $CALC_NOTE ]]; then
        text_clip "$CALC_NOTE" "$nw"
        canvas_put "$ry" "$x" "${C_DIM}$CLIP${RST}"
    else
        canvas_put "$ry" "$x" "${C_DIM}note${RST}"
    fi
    canvas_put "$ry" $((x + nw)) "${C_DIM} │ ${RST}"
    if [[ $CALC_ACTIVE == e ]]; then
        widget_edit_view "$ew"
        canvas_put "$ry" $((x + nw + 3)) "${C_TXT}$EV${RST}"
    else
        text_clip "$CALC_EXPR" "$ew"
        canvas_put "$ry" $((x + nw + 3)) "${C_DIM}$CLIP${RST}"
    fi
    x=$((x + nw + 3 + ew + 1))
    case $CALC_ST in
        ok) canvas_put "$ry" "$x" "${BOLD}${C_ACC}= $CALC_RES${RST}" ;;
        err)
            text_clip "! $CALC_ERR" "$rw"
            canvas_put "$ry" "$x" "${C_WARN}$CLIP${RST}"
            ;;
    esac
}

# ------------------------------------------------------------------ the loop
calc_open() {
    calc_load
    CALC_NOTE=""
    CALC_EXPR=""
    CALC_ACTIVE=e
    CALC_SEL=-1
    CALC_LASTK=""
    CALC_SIDE=L
    EBUF=""
    EPOS=0
    EU_B=()
    EU_P=()
    RU_B=()
    RU_P=()
    EU_OP=""
    OVERLAY=calc_overlay
    calc_update
    while :; do
        draw
        input_read_key
        MSG=""
        case $KEY in
            RESIZE | IGNORE | WHEELUP | WHEELDOWN) continue ;;
            EOF | ESC) break ;;
            LEFT) calc_send L ;;
            RIGHT) calc_send R ;;
            ENTER) calc_send "$CALC_SIDE" ;;
            TAB) calc_switch ;;
            SHIFT_TAB) calc_flip ;;
            UP) calc_pick -1 ;;
            DOWN) calc_pick 1 ;;
            CTRL_X) calc_delete ;;
            HOME | CTRL_A) EPOS=0 ;;
            END | CTRL_E) EPOS=${#EBUF} ;;
            BACKSPACE) if ((EPOS > 0)); then
                EBUF=${EBUF:0:EPOS-1}${EBUF:EPOS}
                EPOS=$((EPOS - 1))
            fi ;;
            DELETE) EBUF=${EBUF:0:EPOS}${EBUF:EPOS+1} ;;
            CTRL_U)
                EBUF=${EBUF:EPOS}
                EPOS=0
                ;;
            CTRL_K) EBUF=${EBUF:0:EPOS} ;;
            SPACE) widget_edit_insert " " ;;
            COMMA) widget_edit_insert "," ;;
            *) ((${#KEY} == 1)) && widget_edit_insert "$KEY" ;;
        esac
        calc_store_active
        calc_update
    done
    OVERLAY=""
    draw
}
