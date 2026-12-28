#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Encryption at rest. Tests that need a working FUSE mount skip themselves when
# gocryptfs or FUSE is not usable here (CI, containers, package builds).

setup() {
    export ROOT
    ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
    KZ=$ROOT/bin/kreuzer
    export NO_COLOR=1 LC_ALL=C.UTF-8
    export XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/conf XDG_RUNTIME_DIR=$BATS_TEST_TMPDIR/run
    D=$BATS_TEST_TMPDIR/data
    CONF=$XDG_CONFIG_HOME/kreuzer/kreuzer.conf
    PW=$BATS_TEST_TMPDIR/pw
    BAD=$BATS_TEST_TMPDIR/bad
    mkdir -p -m 700 "$XDG_RUNTIME_DIR"
    mkdir -p "$XDG_CONFIG_HOME/kreuzer" "$D/meta"
    printf '[general]\ndata_dir=%s\ncurrency=$\n' "$D" >"$CONF"
    printf '1\tCash\t10000\t2026-01-01\t-\t-\t1\n' >"$D/meta/wallets.tsv"
    printf '3\tE\tFood\t1\n' >"$D/meta/categories.tsv"
    echo 2 >"$D/meta/version"
    echo 10 >"$D/meta/seq"
    printf 'correct horse\n' >"$PW"
    printf 'wrong\n' >"$BAD"
    chmod 600 "$PW" "$BAD"
}

teardown() {
    local fm
    fm=$(command -v fusermount3 || command -v fusermount) || return 0
    "$fm" -uz "$XDG_RUNTIME_DIR/kreuzer/data" 2>/dev/null || true
}

kz() { run "$KZ" "$@" </dev/null; }
mounted() { grep -q "$XDG_RUNTIME_DIR/kreuzer/data" /proc/self/mountinfo; }

need_fuse() {
    local t=$BATS_TEST_TMPDIR/probe fm
    command -v gocryptfs >/dev/null || skip "gocryptfs not installed"
    fm=$(command -v fusermount3 || command -v fusermount) || skip "fusermount not installed"
    [[ -w /dev/fuse ]] || skip "/dev/fuse is not usable"
    mkdir -p "$t/c" "$t/m"
    printf 'x\n' >"$t/pw"
    gocryptfs -q -init -passfile "$t/pw" "$t/c" >/dev/null 2>&1 || skip "gocryptfs init failed"
    gocryptfs -q -passfile "$t/pw" "$t/c" "$t/m" >/dev/null 2>&1 || skip "cannot mount FUSE here"
    "$fm" -u "$t/m" 2>/dev/null
}

@test "paths: encrypted data lives in the runtime directory, the lock outside the mount" {
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; CFG[data_dir]=/x/d; CFG[encrypted]=on; store_set_paths; echo "$DATA|$LOCKF|$CIPHER"'
    [ "$output" = "$XDG_RUNTIME_DIR/kreuzer/data|$XDG_RUNTIME_DIR/kreuzer/lock|/x/d.enc" ]
}

@test "paths: plain data keeps the lock inside the data directory" {
    run bash -c 'source "$ROOT/lib/kreuzer/main.sh"; CFG[data_dir]=/x/d; store_set_paths; echo "$DATA|$LOCKF"'
    [ "$output" = "/x/d|/x/d/.lock" ]
}

@test "an invalid encrypted setting is rejected" {
    printf 'encrypted=maybe\n' >>"$CONF"
    kz --check
    [ "$status" -eq 1 ]
    [[ $output == *"encrypted must be on or off"* ]]
}

@test "--check reports the encryption state" {
    kz --check
    [[ $output == *"encryption: off"* ]]
}

@test "encrypt: ciphertext has no plaintext, the interface and CLI read it, nothing stays mounted" {
    need_fuse
    "$KZ" tx add -e -a 12.5 -c Food -w Cash -d 03/11/2026 -n secretlunch
    kz encrypt --passfile "$PW" --yes
    [ "$status" -eq 0 ]
    grep -q '^encrypted=on' "$CONF"
    [ ! -d "$D" ]
    compgen -G "$D.plain-*" >/dev/null
    compgen -G "$D.pre-encrypt.*.tar.gz" >/dev/null
    ! grep -rqa secretlunch "$D.enc"
    ! mounted
    kz tx list --month 2026-11 --passfile "$PW" --format tsv
    [ "$status" -eq 0 ]
    [[ $output == *secretlunch* ]]
    ! mounted
    kz verify --passfile "$PW"
    [ "$status" -eq 0 ]
}

@test "a wrong passphrase fails and leaves nothing mounted" {
    need_fuse
    "$KZ" encrypt --passfile "$PW" --yes
    kz tx list --passfile "$BAD"
    [ "$status" -ne 0 ]
    [[ $output == *"could not unlock"* ]]
    ! mounted
}

@test "an encrypted directory cannot be read without a terminal or a passfile" {
    need_fuse
    "$KZ" encrypt --passfile "$PW" --yes
    run "$KZ" tx list </dev/null
    [ "$status" -ne 0 ]
    [[ $output == *"--passfile"* ]]
}

@test "decrypt: the data is back in plaintext, identical, and stays that way" {
    need_fuse
    "$KZ" tx add -e -a 12.5 -c Food -w Cash -d 03/11/2026 -n secretlunch
    before=$(cat "$D/2026-11.tsv")
    "$KZ" encrypt --passfile "$PW" --yes --delete-plain
    kz decrypt --passfile "$PW" --yes --remove-encrypted
    [ "$status" -eq 0 ]
    grep -q '^encrypted=off' "$CONF"
    [ "$(cat "$D/2026-11.tsv")" = "$before" ]
    [ ! -d "$D.enc" ]
    ! mounted
    kz verify
    [ "$status" -eq 0 ]
    kz tx list --month 2026-11 --format tsv
    [[ $output == *secretlunch* ]]
}

@test "backup of encrypted data holds only ciphertext" {
    need_fuse
    "$KZ" tx add -e -a 1 -c Food -w Cash -d 03/11/2026 -n secretlunch
    "$KZ" encrypt --passfile "$PW" --yes --delete-plain
    kz backup
    [ "$status" -eq 0 ]
    ! tar -xzOf "$output" | grep -aq secretlunch
}

@test "a stale mount from a crash is cleared on the next start" {
    need_fuse
    command -v pkill >/dev/null || skip "pkill not installed"
    "$KZ" tx add -e -a 1 -c Food -w Cash -d 03/11/2026 -n secretlunch
    "$KZ" encrypt --passfile "$PW" --yes --delete-plain
    mkdir -p "$XDG_RUNTIME_DIR/kreuzer/data"
    chmod 700 "$XDG_RUNTIME_DIR/kreuzer"
    gocryptfs -q -passfile "$PW" "$D.enc" "$XDG_RUNTIME_DIR/kreuzer/data"
    pkill -9 -f "gocryptfs.*$XDG_RUNTIME_DIR/kreuzer/data"
    sleep 0.3
    kz tx list --month 2026-11 --passfile "$PW" --format tsv
    [ "$status" -eq 0 ]
    [[ $output == *secretlunch* ]]
}
