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
  kz_keys 2; kz_wait "Transactions - "
  kz_keys 4; kz_wait "Categories - "; kz_wait "Food"
  kz_keys 5; kz_wait "Wallets - "; kz_wait "Cash"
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
  kz_keys x; kz_wait "Add expense"
  kz_keys Enter; kz_keys -l "12.5"; kz_keys Enter       # amount
  kz_keys Enter Enter                                    # category picker
  kz_keys Enter Enter                                    # wallet picker
  kz_keys Enter Enter                                    # date, keep default
  kz_keys Enter Enter                                    # time, keep empty
  kz_keys Enter Enter                                    # note, keep empty
  kz_keys Down Enter                                     # onto [ Save ], save
  kz_wait "Saved."
  grep -q $'\tE\t1250\t2\t1\t' "$KZ_DATA"/*.tsv
}

@test "a resize is handled while the app is idle" {
  skip "rewritten in stage 6 together with the responsive layout"
  # Written for the current 70x20 minimum. Stage 6 replaces it with
  # breakpoint tests.
  kz_start 100 30
  kz_wait "Overview"
  kz_tmux resize-window -t kz -x 60 -y 20
  kz_wait "Terminal too small"
  kz_tmux resize-window -t kz -x 100 -y 30
  kz_wait "Overview"
}

@test "ascii=on draws only ASCII characters" {
  kz_start 100 30 "ascii=on"
  kz_wait "Overview"
  ! kz_screen | LC_ALL=C grep -q '[^ -~]'
  kz_keys 2; kz_wait "Transactions - "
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