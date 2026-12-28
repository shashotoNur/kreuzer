# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/datetime.sh - segmented date and time inputs, and the calendar popup
#
# Depends on : draw, input_read_key, canvas_*, text_pad, date_days_in_month, date_weekday
# Provides   : datetime_edit datetime_view datetime_calendar and the helpers below
# Globals    : SEGON SEG_KIND SEG_V SEG_CUR SEG_BUF SEG_OUT CAL_Y CAL_M CAL_D
#
# A date is three segments (day, month, year) and a time two (hour, minute).
# Values are kept as integers, so the widget can only ever produce a valid date
# or time; an empty time is the only empty state, and only time can be cleared.

SEGON=0
SEG_KIND=""
SEG_V=()
SEG_CUR=0
SEG_BUF=""
SEG_OUT=""
SEG_LO=0
SEG_HI=0
SEG_W=2
CAL_Y=2026
CAL_M=1
CAL_D=1
CAL_MONTHS=(January February March April May June July August September October November December)

# datetime_limits INDEX -> SEG_LO SEG_HI SEG_W. The day limit follows the month.
datetime_limits() {
    if [[ $SEG_KIND == date ]]; then
        case $1 in
            0)
                date_days_in_month "${SEG_V[2]}" "${SEG_V[1]}"
                SEG_LO=1
                SEG_HI=$DIM
                SEG_W=2
                ;;
            1)
                SEG_LO=1
                SEG_HI=12
                SEG_W=2
                ;;
            *)
                SEG_LO=1900
                SEG_HI=2999
                SEG_W=4
                ;;
        esac
    else
        case $1 in 0)
            SEG_LO=0
            SEG_HI=23
            ;;
        *)
            SEG_LO=0
            SEG_HI=59
            ;;
        esac
        SEG_W=2
    fi
}

datetime_load() { # kind value
    local today
    SEG_KIND=$1
    SEG_CUR=0
    SEG_BUF=""
    if [[ $1 == date ]]; then
        if [[ $2 =~ ^[0-9]{2}/[0-9]{2}/[0-9]{4}$ ]]; then
            SEG_V=($((10#${2:0:2})) $((10#${2:3:2})) $((10#${2:6:4})))
        else
            printf -v today '%(%d/%m/%Y)T' -1
            SEG_V=($((10#${today:0:2})) $((10#${today:3:2})) $((10#${today:6:4})))
        fi
    elif [[ $2 =~ ^[0-9]{1,2}:[0-9]{2}$ ]]; then
        SEG_V=($((10#${2%%:*})) $((10#${2#*:})))
    else
        SEG_V=("" "")
    fi
}

datetime_result() { # -> SEG_OUT in the same format datetime_load takes
    if [[ $SEG_KIND == date ]]; then
        printf -v SEG_OUT '%02d/%02d/%04d' "${SEG_V[0]}" "${SEG_V[1]}" "${SEG_V[2]}"
    elif [[ -z ${SEG_V[0]} ]]; then
        SEG_OUT=""
    else
        printf -v SEG_OUT '%02d:%02d' "${SEG_V[0]}" "${SEG_V[1]}"
    fi
}

datetime_fit_day() { # keep the day inside the month after the month or year changed
    [[ $SEG_KIND == date ]] || return 0
    date_days_in_month "${SEG_V[2]}" "${SEG_V[1]}"
    ((SEG_V[0] > DIM)) && SEG_V[0]=$DIM
    return 0
}

# An empty time is filled from the clock before it is changed, so Up or a digit
# on "--:--" starts from the current time instead of from midnight.
datetime_fill_empty() {
    local now
    [[ $SEG_KIND == time && -z ${SEG_V[0]} ]] || return 0
    printf -v now '%(%H:%M)T' -1
    SEG_V=($((10#${now%:*})) $((10#${now#*:})))
}

# Applies typed digits to the current segment, clamped to its range.
datetime_commit() {
    local v
    [[ -n $SEG_BUF ]] || return 0
    datetime_limits "$SEG_CUR"
    v=$((10#$SEG_BUF))
    ((v < SEG_LO)) && v=$SEG_LO
    ((v > SEG_HI)) && v=$SEG_HI
    SEG_V[SEG_CUR]=$v
    SEG_BUF=""
    datetime_fit_day
}

# A digit is committed as soon as the segment is full or no further digit could
# keep the value in range ("4" for a day can only be 04), then the cursor moves on.
datetime_digit() {
    local v
    datetime_fill_empty
    SEG_BUF+=$1
    datetime_limits "$SEG_CUR"
    v=$((10#$SEG_BUF))
    if ((${#SEG_BUF} >= SEG_W || v * 10 > SEG_HI)); then
        datetime_commit
        ((SEG_CUR < ${#SEG_V[@]} - 1)) && SEG_CUR=$((SEG_CUR + 1))
    fi
    return 0
}

# Day, hour and minute wrap around; month wraps without touching the year; the
# year stops at its limits.
datetime_step() { # delta
    local v span
    datetime_commit
    datetime_fill_empty
    datetime_limits "$SEG_CUR"
    v=$((SEG_V[SEG_CUR] + $1))
    if [[ $SEG_KIND == date && $SEG_CUR == 2 ]]; then
        ((v < SEG_LO)) && v=$SEG_LO
        ((v > SEG_HI)) && v=$SEG_HI
    else
        span=$((SEG_HI - SEG_LO + 1))
        v=$(((v - SEG_LO) % span))
        ((v < 0)) && v=$((v + span))
        v=$((v + SEG_LO))
    fi
    SEG_V[SEG_CUR]=$v
    datetime_fit_day
}

# datetime_view -> EV : the field as drawn by draw_form while it is being edited.
datetime_view() {
    local i n=${#SEG_V[@]} sep=":" t
    [[ $SEG_KIND == date ]] && sep="/"
    EV=""
    for ((i = 0; i < n; i++)); do
        datetime_limits "$i"
        if ((i == SEG_CUR && ${#SEG_BUF})); then
            t=$SEG_BUF
            while ((${#t} < SEG_W)); do t+=_; done
        elif [[ -z ${SEG_V[i]} ]]; then
            printf -v t '%*s' "$SEG_W" ''
            t=${t// /-}
        else
            printf -v t '%0*d' "$SEG_W" "${SEG_V[i]}"
        fi
        ((i)) && EV+=$sep
        if ((i == SEG_CUR)); then EV+=$'\e[7m'"$t"$'\e[27m'; else EV+=$t; fi
    done
}

# datetime_edit INDEX KIND : edit form field INDEX inline. Status 0 when a value
# was accepted (FV is updated), 1 when cancelled.
datetime_edit() {
    local i=$1 kind=$2 rc=1 now
    datetime_load "$kind" "${FV[i]}"
    EDIT=$i
    SEGON=1
    while :; do
        draw
        input_read_key
        MSG=""
        case $KEY in
            RESIZE | IGNORE) ;;
            EOF | ESC) break ;;
            ENTER)
                datetime_commit
                datetime_result
                FV[i]=$SEG_OUT
                FDIRTY=1
                rc=0
                break
                ;;
            LEFT | h | SHIFT_TAB)
                datetime_commit
                ((SEG_CUR > 0)) && SEG_CUR=$((SEG_CUR - 1))
                ;;
            RIGHT | l | TAB)
                datetime_commit
                ((SEG_CUR < ${#SEG_V[@]} - 1)) && SEG_CUR=$((SEG_CUR + 1))
                ;;
            UP | k | WHEELUP | '+') datetime_step 1 ;;
            DOWN | j | WHEELDOWN | '-') datetime_step -1 ;;
            PGUP) if [[ $kind == time && $SEG_CUR == 1 ]]; then datetime_step 15; else datetime_step 1; fi ;;
            PGDN) if [[ $kind == time && $SEG_CUR == 1 ]]; then datetime_step -15; else datetime_step -1; fi ;;
            [0-9]) datetime_digit "$KEY" ;;
            BACKSPACE)
                if [[ -n $SEG_BUF ]]; then
                    SEG_BUF=${SEG_BUF%?}
                elif [[ $kind == time ]]; then
                    SEG_V=("" "")
                    SEG_CUR=0
                fi
                ;;
            DELETE) [[ $kind == time ]] && {
                SEG_V=("" "")
                SEG_CUR=0
                SEG_BUF=""
            } ;;
            t) if [[ $kind == date ]]; then
                printf -v now '%(%d/%m/%Y)T' -1
                datetime_load date "$now"
            fi ;;
            n) if [[ $kind == time ]]; then
                SEG_V=("" "")
                datetime_fill_empty
                SEG_BUF=""
            fi ;;
            c)
                if [[ $kind == time ]]; then
                    SEG_V=("" "")
                    SEG_CUR=0
                    SEG_BUF=""
                else
                    datetime_commit
                    if datetime_calendar "${SEG_V[2]}" "${SEG_V[1]}" "${SEG_V[0]}"; then
                        SEG_V=("$CAL_D" "$CAL_M" "$CAL_Y")
                        datetime_result
                        FV[i]=$SEG_OUT
                        FDIRTY=1
                        rc=0
                        break
                    fi
                fi
                ;;
        esac
    done
    EDIT=-1
    SEGON=0
    return $rc
}

# ------------------------------------------------------------------ calendar popup
datetime_cal_move() { # days
    local iso
    printf -v iso '%04d-%02d-%02d' "$CAL_Y" "$CAL_M" "$CAL_D"
    iso=$(date -d "$iso $1 day" +%F) || return 0
    CAL_Y=$((10#${iso:0:4}))
    CAL_M=$((10#${iso:5:2}))
    CAL_D=$((10#${iso:8:2}))
}

datetime_cal_month() { # months
    local t=$((CAL_Y * 12 + CAL_M - 1 + $1))
    CAL_Y=$((t / 12))
    CAL_M=$((t % 12 + 1))
    date_days_in_month "$CAL_Y" "$CAL_M"
    ((CAL_D > DIM)) && CAL_D=$DIM
    return 0
}

datetime_calendar_overlay() {
    local w=26 h=11 r c today ty tm td d idx first dim title txt rr cc
    if ((ROWS < 13 || COLS < 28)); then
        canvas_put $((ROWS / 2)) 1 "${C_WARN}Window too small for the calendar${RST}"
        return 0
    fi
    r=$(((ROWS - h) / 2 + 1))
    c=$(((COLS - w) / 2 + 1))
    printf -v today '%(%Y-%m-%d)T' -1
    ty=$((10#${today:0:4}))
    tm=$((10#${today:5:2}))
    td=$((10#${today:8:2}))
    canvas_box "$r" "$c" "$h" "$w" ""
    title="${CAL_MONTHS[CAL_M - 1]} $CAL_Y"
    canvas_put $((r + 1)) $((c + 2 + (22 - ${#title}) / 2)) "${BOLD}${C_ACC}$title${RST}"
    canvas_put $((r + 2)) $((c + 2)) "${C_DIM}Mo Tu We Th Fr Sa Su${RST}"
    date_weekday "$CAL_Y" "$CAL_M" 1
    first=$WD
    date_days_in_month "$CAL_Y" "$CAL_M"
    dim=$DIM
    for ((d = 1; d <= dim; d++)); do
        idx=$((first + d - 1))
        rr=$((r + 3 + idx / 7))
        cc=$((c + 2 + (idx % 7) * 3))
        printf -v txt '%2d' "$d"
        if ((d == CAL_D)); then
            canvas_highlight "$rr" "$cc" 2 "${C_TXT}$txt${RST}"
        elif ((CAL_Y == ty && CAL_M == tm && d == td)); then
            canvas_put "$rr" "$cc" "${BOLD}${C_ACC}$txt${RST}"
        else
            canvas_put "$rr" "$cc" "${C_TXT}$txt${RST}"
        fi
    done
    canvas_put $((r + 9)) $((c + 2)) "${C_DIM}Enter pick  t today${RST}"
}

# datetime_calendar YEAR MONTH DAY -> CAL_Y CAL_M CAL_D. Status 0 when a day was
# picked, 1 when cancelled or when the window is too small to open it.
datetime_calendar() {
    local rc=1 now
    CAL_Y=$1
    CAL_M=$2
    CAL_D=$3
    if ((ROWS < 13 || COLS < 28)); then
        canvas_flash "$C_WARN" "Window too small for the calendar"
        return 1
    fi
    OVERLAY=datetime_calendar_overlay
    while :; do
        draw
        input_read_key
        MSG=""
        case $KEY in
            RESIZE | IGNORE) ;;
            EOF | ESC) break ;;
            ENTER)
                rc=0
                break
                ;;
            LEFT | h) datetime_cal_move -1 ;;
            RIGHT | l) datetime_cal_move 1 ;;
            UP | k | WHEELUP) datetime_cal_move -7 ;;
            DOWN | j | WHEELDOWN) datetime_cal_move 7 ;;
            PGUP | '[') datetime_cal_month -1 ;;
            PGDN | ']') datetime_cal_month 1 ;;
            t)
                printf -v now '%(%Y-%m-%d)T' -1
                CAL_Y=$((10#${now:0:4}))
                CAL_M=$((10#${now:5:2}))
                CAL_D=$((10#${now:8:2}))
                ;;
        esac
    done
    OVERLAY=""
    return $rc
}
