# SPDX-License-Identifier: GPL-3.0-or-later
#
# Helpers for tui.bats: run the real app inside a detached tmux session, send
# keys, and read the screen back.

kz_tmux() { tmux -L "kz-$$-$BATS_TEST_NUMBER" "$@"; }

# kz_start COLS ROWS [CONFIG_LINE...] : extra lines go into the [general] section.
kz_start() {
    local cols=$1 rows=$2; shift 2
    KZ_DATA=$BATS_TEST_TMPDIR/data
    mkdir -p "$BATS_TEST_TMPDIR/conf/kreuzer" "$KZ_DATA/meta"
    printf '[general]\ndata_dir=%s\ncurrency=$\n' "$KZ_DATA" >"$BATS_TEST_TMPDIR/conf/kreuzer/kreuzer.conf"
    (($#)) && printf '%s\n' "$@" >>"$BATS_TEST_TMPDIR/conf/kreuzer/kreuzer.conf"
    # A wallet and categories must exist, otherwise the app asks setup questions
    # on the plain terminal. The id counter starts above the seeded ids.
    printf '1\tCash\t10000\t2026-01-01\t-\t-\t1\n' >"$KZ_DATA/meta/wallets.tsv"
    printf '2\tE\tFood\t1\n3\tI\tSalary\t2\n' >"$KZ_DATA/meta/categories.tsv"
    echo 10 >"$KZ_DATA/meta/seq"
    kz_tmux new-session -d -s kz -x "$cols" -y "$rows" \
        "env -u NO_COLOR XDG_CONFIG_HOME=$(printf %q "$BATS_TEST_TMPDIR/conf") LC_ALL=C.UTF-8 TERM=xterm-256color COLORTERM=truecolor $(printf %q "$ROOT/bin/kreuzer")"
}

kz_screen() { kz_tmux capture-pane -p -t kz; }
kz_keys() { kz_tmux send-keys -t kz "$@"; }

# kz_wait TEXT : poll the screen for up to five seconds.
kz_wait() {
    local i
    for ((i = 0; i < 50; i++)); do
        kz_screen | grep -qF -- "$1" && return 0
        sleep 0.1
    done
    echo "timed out waiting for: $1" >&2
    kz_screen >&2
    return 1
}

# kz_gone : wait for the session to end (the app quit).
kz_gone() {
    local i
    for ((i = 0; i < 30; i++)); do
        kz_tmux has-session -t kz 2>/dev/null || return 0
        sleep 0.1
    done
    return 1
}

# kz_wait_gone TEXT : poll until the text is no longer on the screen.
kz_wait_gone() {
    local i
    for ((i = 0; i < 50; i++)); do
        kz_screen | grep -qF -- "$1" || return 0
        sleep 0.1
    done
    echo "timed out waiting for this to vanish: $1" >&2
    kz_screen >&2
    return 1
}

# kz_seed_rows N : N expenses in the current month, notes n1..nN. Call before kz_start.
kz_seed_rows() {
    local i ym
    ym=$(date +%Y-%m)
    mkdir -p "$BATS_TEST_TMPDIR/data"
    for ((i = 1; i <= $1; i++)); do
        printf '%s\t%s-0%d\t-\tE\t%d\t2\t1\t-\tn%d\n' $((100 + i)) "$ym" "$i" $((i * 100)) "$i"
    done >"$BATS_TEST_TMPDIR/data/$ym.tsv"
}

# kz_wait_re REGEX : like kz_wait, with an extended regular expression.
kz_wait_re() {
    local i
    for ((i = 0; i < 50; i++)); do
        kz_screen | grep -qE -- "$1" && return 0
        sleep 0.1
    done
    echo "timed out waiting for: $1" >&2
    kz_screen >&2
    return 1
}

# kz_seed_sched START_OFFSET LEAD UNIT EVERY : one schedule (id 11, expense 40.00,
# Food, Cash, note gym) starting START_OFFSET days from today ("-1", "+2").
# Call before kz_start.
kz_seed_sched() {
    mkdir -p "$BATS_TEST_TMPDIR/data/meta"
    printf '11\tE\t4000\t2\t1\tgym\t%s\t%s\t%s\t-\t%s\t0\t-\n' "$3" "$4" "$(date -d "$1 days" +%F)" "$2" \
        >"$BATS_TEST_TMPDIR/data/meta/schedule.tsv"
}
