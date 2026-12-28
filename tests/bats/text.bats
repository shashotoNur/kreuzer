#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Display-width helpers: ASCII fast path, CJK, combining marks, emoji,
# width-aware padding and clipping.

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    export NO_COLOR=1 LC_ALL=C.UTF-8
    [[ $(locale charmap 2>/dev/null) == UTF-8 ]] || skip "no UTF-8 locale (C.UTF-8)"
}

# t COMMANDS : run COMMANDS with the library loaded.
t() { run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; '"$1"; }

@test "ASCII width equals length" {
    t 'text_width "hello"; echo "$TW"'
    [ "$output" = 5 ]
}

@test "CJK characters take two cells" {
    t 'text_width "日本語"; echo "$TW"'
    [ "$output" = 6 ]
}

@test "accents and combining marks take one cell" {
    t 'text_width "é"; a=$TW; text_width "$(printf "e\xcc\x81")"; echo "$a $TW"'
    [ "$output" = "1 1" ]
}

@test "emoji take two cells" {
    t 'text_width "😀"; echo "$TW"'
    [ "$output" = 2 ]
}

@test "box drawing, blocks and arrows take one cell" {
    t 'text_width "─█↓‹"; echo "$TW"'
    [ "$output" = 4 ]
}

@test "padding ASCII is unchanged" {
    t 'text_pad abc 5; echo "[$PAD]"'
    [ "$output" = "[abc  ]" ]
}

@test "padding counts cells, not characters" {
    t 'text_pad "日本" 6; echo "[$PAD]"'
    [ "$output" = "[日本  ]" ]
}

@test "clipping never splits a wide character" {
    t 'text_pad "日本語" 5; echo "[$PAD]"'
    [ "$output" = "[日本 ]" ]
}

@test "right alignment keeps the right end" {
    t 'text_rpad "日本語" 5; echo "[$RP]"'
    [ "$output" = "[ 本語]" ]
}

@test "the status message is clipped by cells" {
    t 'COLS=10; canvas_flash "" "日本語日本語"; [[ $MSG == "日本語"$'"'"'\e[0m'"'"' ]] && echo yes'
    [ "$output" = yes ]
}
