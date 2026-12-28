#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Date and time widgets, calendar arithmetic, and the field editor's undo and
# wide-character handling.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    export NO_COLOR=1 LC_ALL=C.UTF-8
    [[ $(locale charmap 2>/dev/null) == UTF-8 ]] || skip "no UTF-8 locale (C.UTF-8)"
}

t() { run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; '"$1"; }

@test "days in month, including leap years" {
    t 'for p in "2024 2" "2026 2" "1900 2" "2000 2" "2026 4" "2026 12"; do date_days_in_month $p; printf "%s " "$DIM"; done'
    [ "$output" = "29 28 28 29 30 31 " ]
}

@test "weekday is Monday-first and agrees with date(1)" {
    t 'date_weekday 2026 11 2; a=$WD; date_weekday 2026 11 3; b=$WD; date_weekday 2026 11 8; echo "$a $b $WD"'
    [ "$output" = "0 1 6" ]
    [ "$(date -d 2026-11-02 +%u)" = 1 ]
}

@test "date: the day clamps when the month changes" {
    t 'datetime_load date 31/01/2026; SEG_CUR=1; datetime_step 1; datetime_result; echo "$SEG_OUT"'
    [ "$output" = "28/02/2026" ]
}

@test "date: typing digits fills segments and advances" {
    t 'datetime_load date 01/01/2026; for d in 2 5 1 2; do datetime_digit $d; done; datetime_result; echo "$SEG_OUT"'
    [ "$output" = "25/12/2026" ]
}

@test "date: a digit that cannot grow commits at once" {
    t 'datetime_load date 01/01/2026; datetime_digit 4; datetime_result; echo "$SEG_OUT $SEG_CUR"'
    [ "$output" = "04/01/2026 1" ]
}

@test "date: out-of-range typing is clamped, never invalid" {
    t 'datetime_load date 01/02/2026; datetime_digit 2; datetime_digit 9; datetime_result; echo "$SEG_OUT"'
    [ "$output" = "28/02/2026" ]
}

@test "date: the year stops at its limits" {
    t 'datetime_load date 01/01/1900; SEG_CUR=2; datetime_step -1; datetime_result; echo "$SEG_OUT"'
    [ "$output" = "01/01/1900" ]
}

@test "time: minutes and hours wrap" {
    t 'datetime_load time 23:59; SEG_CUR=1; datetime_step 1; datetime_result; a=$SEG_OUT; datetime_load time 23:59; datetime_step 1; datetime_result; echo "$a $SEG_OUT"'
    [ "$output" = "23:00 00:59" ]
}

@test "time: empty stays empty until changed, then starts from now" {
    t 'datetime_load time ""; datetime_result; a="[$SEG_OUT]"; datetime_step 1; datetime_result; echo "$a $SEG_OUT"'
    [[ $output =~ ^\[\]\ [0-9]{2}:[0-9]{2}$ ]]
}

@test "field editor: undo and redo restore text and cursor" {
    t 'EBUF=ab; EPOS=2; EU_B=(); EU_P=(); RU_B=(); RU_P=(); EU_OP=""
     widget_edit_snapshot type; EBUF=abc; EPOS=3
     widget_edit_undo; a="$EBUF/$EPOS"; widget_edit_redo; echo "$a $EBUF/$EPOS"'
    [ "$output" = "ab/2 abc/3" ]
}

@test "field editor: a typing run is one undo step" {
    t 'EBUF=""; EPOS=0; EU_B=(); EU_P=(); RU_B=(); RU_P=(); EU_OP=""
     widget_edit_insert a; widget_edit_insert b; widget_edit_insert c
     widget_edit_undo; echo "[$EBUF]"'
    [ "$output" = "[]" ]
}

@test "field editor: cursor placement counts cells for wide text" {
    t 'EBUF="日本語"; EPOS=1; widget_edit_view 4; printf "%s" "$EV" | cat -v'
    [ "$output" = "日M-bM-^@..." ] || [[ $output == *'[7m'* ]]
    t 'EBUF="日本語"; EPOS=3; widget_edit_view 4; [[ $EV == "語"$'"'"'\e[7m \e[27m'"'"' ]] && echo yes'
    [ "$output" = yes ]
}
