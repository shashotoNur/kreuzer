# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/canvas.sh - frame buffer primitives
#
# Depends on : text_repeat, theme colours, ROWS (ui/term.sh)
# Provides   : canvas_put canvas_highlight canvas_box canvas_flash
#
# Nothing is written to the terminal here. Everything appends to BUF, which
# ui/draw.sh flushes with a single printf per frame, so a redraw never flickers.

# Scrolling. With CVIEW set, row numbers passed to canvas_put and
# canvas_highlight are logical rows of a taller page: VSCROLL rows are cut off
# at the top and anything outside the body is dropped. Drawing code does not
# change; it only gets clipped. Headers, footers and popups are drawn with
# CVIEW=0, so they are never scrolled.
CVIEW=0
VSCROLL=0

canvas_put() {
    local r=$1
    if ((CVIEW)); then
        r=$((r - VSCROLL))
        ((r >= BY0 && r <= BY1)) || return 0
    fi
    ((r >= 1 && r <= ROWS)) || return 0
    BUF+=$'\e['"$r;$2"'H'"$3"
}

# Selected-row highlight. ECH (CSI n X) paints the whole width at once. The
# background is re-applied after every colour reset, otherwise the first reset
# would end the highlight mid-row.
canvas_highlight() { # row col width text
    local r=$1 t=${4//"$RST"/"$RST$BG_SEL"}
    if ((CVIEW)); then
        r=$((r - VSCROLL))
        ((r >= BY0 && r <= BY1)) || return 0
    fi
    ((r >= 1 && r <= ROWS)) || return 0
    BUF+=$'\e['"$r;$2"'H'"$BG_SEL"$'\e['"$3"'X'"$t$RST"
}

# One-line status message, truncated to fit.
canvas_flash() {
    text_clip "$2" $((COLS - 4))
    MSG="$1$CLIP${RST}"
}

canvas_box() { # row col height width title
    local r=$1 c=$2 h=$3 w=$4 t=$5 i
    text_repeat "─" $((w - 2))
    canvas_put "$r" "$c" "${C_DIM}╭$REP╮${RST}"
    [[ -n $t ]] && canvas_put "$r" $((c + 2)) "${C_DIM} ${RST}${BOLD}${C_ACC}${t:0:w-6}${RST}${C_DIM} ${RST}"
    for ((i = 1; i < h - 1; i++)); do
        # Clear the interior first so a popup hides what is underneath it.
        canvas_put $((r + i)) $((c + 1)) $'\e['$((w - 2))'X'
        canvas_put $((r + i)) "$c" "${C_DIM}│${RST}"
        canvas_put $((r + i)) $((c + w - 1)) "${C_DIM}│${RST}"
    done
    text_repeat "─" $((w - 2))
    canvas_put $((r + h - 1)) "$c" "${C_DIM}╰$REP╯${RST}"
}

# ASCII mode: every glyph the interface draws is one cell wide, so replacing
# it with one ASCII character keeps all columns aligned. Doing it once per
# frame here means no drawing code needs to know about the fallback.
canvas_to_ascii() {
    local g
    for g in "${!ASCII_MAP[@]}"; do BUF=${BUF//"$g"/${ASCII_MAP[$g]}}; done
}

# canvas_strip STRING -> VIS : the text without colour escapes (all escapes in
# row text are SGR sequences ending in "m").
canvas_strip() {
    local s=$1 out=""
    while [[ $s == *$'\e['* ]]; do
        out+=${s%%$'\e['*}
        s=${s#*$'\e['}
        s=${s#*m}
    done
    VIS=$out$s
}

# canvas_fit STRING WIDTH -> FIT : STRING cut to WIDTH cells, escapes kept so
# colours survive. The common case (it already fits) costs one scan; the
# character walk only runs for rows that are too wide.
canvas_fit() {
    local s=$1 w=$2 out="" used=0 ch esc cp
    canvas_strip "$s"
    text_width "$VIS"
    if ((TW <= w)); then
        FIT=$s
        return 0
    fi
    while [[ -n $s ]]; do
        if [[ $s == $'\e['* ]]; then
            esc=${s%%m*}m
            out+=$esc
            s=${s#"$esc"}
            continue
        fi
        ch=${s:0:1}
        if [[ $ch == [\ -~] ]]; then CW=1; else
            printf -v cp '%d' "'$ch"
            text_char_width "$cp"
        fi
        ((used + CW > w)) && break
        out+=$ch
        used=$((used + CW))
        s=${s:1}
    done
    FIT=$out$RST
}
