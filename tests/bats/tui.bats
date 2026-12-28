#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Terminal-level tests: the real app in a detached tmux session. Skipped when
# tmux is missing or KREUZER_SKIP_TUI is set (package builds).

load tui_helpers

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    [[ -z ${KREUZER_SKIP_TUI:-} ]] || skip "KREUZER_SKIP_TUI is set"
    command -v tmux >/dev/null || skip "tmux not installed"
    [[ $(LC_ALL=C.UTF-8 locale charmap 2>/dev/null) == UTF-8 ]] || skip "no C.UTF-8 locale"
}

teardown() { kz_tmux kill-server 2>/dev/null || true; }

@test "dashboard shows the screen and the wallet balance" {
    kz_start 100 30
    kz_wait "Overview"
    kz_wait 'Net worth'
    kz_wait '$100.00'
}

@test "number keys switch screens" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys 2
    kz_wait "Transactions - "
    kz_keys 4
    kz_wait "Categories - "
    kz_wait "Food"
    kz_keys 5
    kz_wait "Wallets - "
    kz_wait "Cash"
}

@test "q quits and restores the terminal" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys q
    kz_gone
}

@test "an expense entered through the form is written to the month file" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys x
    kz_wait "Add expense"
    kz_keys Enter
    kz_keys -l "12.5"
    kz_keys Enter       # amount
    kz_keys Enter Enter # category picker
    kz_keys Enter Enter # wallet picker
    kz_keys Enter Enter # date, keep default
    kz_keys Enter Enter # time, keep empty
    kz_keys Enter Enter # note, keep empty
    kz_keys Down Enter  # onto [ Save ], save
    kz_wait "Saved."
    grep -q $'\tE\t1250\t2\t1\t' "$KZ_DATA"/*.tsv
}

@test "ascii=on draws only ASCII characters" {
    kz_start 100 30 "ascii=on"
    kz_wait "Overview"
    ! kz_screen | LC_ALL=C grep -q '[^ -~]'
    kz_keys 2
    kz_wait "Transactions - "
    ! kz_screen | LC_ALL=C grep -q '[^ -~]'
}

@test "colors=256 and colors=truecolor emit the matching escapes" {
    kz_start 100 30 "colors=256"
    kz_wait "Overview"
    out=$(kz_tmux capture-pane -p -e -t kz)
    [[ $out == *"38;5;"* ]]
    [[ $out != *"38;2;"* ]]
    kz_tmux kill-server
    kz_start 100 30 "colors=truecolor"
    kz_wait "Overview"
    out=$(kz_tmux capture-pane -p -e -t kz)
    [[ $out == *"38;2;"* ]]
}

@test "the layout follows the window width, live" {
    kz_start 130 30
    kz_wait "Overview"
    kz_wait "│"
    kz_wait "no data"
    kz_tmux resize-window -t kz -x 100 -y 30
    kz_wait_gone "no data" # charts leave below 120 columns
    kz_wait "1 Dashboard"
    kz_tmux resize-window -t kz -x 60 -y 24
    kz_wait_gone "│" # the tab bar replaces the sidebar
    kz_wait "1 Dashboard"
    kz_tmux resize-window -t kz -x 130 -y 30
    kz_wait "no data"
}

@test "a window below the floor shows a message and recovers" {
    kz_start 100 30
    kz_wait "Overview"
    kz_tmux resize-window -t kz -x 19 -y 10
    kz_wait "Too small"
    kz_tmux resize-window -t kz -x 100 -y 30
    kz_wait "Overview"
}

@test "narrow terminals show transactions as cards" {
    kz_seed_rows 3
    kz_start 44 24
    kz_wait "Overview"
    kz_keys 2
    kz_wait "Food · Cash · n1"
}

@test "the mouse wheel and Ctrl-D move the selection" {
    kz_seed_rows 6
    kz_start 100 30
    kz_wait "Overview"
    kz_keys 2
    kz_wait "1/6"
    kz_keys -l $'\e[<65;5;5M'
    kz_wait "4/6"
    kz_keys -l $'\e[<64;5;5M'
    kz_wait "1/6"
}

@test "a form taller than the window scrolls to keep the cursor visible" {
    kz_start 100 12
    kz_wait "Overview"
    kz_keys x
    kz_wait "Add expense"
    kz_keys Down Down Down Down Down Down
    kz_wait "[ Save ]"
    [[ $(kz_screen) != *"Add expense"* ]] # the title has scrolled out
    kz_keys g
    kz_wait "Add expense"
}

@test "the help list scrolls on a short window" {
    kz_start 100 12
    kz_wait "Overview"
    kz_keys '?'
    kz_wait "Keys - config"
    [[ $(kz_screen) != *"quit"* ]] # last entry is below the fold
    kz_keys Down Down Down Down Down Down Down Down Down Down Down Down
    kz_wait "quit"
}

@test "the full-screen chart view scrolls" {
    kz_seed_rows 3
    kz_start 60 20
    kz_wait "Overview"
    kz_keys v
    kz_wait "Income  +"
    [[ $(kz_screen) != *"Expenses  -"* ]] # second pie starts below the window
    kz_keys -l $'\e[<65;5;5M'
    kz_keys -l $'\e[<65;5;5M'
    kz_wait "Expenses  -"
    kz_keys -l $'\e[<64;5;5M'
    kz_keys -l $'\e[<64;5;5M'
    kz_wait_gone "Expenses  -"
}

@test "categories become cards on narrow terminals" {
    kz_start 44 24
    kz_wait "Overview"
    kz_keys 4
    kz_wait "no quota"
}

@test "a new entry opens with today's date and the current time" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys x
    kz_wait "Add expense"
    kz_wait_re "Date +$(date +%d/%m/%Y)"
    kz_wait_re "Time +[0-9]{2}:[0-9]{2}"
}

@test "typing digits sets the date segments" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys x
    kz_wait "Add expense"
    kz_keys Down Down Down Enter
    kz_keys -l 0503
    kz_keys Enter
    kz_wait_re "Date +05/03/[0-9]{4}"
}

@test "the time can be cleared and shows --:--" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys x
    kz_wait "Add expense"
    kz_keys Down Down Down Down Enter
    kz_keys c Enter
    kz_wait "--:--"
}

@test "the calendar opens and closes" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys x
    kz_wait "Add expense"
    kz_keys Down Down Down Enter c
    kz_wait "Mo Tu We Th Fr Sa Su"
    kz_keys Escape
    kz_wait_gone "Mo Tu We Th Fr Sa Su"
}

@test "u undoes an accepted field in a form" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys x
    kz_wait "Add expense"
    kz_keys Enter
    kz_keys -l 5
    kz_keys Enter
    kz_wait_re "Amount +5.00"
    kz_keys u
    kz_wait_re "Amount +-"
}

# seed_tree : parent 5 (100.00) with children 6 (60.00) and 7 (40.00), this month.
seed_tree() {
    local ym
    ym=$(date +%Y-%m)
    mkdir -p "$BATS_TEST_TMPDIR/data"
    printf '5\t%s-03\t-\tE\t10000\t2\t1\t-\tdinner\t-\n6\t%s-03\t-\tE\t6000\t2\t1\t-\tpizza\t5\n7\t%s-03\t-\tE\t1000\t2\t1\t-\tdrinks\t5\n' \
        "$ym" "$ym" "$ym" >"$BATS_TEST_TMPDIR/data/$ym.tsv"
}

@test "sub-entries start collapsed, expand with o, and never change the totals" {
    seed_tree
    kz_start 100 30
    kz_wait "Overview"
    kz_keys 2
    kz_wait "Transactions - "
    kz_wait "[2] dinner"
    [[ $(kz_screen) != *pizza* ]]
    kz_keys o
    kz_wait "pizza"
    kz_wait "drinks"
    kz_wait "└"
    kz_keys 1
    kz_wait '-$100.00'
    [[ $(kz_screen) != *'$160.00'* ]]
}

@test "A opens the sub-entry form with the room left in the parent" {
    seed_tree
    kz_start 100 30
    kz_wait "Overview"
    kz_keys 2
    kz_wait "[2] dinner"
    kz_keys A
    kz_wait "Add sub-entry to dinner"
    kz_wait "Left in dinner"
    kz_keys Enter
    kz_keys -l 10
    kz_keys Enter
    kz_wait '→ $20.00'
}

@test "u undoes an entry added through the form, after a confirmation; U redoes it" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys x
    kz_wait "Add expense"
    kz_keys Enter
    kz_keys -l "12.5"
    kz_keys Enter
    kz_keys Enter Enter Enter Enter Enter Enter Enter Enter
    kz_keys Down Enter
    kz_wait "Saved."
    grep -q $'\tE\t1250\t' "$KZ_DATA"/*.tsv
    kz_keys u
    kz_wait "removes 1 transaction"
    kz_keys y
    kz_wait "Undone: Add expense"
    run grep -q $'\tE\t1250\t' "$KZ_DATA"/*.tsv
    [ "$status" -ne 0 ]
    kz_keys U
    kz_wait "Redone: Add expense"
    grep -q $'\tE\t1250\t' "$KZ_DATA"/*.tsv
}

@test "9 opens the Scheduled screen with the rule" {
    kz_seed_sched +3 1 week 1
    kz_start 100 30
    kz_wait "Overview"
    kz_keys 9
    kz_wait "Scheduled - 1 rules"
    kz_wait "gym"
    kz_wait "every week"
}

@test "due items are offered at start; n skips and the rule moves on" {
    kz_seed_sched -1 1 week 1
    kz_start 100 30
    kz_wait "Scheduled transactions due"
    kz_wait "overdue 1d"
    kz_keys n
    kz_wait "Overview"
    kz_wait_gone "Scheduled transactions due"
    [ "$(awk -F'\t' '{ print $12 }' "$KZ_DATA/meta/schedule.tsv")" = 1 ]
}

@test "Esc postpones the decision and changes nothing" {
    kz_seed_sched -1 1 week 1
    kz_start 100 30
    kz_wait "Scheduled transactions due"
    kz_keys Escape
    kz_wait_gone "Scheduled transactions due"
    [ "$(awk -F'\t' '{ print $12 }' "$KZ_DATA/meta/schedule.tsv")" = 0 ]
}

@test "confirming from the popup opens the prefilled form, books it, and moves on" {
    kz_seed_sched -1 1 week 1
    kz_start 100 30
    kz_wait "Scheduled transactions due"
    kz_keys Enter
    kz_wait "Confirm scheduled expense"
    kz_wait_re "Amount +40.00"
    kz_keys Down Down Down Down Down Down Enter
    kz_wait "Saved."
    grep -q $'\tE\t4000\t' "$KZ_DATA"/*.tsv
    [ "$(awk -F'\t' '{ print $12 }' "$KZ_DATA/meta/schedule.tsv")" = 1 ]
}

@test "the future view projects pending items and returns to now" {
    kz_seed_sched +2 1 day 100
    kz_start 100 30
    kz_wait "Overview"
    kz_keys 5
    kz_wait "f: future"
    kz_keys f f
    kz_wait "projected to"
    kz_wait '$60.00'
    kz_keys f f
    kz_keys Enter
    kz_wait "f: future"
}

@test "the calculator evaluates live, sends to a column, reuses ans, and persists" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys '='
    kz_wait "Calculator"
    kz_keys -l "2+3"
    kz_wait "= 5.00"
    kz_keys Enter
    kz_wait_re '2\+3 +5\.00'
    grep -q $'^L\t-\t2+3\t5.00$' "$KZ_DATA/meta/calc.tsv"
    kz_keys -l "ans*2"
    kz_wait "= 10.00"
    kz_keys Right
    kz_wait_re 'ans\*2 +10\.00'
    grep -q $'^R\t-\tans\\*2\t10.00$' "$KZ_DATA/meta/calc.tsv"
    kz_keys Escape
    kz_wait_gone "Calculator"
    kz_keys '='
    kz_wait "ans 10.00"
    kz_wait_re '2\+3 +5\.00'
}

@test "the calculator shows a message for a bad expression and does not send it" {
    kz_start 100 30
    kz_wait "Overview"
    kz_keys '='
    kz_wait "Calculator"
    kz_keys -l "5/0"
    kz_wait "division by zero"
    kz_keys Enter
    kz_wait "Not sent"
    [ ! -s "$KZ_DATA/meta/calc.tsv" ]
}

@test "the calculator stacks its columns on a narrow terminal" {
    kz_start 44 24
    kz_wait "Overview"
    kz_keys '='
    kz_wait "Calculator"
    kz_wait "Left"
    kz_wait "Right"
}
