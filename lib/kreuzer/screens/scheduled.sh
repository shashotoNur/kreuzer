# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# screens/scheduled.sh - scheduled transactions: one line per rule
#
# Depends on : data/schedule.sh, cli_names_load (cli/schedule.sh), viz/bars.sh
# Provides   : screen_scheduled_load _row _title _viz
# Globals    : SCH_INC SCH_EXP
#
# Raw rows are sched_scan "next" lines: id kind cents cat wal note unit interval
# start end lead k date days. Names come from CNAMES and WNAMES.

SCH_INC=0
SCH_EXP=0

screen_scheduled_load() {
    local today until
    printf -v today '%(%F)T' -1
    sched_scan next "$today"
    ROWS_DATA=("${SCAN[@]}")
    TX=()
    SELECTABLE=1
    cli_names_load
    # The next 30 days are computed here, not while drawing, so moving the
    # cursor never starts a process.
    SCH_INC=0
    SCH_EXP=0
    if ((${#ROWS_DATA[@]})); then
        until=$(date -d "$today +30 days" +%F)
        sched_scan until "$today" "" "$until"
        read -r SCH_INC SCH_EXP < <(printf '%s\n' "${SCAN[@]}" | awk -F'\t' '$2 == "I" { i += $3 } $2 == "E" { e += $3 } END { print i + 0, e + 0 }')
    fi
}

screen_scheduled_row() {
    local -a f
    local sg col st stc ev dsp cat wal note="" c1 c2 c3 c4 rest
    IFS=$'\t' read -ra f <<<"$1"
    if [[ ${f[1]} == I ]]; then
        sg=${f[2]}
        col=$C_INC
    else
        sg=$((-f[2]))
        col=$C_EXP
    fi
    money_format "$sg"
    ((sg >= 0)) && M="+$M"
    cat=${CNAMES[${f[3]}]:-DELETED}
    wal=${WNAMES[${f[4]}]:-DELETED}
    [[ ${f[5]} != - ]] && note=${f[5]}
    case ${f[7]} in
        1) ev="every ${f[6]}" ;;
        1/*) ev="every ${f[7]} ${f[6]}" ;;
        *) ev="every ${f[7]} ${f[6]}s" ;;
    esac
    if [[ ${f[12]} == - ]]; then
        dsp="-"
        st="ended"
        stc=$C_DIM
    else
        dsp="${f[12]:8:2}/${f[12]:5:2}/${f[12]:0:4}"
        if ((f[13] < 0)); then
            st="overdue ${f[13]#-}d"
            stc=$C_BAD
        elif ((f[13] == 0)); then
            st="today"
            stc=$C_WARN
        elif ((f[13] <= f[10])); then
            st="due in ${f[13]}d"
            stc=$C_ACC
        else
            st="in ${f[13]}d"
            stc=$C_DIM
        fi
    fi
    RR2=""
    if ((RH == 2)); then
        text_pad "$dsp  $st" $((LW - 14))
        c1=$PAD
        text_rpad "$M" 12
        RR="${C_DIM}$c1${RST} ${col}$RP${RST}"
        rest="  $cat · $wal · $ev"
        [[ -n $note ]] && rest+=" · $note"
        RR2="${C_TXT}$rest${RST}"
        return 0
    fi
    text_pad "$dsp" 10
    c1=$PAD
    text_pad "$st" 11
    c2=$PAD
    text_rpad "$M" 12
    c3=$RP
    text_pad "$cat" 12
    c4=$PAD
    rest=$ev
    [[ -n $note ]] && rest+=" · $note"
    RR="${C_DIM}$c1${RST} ${stc}$c2${RST} ${col}$c3${RST} ${C_TXT}$c4${RST} ${C_DIM}$rest${RST}"
}

screen_scheduled_title() {
    TL="Scheduled - ${#ROWS_DATA[@]} rules"
    printf -v CH '%-10s %-11s %12s %-12s %s' Next Status Amount Category Every
}

screen_scheduled_viz() {
    local r=$VY nc=$C_INC sg=+ iv
    local -a f
    viz_section "$r" "Next 30 days"
    money_format "$SCH_INC"
    viz_line $((r + 1)) "${C_DIM}Income   ${RST}${C_INC}+$M${RST}"
    money_format "$SCH_EXP"
    viz_line $((r + 2)) "${C_DIM}Expenses ${RST}${C_EXP}-$M${RST}"
    ((SCH_INC < SCH_EXP)) && {
        nc=$C_EXP
        sg=
    }
    money_format $((SCH_INC - SCH_EXP))
    viz_line $((r + 3)) "${C_DIM}Net      ${RST}${nc}$sg$M${RST}"
    ((${#ROWS_DATA[@]})) || {
        viz_line $((r + 5)) "${C_DIM}No scheduled items. Press a to add one.${RST}"
        return 0
    }
    IFS=$'\t' read -ra f <<<"${ROWS_DATA[SEL]}"
    r=$((r + 5))
    viz_section "$r" "Selected"
    date_display "${f[8]}"
    viz_line $((r + 1)) "${C_DIM}Starts   ${RST}${C_TXT}$DMY${RST}"
    if [[ ${f[9]} == - ]]; then iv="no end"; else
        date_display "${f[9]}"
        iv=$DMY
    fi
    viz_line $((r + 2)) "${C_DIM}Ends     ${RST}${C_TXT}$iv${RST}"
    viz_line $((r + 3)) "${C_DIM}Reminder ${RST}${C_TXT}${f[10]} day(s) before${RST}"
    viz_line $((r + 4)) "${C_DIM}Wallet   ${RST}${C_TXT}${WNAMES[${f[4]}]:-DELETED}${RST}"
}
