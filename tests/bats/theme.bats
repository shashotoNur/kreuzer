#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Display and colour fallbacks: colour mapping, mode detection, ASCII
# transliteration.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    export XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/conf
}

# t COMMANDS : run COMMANDS with the library loaded and NO_COLOR unset.
t() { run env -u NO_COLOR bash -c 'source "$ROOT/lib/kreuzer/main.sh"; '"$1"; }

@test "256-colour: a pastel maps into the colour cube" {
    t 'COLORMODE=256; _theme_spec 240 160 160; echo "$SPEC"'
    [ "$output" = "5;217" ]
}

@test "256-colour: grays use the gray ramp" {
    t 'COLORMODE=256; _theme_spec 150 150 150; echo "$SPEC"'
    [ "$output" = "5;246" ]
}

@test "256-colour: black and white map to the cube ends" {
    t 'COLORMODE=256; _theme_spec 0 0 0; a=$SPEC; _theme_spec 255 255 255; echo "$a $SPEC"'
    [ "$output" = "5;16 5;231" ]
}

@test "truecolor spec keeps the components" {
    t 'COLORMODE=truecolor; _theme_spec 1 2 3; echo "$SPEC"'
    [ "$output" = "2;1;2;3" ]
}

@test "ascii=auto: UTF-8 terminal stays unicode" {
    t 'CFG[ascii]=auto; LC_ALL=C.UTF-8; TERM=xterm-kitty; theme_apply; echo "$ASCII"'
    [ "$output" = 0 ]
}

@test "ascii=auto: non-UTF-8 locale switches to ASCII" {
    t 'CFG[ascii]=auto; LC_ALL=C; TERM=xterm-kitty; theme_apply; echo "$ASCII"'
    [ "$output" = 1 ]
}

@test "ascii=auto: the Linux console switches to ASCII" {
    t 'CFG[ascii]=auto; LC_ALL=C.UTF-8; TERM=linux; theme_apply; echo "$ASCII"'
    [ "$output" = 1 ]
}

@test "ascii=on and ascii=off override detection" {
    t 'LC_ALL=C; CFG[ascii]=off; theme_apply; a=$ASCII; LC_ALL=C.UTF-8; CFG[ascii]=on; theme_apply; echo "$a $ASCII"'
    [ "$output" = "0 1" ]
}

@test "colors=auto follows COLORTERM" {
    t 'CFG[colors]=auto; COLORTERM=truecolor; theme_apply; a=$COLORMODE; unset COLORTERM; theme_apply; echo "$a $COLORMODE"'
    [ "$output" = "truecolor 256" ]
}

@test "invalid ascii and colors values are rejected" {
    t 'CFG[ascii]=maybe; theme_apply'
    [ "$status" -eq 1 ]
    [[ $output == *"ascii must be auto, on or off"* ]]
    t 'CFG[colors]=16; theme_apply'
    [ "$status" -eq 1 ]
    [[ $output == *"colors must be auto, truecolor or 256"* ]]
}

@test "256-colour mode reaches the palette and the escapes" {
    t 'CFG[colors]=256; theme_apply; echo "${PAL[0]}"; [[ $C_ACC == *"38;5;"* ]] && echo escape'
    [ "${lines[0]}" = "5;217" ]
    [ "${lines[1]}" = escape ]
}

@test "NO_COLOR clears colours and selects glyph pies" {
    run env NO_COLOR=1 bash -c 'source "$ROOT/lib/kreuzer/main.sh"; theme_apply; echo "$NOCOL $PIE_GLYPHS [$C_TXT]"'
    [ "$output" = "1 1 []" ]
}

@test "ASCII slice glyphs are all distinct" {
    t 'CFG[ascii]=on; theme_apply; printf "%s\n" "${GLY[@]}" | sort -u | wc -l'
    [ "$output" = 12 ]
}

@test "transliteration replaces box, bar and arrow glyphs" {
    t 'BUF="╭──╮ █░ ▁▇ ‹› ↓"; canvas_to_ascii; echo "$BUF"'
    [ "$output" = "+--+ #. _* <> v" ]
}

@test "--check reports the display mode" {
    LC_ALL=C run "$ROOT/bin/kreuzer" --check
    [ "$status" -eq 0 ]
    [[ $output == *"display: ascii"* ]]
}
