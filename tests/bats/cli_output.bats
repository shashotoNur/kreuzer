#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# JSON output and shell completion, through the real launcher against a
# throwaway data directory. Ids start at 11 (the counter is seeded at 10).

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    KZ=$ROOT/bin/kreuzer
    export NO_COLOR=1 LC_ALL=C.UTF-8
    export XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/conf
    D=$BATS_TEST_TMPDIR/data
    mkdir -p "$XDG_CONFIG_HOME/kreuzer" "$D/meta"
    printf '[general]\ndata_dir=%s\ncurrency=$\n' "$D" >"$XDG_CONFIG_HOME/kreuzer/kreuzer.conf"
    printf '1\tCash\t10000\t2026-01-01\t-\t-\t1\n2\tBank\t0\t2026-01-01\t-\t-\t2\n' >"$D/meta/wallets.tsv"
    printf '3\tE\tFood\t1\n4\tI\tSalary\t2\n' >"$D/meta/categories.tsv"
    echo 2 >"$D/meta/version"
    echo 10 >"$D/meta/seq"
}

kz() { run "$KZ" "$@"; }
need_python() { command -v python3 >/dev/null || skip "python3 not installed"; }

@test "json: valid output with numbers, nulls and escaping" {
    need_python
    "$KZ" tx add -e -a 12.5 -c Food -w Cash -d 03/11/2026 -n 'say "hi" \ 日本'
    kz tx list --month 2026-11 --format json
    [ "$status" -eq 0 ]
    printf '%s' "$output" | python3 -c '
import json, sys
r = json.load(sys.stdin)[0]
assert r["id"] == 11 and r["amount"] == -12.5, r
assert r["time"] is None and r["parent"] is None, r
assert r["category"] == "Food" and r["date"] == "2026-11-03", r
assert r["note"] == "say \"hi\" \\ 日本", r["note"]
'
}

@test "json: an empty list is []" {
    kz tx list --month 2026-11 --format json
    [ "$output" = "[]" ]
}

@test "json: budget show is one object, wallet list has null bounds" {
    need_python
    kz budget show --month 2026-11 --format json
    printf '%s' "$output" | python3 -c '
import json, sys
d = json.load(sys.stdin)
assert d["month"] == "2026-11" and d["budget"] is None and d["spent"] == 0, d'
    kz wallet list --format json
    printf '%s' "$output" | python3 -c '
import json, sys
d = json.load(sys.stdin)
assert d[0]["balance"] == 100 and d[0]["lower"] is None, d'
}

@test "json: control characters are escaped" {
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; printf "k\tv\nx\ta\001b\n" | cli_emit_json'
    [[ $output == *'"v":"a\u0001b"'* ]]
}

@test "format: an unknown format is a usage error" {
    kz tx list --format xml
    [ "$status" -eq 2 ]
    [[ $output == *"table, tsv or json"* ]]
}

@test "complete: commands and verbs" {
    kz __complete t
    [ "$output" = $'tx\ntrash' ]
    kz __complete tx ""
    [ "$output" = $'add\ntransfer\nlist\nshow\nedit\ndelete' ]
    kz __complete wallet d
    [ "$output" = delete ]
}

@test "complete: category and wallet names, with a prefix" {
    kz __complete tx add -c ""
    [ "$output" = $'Food\nSalary' ]
    kz __complete tx add --category Sa
    [ "$output" = Salary ]
    kz __complete tx add -w ""
    [ "$output" = $'Bank\nCash' ]
}

@test "complete: options, formats and positionals" {
    kz __complete tx add --am
    [ "$output" = --amount ]
    kz __complete tx list -f ""
    [ "$output" = $'table\ntsv\njson' ]
    "$KZ" tx add -e -a 5 -c Food -w Cash
    kz __complete tx show ""
    [ "$output" = 11 ]
    kz __complete category delete F
    [ "$output" = Food ]
    "$KZ" tx delete 11 --yes
    kz __complete trash restore ""
    [[ $output =~ ^[0-9]+$ ]]
}

@test "complete: names with spaces are returned whole" {
    "$KZ" category add "Eating out" --expense
    kz __complete tx add -c E
    [ "$output" = "Eating out" ]
}

@test "complete: a missing data directory gives nothing and creates nothing" {
    rm -rf "$D"
    kz __complete tx add -c ""
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    [ ! -e "$D" ]
}

@test "completion: scripts are generated and parse" {
    run "$KZ" completion bash
    [ "$status" -eq 0 ]
    printf '%s\n' "$output" | bash -n
    run "$KZ" completion zsh
    [[ $output == '#compdef kreuzer'* ]]
    run "$KZ" completion fish
    [[ $output == *'complete -c kreuzer'* ]]
    run "$KZ" completion tcsh
    [ "$status" -eq 2 ]
    if command -v zsh >/dev/null; then
        "$KZ" completion zsh >"$BATS_TEST_TMPDIR/_k"
        zsh -n "$BATS_TEST_TMPDIR/_k"
    fi
    if command -v fish >/dev/null; then
        "$KZ" completion fish >"$BATS_TEST_TMPDIR/k.fish"
        fish -n "$BATS_TEST_TMPDIR/k.fish"
    fi
}

@test "bash completion: replies are filtered and escape spaces" {
    "$KZ" category add "Eating out" --expense
    run env PATH="$ROOT/bin:$PATH" bash -c '
    source <("$ROOT/bin/kreuzer" completion bash)
    COMP_WORDS=(kreuzer tx add -c E); COMP_CWORD=4
    _kreuzer; printf "%s\n" "${COMPREPLY[@]}"'
    [ "$output" = 'Eating\ out' ]
}
