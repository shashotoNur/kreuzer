# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/widgets.sh - interactive building blocks: confirm, help, picker, line editor,
#                 widget_prompt line, alerts popup
#
# Depends on : ui/input.sh, ui/canvas.sh, draw (ui/draw.sh), text_pad, KEYMAP, ACTIONS
# Provides   : widget_confirm widget_help widget_pick widget_edit_view widget_edit widget_prompt widget_alerts
# Globals    : OVERLAY PROMPT PROMPT_RES EDIT EBUF EPOS EDIT_CHECK EV
#              PTITLE PSEL PTOP PICK_ID PICK_LABEL
#
# Popups work through OVERLAY: the name of a function that draw() calls last, so
# the popup is repainted on top of the screen after every key or resize.

OVERLAY=""
PROMPT=""
PROMPT_RES=""
EDIT=-1
EBUF=""
EPOS=0
EDIT_CHECK=""
EV=""
PTITLE=""
PSEL=0
PTOP=0
PICK_ID=""
PICK_LABEL=""

# ------------------------------------------------------------------ picker
widget_pick_overlay() {
    local n=${#PICK[@]} i w=0 h vis r c lab line
    for line in "${PICK[@]}"; do
        lab=${line#*$'\t'}
        ((${#lab} > w)) && w=${#lab}
    done
    w=$((w + 6))
    ((w < 30)) && w=30
    ((w > COLS - 6)) && w=$((COLS - 6))
    h=$((n + 4))
    ((h > ROWS - 6)) && h=$((ROWS - 6))
    vis=$((h - 4))
    r=$(((ROWS - h) / 2 + 1))
    c=$(((COLS - w) / 2 + 1))
    ((PSEL >= n)) && PSEL=$((n - 1))
    ((PSEL < 0)) && PSEL=0
    ((PSEL < PTOP)) && PTOP=$PSEL
    ((PSEL >= PTOP + vis)) && PTOP=$((PSEL - vis + 1))
    canvas_box "$r" "$c" "$h" "$w" "$PTITLE"
    for ((i = PTOP; i < n && i < PTOP + vis; i++)); do
        lab=${PICK[i]#*$'\t'}
        text_pad "$lab" $((w - 4))
        if ((i == PSEL)); then
            canvas_highlight $((r + 2 + i - PTOP)) $((c + 2)) $((w - 4)) "${C_TXT}$PAD${RST}"
        else
            canvas_put $((r + 2 + i - PTOP)) $((c + 2)) "${C_TXT}$PAD${RST}"
        fi
    done
}

# widget_pick TITLE [INDEX] : choose from PICK ("id<TAB>label" items).
# Sets PICK_ID and PICK_LABEL; status 1 if cancelled or the list is empty.
# Typing a letter jumps to the first label starting with it.
widget_pick() {
    local n=${#PICK[@]} act i lab
    ((n)) || {
        canvas_flash "$C_WARN" "nothing to choose from yet"
        return 1
    }
    PTITLE=$1
    PSEL=${2:-0}
    PTOP=0
    OVERLAY=widget_pick_overlay
    while :; do
        draw
        input_read_key
        MSG=""
        case $KEY in RESIZE) continue ;; EOF)
            OVERLAY=""
            return 1
            ;;
        esac
        act=${KEYMAP[$KEY]:-}
        case $KEY in
            WHEELUP) act=up ;;
            WHEELDOWN) act=down ;;
        esac
        case $act in
            up) ((PSEL > 0)) && PSEL=$((PSEL - 1)) ;;
            down) ((PSEL < n - 1)) && PSEL=$((PSEL + 1)) ;;
            top) PSEL=0 ;;
            bottom) PSEL=$((n - 1)) ;;
            select)
                PICK_ID=${PICK[PSEL]%%$'\t'*}
                PICK_LABEL=${PICK[PSEL]#*$'\t'}
                OVERLAY=""
                return 0
                ;;
            back)
                OVERLAY=""
                return 1
                ;;
            *) if ((${#KEY} == 1)); then
                for ((i = 0; i < n; i++)); do
                    lab=${PICK[i]#*$'\t'}
                    if [[ ${lab,,} == "${KEY,,}"* ]]; then
                        PSEL=$i
                        break
                    fi
                done
            fi ;;
        esac
    done
}

# ------------------------------------------------------------------ line editor
# EBUF is the text, EPOS the cursor (in characters). Undo works on snapshots: a
# run of typed characters is one step, every deletion is its own step, and
# moving the cursor ends a run.
EU_B=()
EU_P=()
RU_B=()
RU_P=()
EU_OP=""

widget_edit_snapshot() { # op : remember the buffer before a change
    [[ $1 == type && $EU_OP == type ]] && return 0
    EU_B+=("$EBUF")
    EU_P+=("$EPOS")
    RU_B=()
    RU_P=()
    EU_OP=$1
}

widget_edit_undo() {
    local n=${#EU_B[@]}
    ((n)) || return 0
    RU_B+=("$EBUF")
    RU_P+=("$EPOS")
    EBUF=${EU_B[n - 1]}
    EPOS=${EU_P[n - 1]}
    unset "EU_B[$((n - 1))]" "EU_P[$((n - 1))]"
    EU_OP=""
}

widget_edit_redo() {
    local n=${#RU_B[@]}
    ((n)) || return 0
    EU_B+=("$EBUF")
    EU_P+=("$EPOS")
    EBUF=${RU_B[n - 1]}
    EPOS=${RU_P[n - 1]}
    unset "RU_B[$((n - 1))]" "RU_P[$((n - 1))]"
    EU_OP=""
}

widget_edit_insert() {
    ((${#EBUF} < 200)) || return 0
    widget_edit_snapshot type
    EBUF=${EBUF:0:EPOS}$1${EBUF:EPOS}
    EPOS=$((EPOS + 1))
}

# widget_edit_view WIDTH -> EV : the buffer with a reverse-video block at the
# cursor. Scrolling and clipping count terminal cells, not characters, so wide
# text (CJK, emoji) keeps the cursor where it is drawn. The terminal's own
# cursor is hidden for the whole session, so the cursor is drawn by hand.
widget_edit_view() {
    local w=$1 s=0 i ch cur before used pre post=""
    ((w < 1)) && w=1
    text_width "${EBUF:0:EPOS}"
    before=$TW
    while ((before + 1 > w && s < EPOS)); do
        text_width "${EBUF:s:1}"
        before=$((before - TW))
        s=$((s + 1))
    done
    pre=${EBUF:s:EPOS-s}
    cur=${EBUF:EPOS:1}
    [[ -z $cur ]] && cur=" "
    text_width "$cur"
    used=$((before + TW))
    for ((i = EPOS + 1; i < ${#EBUF}; i++)); do
        ch=${EBUF:i:1}
        text_width "$ch"
        ((used + TW > w)) && break
        post+=$ch
        used=$((used + TW))
    done
    EV="$pre"$'\e[7m'"$cur"$'\e[27m'"$post"
}

# Edits EBUF in place. Status 0 on Enter (after EDIT_CHECK passes, if set),
# 1 on Esc. A failing EDIT_CHECK keeps the editor open so the user can correct it.
widget_edit() {
    EU_B=()
    EU_P=()
    RU_B=()
    RU_P=()
    EU_OP=""
    while :; do
        draw
        input_read_key
        MSG=""
        case $KEY in
            RESIZE | IGNORE | WHEELUP | WHEELDOWN) ;;
            EOF | ESC) return 1 ;;
            ENTER)
                if [[ -n $EDIT_CHECK ]]; then "$EDIT_CHECK" || continue; fi
                return 0
                ;;
            LEFT)
                ((EPOS > 0)) && EPOS=$((EPOS - 1))
                EU_OP=""
                ;;
            RIGHT)
                ((EPOS < ${#EBUF})) && EPOS=$((EPOS + 1))
                EU_OP=""
                ;;
            HOME | CTRL_A)
                EPOS=0
                EU_OP=""
                ;;
            END | CTRL_E)
                EPOS=${#EBUF}
                EU_OP=""
                ;;
            BACKSPACE)
                if ((EPOS > 0)); then
                    widget_edit_snapshot delete
                    EBUF=${EBUF:0:EPOS-1}${EBUF:EPOS}
                    EPOS=$((EPOS - 1))
                fi
                ;;
            DELETE)
                if ((EPOS < ${#EBUF})); then
                    widget_edit_snapshot delete
                    EBUF=${EBUF:0:EPOS}${EBUF:EPOS+1}
                fi
                ;;
            CTRL_U)
                widget_edit_snapshot cut
                EBUF=${EBUF:EPOS}
                EPOS=0
                ;;
            CTRL_K)
                widget_edit_snapshot cut
                EBUF=${EBUF:0:EPOS}
                ;;
            CTRL_Z) widget_edit_undo ;;
            CTRL_Y) widget_edit_redo ;;
            SPACE) widget_edit_insert " " ;;
            COMMA) widget_edit_insert "," ;;
            *) ((${#KEY} == 1)) && widget_edit_insert "$KEY" ;;
        esac
    done
}

# widget_prompt LABEL INITIAL -> PROMPT_RES : one-line input on the message line.
widget_prompt() {
    local rc=1
    PROMPT=$1
    EBUF=$2
    EPOS=${#2}
    EDIT=-1
    EDIT_CHECK=""
    if widget_edit; then
        PROMPT_RES=$EBUF
        rc=0
    fi
    PROMPT=""; return $rc
}

# ------------------------------------------------------------------ scrolling popups
HELPOFF=0

# The key list in up to three columns. When it does not fit the height it
# scrolls by whole rows, with markers; HELPOFF is clamped on every paint, so a
# resize or a long run of Down presses cannot leave it out of range.
widget_help_overlay() {
    local cols=3 n=${#ACTIONS[@]} per vis i a col row colw ks k s w h dw
    local -a ka
    ((COLS < 90)) && cols=2
    ((COLS < 60)) && cols=1
    per=$(((n + cols - 1) / cols))
    vis=$((ROWS - 7))
    ((vis < 1)) && vis=1
    ((vis > per)) && vis=$per
    ((HELPOFF > per - vis)) && HELPOFF=$((per - vis))
    ((HELPOFF < 0)) && HELPOFF=0
    w=$((COLS - 4))
    h=$((vis + 4))
    colw=$(((w - 4) / cols))
    canvas_box 3 3 "$h" "$w" "Keys - config: $CONF_FILE"
    dw=$((colw - 13))
    ((dw < 0)) && dw=0
    for ((i = 0; i < n; i++)); do
        a=${ACTIONS[i]}
        col=$((i / per))
        row=$((i % per))
        ((row < HELPOFF || row >= HELPOFF + vis)) && continue
        IFS=, read -ra ka <<<"${KEYDEF[$a]}"
        s=""
        for k in "${ka[@]}"; do
            input_key_label "$k"
            s+="${s:+/}$KN"
        done
        text_pad "$s" 11
        ks=$PAD
        canvas_put $((5 + row - HELPOFF)) $((5 + col * colw)) "${C_ACC}$ks${RST}${C_TXT}${ADESC[$a]:0:dw}${RST}"
    done
    draw_markers $((w + 1)) 5 $((4 + vis)) $((HELPOFF > 0)) $((HELPOFF < per - vis))
    text_clip "Up/Down scroll, any other key closes" $((w - 4))
    canvas_put $((5 + vis)) 5 "${C_DIM}$CLIP${RST}"
}

# Scrolling keys stay inside the help; resizes and stray mouse events repaint.
widget_help() {
    HELPOFF=0
    OVERLAY=widget_help_overlay
    while :; do
        draw
        input_read_key
        case $KEY in
            UP | k | WHEELUP) HELPOFF=$((HELPOFF - 1)) ;;
            DOWN | j | WHEELDOWN) HELPOFF=$((HELPOFF + 1)) ;;
            PGUP) HELPOFF=$((HELPOFF - 5)) ;;
            PGDN) HELPOFF=$((HELPOFF + 5)) ;;
            RESIZE | IGNORE) ;;
            *) break ;;
        esac
    done
    OVERLAY=""
}

# ALERTS entries start with "W:" (warning) or "G:" (good news). More lines than
# the window holds are cut with a "+N more" line, so the popup never overflows.
widget_alerts_overlay() {
    local n=${#ALERTS[@]} cap show w=34 a i h r c col extra=0
    cap=$((ROWS - 8))
    ((cap < 1)) && cap=1
    show=$n
    if ((n > cap)); then
        show=$((cap - 1))
        ((show < 1)) && show=1
        extra=$((n - show))
    fi
    for a in "${ALERTS[@]}"; do ((${#a} + 2 > w)) && w=$((${#a} + 2)); done
    ((w > COLS - 4)) && w=$((COLS - 4))
    h=$((show + (extra > 0 ? 1 : 0) + 5))
    r=$(((ROWS - h) / 2 + 1))
    c=$(((COLS - w) / 2 + 1))
    canvas_box "$r" "$c" "$h" "$w" "Heads up"
    for ((i = 0; i < show; i++)); do
        a=${ALERTS[i]}
        col=$C_WARN
        [[ ${a:0:1} == G ]] && col=$C_OK
        text_pad "${a:2}" $((w - 4))
        canvas_put $((r + 2 + i)) $((c + 2)) "$col$PAD${RST}"
    done
    ((extra)) && canvas_put $((r + 2 + show)) $((c + 2)) "${C_DIM}+$extra more${RST}"
    canvas_put $((r + h - 2)) $((c + 2)) "${C_DIM}Press any key${RST}"
}

# ------------------------------------------------------------------ waiting loops
# Redraws and waits for a real answer. Resizes, wheel events and stray mouse
# clicks are not answers: they repaint and keep waiting, so a popup or a
# confirmation survives the window changing size.
widget_wait_key() {
    draw
    input_read_key
    while input_is_passive; do
        draw
        input_read_key
    done
}

# widget_confirm TEXT -> status 0 only on an explicit y, so a stray key never
# confirms. The text is re-clipped on every pass because the width may change.
widget_confirm() {
    local q=$1
    while :; do
        text_clip "$q" $((COLS - 14))
        MSG="${C_WARN}$CLIP${RST} ${C_DIM}[y/N]${RST}"
        draw
        input_read_key
        input_is_passive || break
    done
    MSG=""
    [[ $KEY == y || $KEY == Y ]]
}

widget_alerts() {
    ((${#ALERTS[@]})) || return 0
    OVERLAY=widget_alerts_overlay
    widget_wait_key
    OVERLAY=""
    ALERTS=()
}
