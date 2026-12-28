# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/term.sh - terminal lifecycle and screen geometry
#
# Depends on : log_die, text_repeat, stty
# Provides   : term_start term_cleanup term_layout term_panes term_size_changed
# Globals    : ROWS COLS SW LX LW LH LV RH BY0 BY1 BH VWD VX VY VW VH WIDE TABS CARDS
#              VIZON VIZFULL TOOSMALL TXWAL TXTIME HR LWW LWN OLD_STTY
#
# Breakpoints (COLS): 120+ sidebar, list and charts; 80-119 sidebar and list;
# 50-79 tab bar instead of sidebar; under 50 tab bar and two-line cards.
# Screen map: row 1 header, row 2 rule, then (tab bar row), the body BY0..BY1,
# a message line and the footer.

ROWS=24
COLS=80
SW=16
LX=19
LW=60
LH=10
LV=10
RH=1
BY0=3
BY1=22
BH=20
VWD=42
VX=1
VY=3
VW=42
VH=20
WIDE=0
TABS=0
CARDS=0
VIZON=0
VIZFULL=0
TOOSMALL=0
TXWAL=0
TXTIME=0
HR=""
LWW=58
LWN=60
OLD_STTY=""

# Idempotent: it runs from the EXIT trap and may be reached twice (INT, then EXIT).
term_cleanup() {
    if ((TUI)); then
        printf '\e[?1006l\e[?1000l\e[?7h\e[?25h\e[?1049l'
        stty "$OLD_STTY" 2>/dev/null
        TUI=0
    fi
}

# Alternate screen keeps the user's scrollback intact. Autowrap is switched off
# so writing in the last column never scrolls the frame. Mouse mode 1000 reports
# presses and the wheel, 1006 selects the SGR encoding (no coordinate limit).
term_start() {
    [[ -t 0 && -t 1 ]] || log_die "needs an interactive terminal"
    OLD_STTY=$(stty -g) || log_die "cannot read terminal settings"
    stty -echo -ixon susp undef 2>/dev/null || stty -echo
    printf '\e[?1049h\e[?25l\e[?7l'
    [[ ${CFG[mouse]:-on} == on ]] && printf '\e[?1000h\e[?1006h'
    TUI=1
    trap 'RESIZED=1' WINCH
    trap 'exit 130' INT TERM HUP
    term_layout
}

# True when the terminal no longer has the size we last laid out for. Used as a
# fallback to SIGWINCH, which some multiplexers and terminals do not deliver.
term_size_changed() {
    local sz
    sz=$(stty size 2>/dev/null </dev/tty) || return 1
    [[ -n $sz && $sz != "$ROWS $COLS" ]]
}

# Recomputes every geometry variable. Called at start and on every resize.
term_layout() {
    local sz
    if sz=$(stty size 2>/dev/null </dev/tty) && [[ -n $sz ]]; then read -r ROWS COLS <<<"$sz"; fi
    ((ROWS > 0)) || ROWS=24
    ((COLS > 0)) || COLS=80
    TOOSMALL=0
    ((ROWS < 8 || COLS < 20)) && TOOSMALL=1
    WIDE=0
    TABS=0
    CARDS=0
    if ((COLS >= 120)); then
        WIDE=1
    elif ((COLS < 80)); then
        TABS=1
        ((COLS < 50)) && CARDS=1
    fi
    if ((TABS)); then
        BY0=4
        LX=2
    else
        BY0=3
        LX=19
    fi
    BY1=$((ROWS - 2))
    BH=$((BY1 - BY0 + 1))
    LH=$((BH - 2))
    ((LH < 1)) && LH=1
    VY=$BY0
    VH=$BH
    LWW=$((COLS - VWD + 1 - LX - 2))
    LWN=$((COLS - LX))
    text_repeat "─" "$COLS"
    HR=$REP
}

# Decides where the charts go and which list columns fit. Cheap enough to run on
# every draw, which keeps it correct after a resize or a screen change.
# Wide terminals show charts beside the list (SHOWVIZ=1 hides them); narrower
# ones show them instead of the list when SHOWVIZ=1. Forms keep the chart pane
# only on wide terminals.
term_panes() {
    VIZON=0
    VIZFULL=0
    LW=$LWN
    VH=$BH
    if ((WIDE && SHOWVIZ == 0)); then
        VIZON=1
        LW=$LWW
        VW=$VWD
        VX=$((COLS - VWD + 1))
    elif ((! WIDE && SHOWVIZ == 1)) && [[ $MODE == list ]]; then
        VIZFULL=1
        VX=$LX
        VW=$((COLS - LX))
        VH=$((BH > 36 ? BH : 36))
    fi
    TXWAL=0
    ((LW >= 72)) && TXWAL=1
    TXTIME=0
    ((LW >= 52)) && TXTIME=1
    # Cards (two lines per item) on narrow terminals; the dashboard is free text and clips.
    RH=1
    if ((CARDS)); then case $SCREEN in transactions | daily | search | categories | wallets | budget | trash | scheduled) RH=2 ;; esac; fi
    LV=$((LH / RH))
    ((LV < 1)) && LV=1
}
