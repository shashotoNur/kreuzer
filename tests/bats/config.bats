#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Configuration file and key binding behaviour, tested through the real
# modules and the real launcher against a throwaway config directory.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    KZ=$ROOT/bin/kreuzer
    export NO_COLOR=1
    export XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/conf
    mkdir -p "$XDG_CONFIG_HOME/kreuzer"
    CONF=$XDG_CONFIG_HOME/kreuzer/kreuzer.conf
}

# conf LINE... : write the test config, one argument per line.
conf() { printf '%s\n' "$@" >"$CONF"; }

# lib COMMANDS : run COMMANDS after loading the library and the config.
lib() { run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; config_load; config_apply; '"$1"; }

@test "money: prefix symbol with default separators" {
    conf '[general]' 'currency=$'
    lib 'money_format 123456; echo "$M"'
    [ "$output" = '$1,234.56' ]
}

@test "money: alphabetic prefix gets a space" {
    conf '[general]' 'currency=EUR'
    lib 'money_format 123456; echo "$M"'
    [ "$output" = 'EUR 1,234.56' ]
}

@test "money: suffix position, space thousands, comma decimal" {
    conf '[general]' 'currency=EUR' 'currency_pos=suffix' 'thousands=space' 'decimal=,'
    lib 'money_format 123456; echo "$M"'
    [ "$output" = '1 234,56 EUR' ]
}

@test "money: identical separators drop the grouping" {
    conf '[general]' 'currency=$' 'thousands=.' 'decimal=.'
    lib 'money_format 123456; echo "$M"'
    [ "$output" = '$1234.56' ]
}

@test "money: negative amounts keep the sign in front" {
    conf '[general]' 'currency=$'
    lib 'money_format -5; echo "$M"'
    [ "$output" = '-$0.05' ]
}

@test "data_dir expands a leading tilde" {
    conf '[general]' 'data_dir=~/kz'
    lib 'echo "${CFG[data_dir]}"'
    [ "$output" = "$HOME/kz" ]
}

@test "pie_aspect inside the range is used" {
    conf '[general]' 'pie_aspect=2.5'
    lib 'echo "$ASP100"'
    [ "$output" = 250 ]
}

@test "pie_aspect outside the range falls back to 2.0" {
    conf '[general]' 'pie_aspect=9'
    lib 'echo "$ASP100"'
    [ "$output" = 200 ]
}

@test "comments and blank lines are ignored" {
    conf '# top comment' '[general]' '' 'currency=EUR  # trailing'
    lib 'echo "${CFG[currency]}"'
    [ "$output" = EUR ]
}

@test "unknown action in [keys] is fatal" {
    conf '[keys]' 'bogus=x'
    run "$KZ" --dump-keys
    [ "$status" -eq 1 ]
    [[ $output == *"unknown action 'bogus'"* ]]
}

@test "a rebinding shows up in --dump-keys" {
    conf '[keys]' 'quit=Q'
    run "$KZ" --dump-keys
    [ "$status" -eq 0 ]
    [[ $output == *"quit=Q"* ]]
}

@test "the key map follows a rebinding and frees the old key" {
    conf '[keys]' 'quit=Q'
    lib 'keys_build; k=Q; echo "${KEYMAP[$k]}"; k=q; echo "[${KEYMAP[$k]:-}]"'
    [ "${lines[0]}" = quit ]
    [ "${lines[1]}" = "[]" ]
}

@test "several keys per action, with spaces around them" {
    conf '[keys]' 'up = w , UP'
    lib 'keys_build; k=w; echo "${KEYMAP[$k]}"; echo "${KEYMAP[UP]}"'
    [ "${lines[0]}" = up ]
    [ "${lines[1]}" = up ]
}

@test "a key bound twice is rejected with both action names" {
    conf '[keys]' 'up=q'
    lib 'keys_build'
    [ "$status" -eq 1 ]
    [[ $output == *"key 'q' is bound to both 'up' and 'quit'"* ]]
}

@test "an empty binding disables the action" {
    conf '[keys]' 'quit='
    lib 'keys_build; k=q; echo "[${KEYMAP[$k]:-}]"'
    [ "$output" = "[]" ]
}

@test "a written config loads back unchanged" {
    conf '[general]' 'currency=EUR'
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; config_load; CFG[thousands]=space; config_write'
    [ "$status" -eq 0 ]
    lib 'echo "${CFG[currency]}|${CFG[thousands]}"'
    [ "$output" = "EUR|space" ]
}

@test "default bracket and question-mark keys survive unquoted expansion" {
    lib 'keys_build; k="["; echo "${KEYMAP[$k]}"; k="]"; echo "${KEYMAP[$k]}"; k="?"; echo "${KEYMAP[$k]}"'
    [ "${lines[0]}" = prev_month ]
    [ "${lines[1]}" = next_month ]
    [ "${lines[2]}" = help ]
}

@test "month and day labels are English whatever the locale" {
    locale -a | grep -qi '^de_DE' || skip "de_DE locale is not installed"
    LC_ALL=de_DE.UTF-8 run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; MONTH=2026-11; DAY=2026-11-03; LBL_M=; LBL_D=; draw_update_labels; echo "$MONTH_LABEL|$DAY_LABEL"'
    [ "$output" = "November 2026|Tue 03/11/2026" ]
}
