# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/theme.sh - colours, glyph sets, ASCII and 256-colour fallbacks
#
# Depends on : CFG (config/config.sh), log_die
# Provides   : theme_apply
# Globals    : RST BOLD C_* BG_SEL PAL GRAYC OTHERC RINGC GLY ASCII NOCOL COLORMODE
#              PIE_GLYPHS ASCII_MAP
#
# Colours are stored as specs: "2;R;G;B" (truecolor) or "5;N" (256-colour), the
# part that follows 38; or 48; in an SGR escape. That lets the pie renderer
# build escapes in awk without knowing which mode is active.
# theme_apply runs once at load with the defaults (so sourcing a single module
# in a test still works) and again from main() once the config is known.

RST=$'\e[0m'
BOLD=$'\e[1m'

# One entry per glyph the interface draws. All are one cell wide, so swapping
# them never changes alignment.
declare -gA ASCII_MAP=(
    [─]='-' [│]='|' [┃]='|' [╭]='+' [╮]='+' [╰]='+' [╯]='+' [┬]='+'
    [█]='#' [▓]='%' [▒]=':' [░]='.' [·]='.'
    [‹]='<' [›]='>' [←]='<' [→]='>' [↑]='^' [↓]='v' [▲]='^' [▼]='v'
    [▸]='>' [▾]='v' [└]='+'
    [▁]='_' [▂]='.' [▃]='-' [▄]='=' [▅]='=' [▆]='+' [▇]='*'
)

PAL_RGB=("240;160;160" "244;196;150" "238;222;150" "182;220;165" "150;212;200" "150;190;232"
    "190;172;232" "232;172;208" "208;190;165" "168;200;196" "200;204;232" "226;200;200")
GLY_UNICODE=("█" "▓" "▒" "░" "#" "%" "+" "=" "~" "*" ":" "-")
GLY_ASCII=("#" "%" "@" "O" "+" "=" "~" "*" "o" "x" ":" "-")

# _theme_spec R G B -> SPEC
# 256-colour: near-grays use the 24-step gray ramp (232-255), everything else
# the 6x6x6 cube starting at 16. The cube is much coarser than truecolor, which
# is why gray detection comes first.
_theme_spec() {
    local r=$1 g=$2 b=$3 mx mn gr
    if [[ $COLORMODE == truecolor ]]; then
        SPEC="2;$r;$g;$b"
        return 0
    fi
    mx=$r
    ((g > mx)) && mx=$g
    ((b > mx)) && mx=$b
    mn=$r
    ((g < mn)) && mn=$g
    ((b < mn)) && mn=$b
    if ((mx - mn < 10)); then
        gr=$(((r + g + b) / 3))
        if ((gr < 8)); then
            SPEC="5;16"
        elif ((gr > 248)); then
            SPEC="5;231"
        else
            SPEC="5;$((232 + (gr - 8) * 24 / 241))"
        fi
    else
        SPEC="5;$((16 + 36 * ((r * 5 + 127) / 255) + 6 * ((g * 5 + 127) / 255) + (b * 5 + 127) / 255))"
    fi
}

# _theme_def VARNAME R G B : set VARNAME to a foreground escape.
_theme_def() {
    _theme_spec "$2" "$3" "$4"
    printf -v "$1" '\e[38;%sm' "$SPEC"
}

theme_apply() {
    local asc=${CFG[ascii]:-auto} cm=${CFG[colors]:-auto} utf=0 t r g b
    case $asc in
        auto | on | off) ;;
        *) log_die "ascii must be auto, on or off (got '$asc')" ;;
    esac
    case $cm in
        auto | truecolor | 256) ;;
        *) log_die "colors must be auto, truecolor or 256 (got '$cm')" ;;
    esac

    # Locale is read from the environment, as setlocale would, so no fork is needed.
    case ${LC_ALL:-${LC_CTYPE:-${LANG:-}}} in
        *[Uu][Tt][Ff]-8* | *[Uu][Tt][Ff]8*) utf=1 ;;
    esac
    case $asc in
        on) ASCII=1 ;;
        off) ASCII=0 ;;
        *) if ((utf)) && [[ ${TERM:-} != linux ]]; then ASCII=0; else ASCII=1; fi ;;
    esac

    case $cm in
        auto) case ${COLORTERM:-} in truecolor | 24bit) COLORMODE=truecolor ;; *) COLORMODE=256 ;; esac ;;
        *) COLORMODE=$cm ;;
    esac

    # Per https://no-color.org: any non-empty NO_COLOR disables colour.
    NOCOL=0
    [[ -n ${NO_COLOR:-} ]] && NOCOL=1
    # Shaded glyphs replace colour in pies when there is no colour to rely on, and
    # also in ASCII mode, where the half-block characters are not available.
    PIE_GLYPHS=$((NOCOL || ASCII))
    if ((ASCII)); then
        GLY=("${GLY_ASCII[@]}")
    else
        GLY=("${GLY_UNICODE[@]}")
    fi

    PAL=()
    for t in "${PAL_RGB[@]}"; do
        IFS=';' read -r r g b <<<"$t"
        _theme_spec "$r" "$g" "$b"
        PAL+=("$SPEC")
    done
    _theme_spec 150 150 160
    GRAYC=$SPEC # DELETED categories
    _theme_spec 112 118 134
    OTHERC=$SPEC # the "Other (n)" slice
    _theme_spec 122 128 146
    RINGC=$SPEC # empty-month ring

    if ((NOCOL)); then
        C_TXT=''
        C_DIM=''
        C_ACC=''
        C_OK=''
        C_WARN=''
        C_BAD=''
        C_INC=''
        C_EXP=''
        C_XFR=''
        # Reverse video keeps the selection visible without colour.
        BG_SEL=$'\e[7m'
    else
        _theme_def C_TXT 205 210 222
        _theme_def C_DIM 122 128 146
        _theme_def C_ACC 150 190 232
        _theme_def C_OK 168 218 168
        _theme_def C_WARN 236 204 146
        _theme_def C_BAD 236 156 156
        _theme_def C_XFR 178 170 230
        C_INC=$C_OK
        C_EXP=$C_BAD
        _theme_spec 52 60 80
        BG_SEL=$'\e[48;'"$SPEC"'m'
    fi
}

theme_apply
