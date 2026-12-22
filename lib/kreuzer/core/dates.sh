# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# core/dates.sh - date input and display
#
# Depends on : date(1) from GNU coreutils
# Provides   : date_parse date_display
# Out-vars   : PD DMY
#
# Dates are typed and shown as DD/MM/YYYY but stored as YYYY-MM-DD, so plain
# string comparison and sort(1) order them chronologically.

# Accepts DD/MM or DD/MM/YYYY (the year defaults to the current one). The round
# trip through `date -d` is the calendar check: it rejects 31/02 and knows leap
# years without reimplementing them.
date_parse() {
  local s=$1 d m y
  [[ $s =~ ^([0-9]{1,2})/([0-9]{1,2})(/([0-9]{4}))?$ ]] || return 1
  d=$((10#${BASH_REMATCH[1]})); m=$((10#${BASH_REMATCH[2]})); y=${BASH_REMATCH[4]:-$(date +%Y)}
  printf -v PD '%04d-%02d-%02d' $((10#$y)) "$m" "$d"
  [[ $(date -d "$PD" +%F 2>/dev/null) == "$PD" ]]
}

# ISO date to display form, by slicing only (no fork).
date_display() { DMY="${1:8:2}/${1:5:2}/${1:0:4}"; }

# date_days_in_month YEAR MONTH -> DIM. Both must be plain integers (no leading
# zero, or the case patterns would not match). Pure arithmetic: the calendar
# calls this per keypress, and a `date` fork each time would be noticeable.
date_days_in_month() {
  case $2 in
    1 | 3 | 5 | 7 | 8 | 10 | 12) DIM=31 ;;
    4 | 6 | 9 | 11) DIM=30 ;;
    *) if (($1 % 4 == 0 && ($1 % 100 != 0 || $1 % 400 == 0))); then DIM=29; else DIM=28; fi ;;
  esac
}

# date_weekday YEAR MONTH DAY -> WD (0 = Monday ... 6 = Sunday). Sakamoto's
# method gives 0 = Sunday; the +6 shifts it to a Monday-first week.
date_weekday() {
  local y=$1 m=$2 d=$3
  local -a t=(0 3 2 5 0 3 5 1 4 6 2 4)
  ((m < 3)) && y=$((y - 1))
  WD=$(((y + y / 4 - y / 100 + y / 400 + t[m - 1] + d + 6) % 7))
}
