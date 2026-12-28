#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# tools/bench.sh - timing harness on synthetic data
#
# Usage: tools/bench.sh run [--encrypted] [--label NAME] [--runs N] [--years Y]
#                           [--rows R] [--dir DIR] [--no-gen]
#        tools/bench.sh compare LABEL_A LABEL_B
#        tools/bench.sh clean
#
# Never touches your real data: everything lives in DIR (default
# ~/.cache/kreuzer-bench). Put DIR on a real disk: on tmpfs the numbers are
# better than what you will see in daily use.

export LC_ALL=C.UTF-8 NO_COLOR=1
ROOT=$(cd "${BASH_SOURCE[0]%/*}/.." && pwd)
KZ=$ROOT/bin/kreuzer
YEARS=10
ROWS=300
RUNS=7
ENC=0
LABEL=""
NOGEN=0
DIR=${XDG_CACHE_HOME:-$HOME/.cache}/kreuzer-bench
OUTF=${OUTF:-}

cmd=${1:-run}; shift
if [[ $cmd == compare ]]; then
    A=$1
    B=$2
fi
while (($#)); do
    case $1 in
        --encrypted) ENC=1 ;;
        --label)
            LABEL=$2; shift
            ;;
        --runs)
            RUNS=$2; shift
            ;;
        --years)
            YEARS=$2; shift
            ;;
        --rows)
            ROWS=$2; shift
            ;;
        --dir)
            DIR=$2; shift
            ;;
        --no-gen) NOGEN=1 ;;
    esac
    shift
done
DATA=$DIR/data

die() {
    echo "bench: $*" >&2; exit 1
}

record() {
    printf '%s\t%s\n' "$1" "$2" >>"$OUTF"
    printf '%-46s %8s ms\n' "$1" "$2"
}
median() { printf '%s\n' "$@" | sort -n | awk '{ a[NR] = $1 } END { print a[int((NR + 1) / 2)] }'; }

# tcmd NAME COMMAND... : median wall time in ms. Works for programs and for
# shell functions (which then run in this shell, like in the interface).
tcmd() {
    local name=$1 s e i
    local -a t=()
    shift
    for ((i = 0; i < RUNS; i++)); do
        s=${EPOCHREALTIME/./}
        "$@" >/dev/null 2>&1 </dev/null
        e=${EPOCHREALTIME/./}
        t+=($(((e - s) / 1000)))
    done
    record "$name" "$(median "${t[@]}")"
}

# ------------------------------------------------------------------ data
gen() {
    local y1 y0 s1 s2
    [[ $DIR == *bench* ]] || die "refusing to use $DIR (the directory name must contain 'bench')"
    y1=$(date +%Y)
    y0=$((y1 - YEARS + 1))
    rm -rf "$DIR/data" "$DIR/data.enc" "$DIR/conf"
    mkdir -p "$DIR/conf/kreuzer" "$DATA/meta"
    printf '[general]\ndata_dir=%s\ncurrency=$\nmouse=off\n' "$DATA" >"$DIR/conf/kreuzer/kreuzer.conf"
    printf '1\tCash\t1000000\t%s-01-01\t-\t-\t1\n2\tBank\t1000000\t%s-01-01\t-\t-\t2\n' "$y0" "$y0" >"$DATA/meta/wallets.tsv"
    {
        printf '3\tE\tFood\t1\n4\tE\tRent\t2\n5\tE\tTransport\t3\n6\tE\tBills\t4\n7\tE\tLeisure\t5\n'
        printf '8\tE\tHealth\t6\n9\tE\tGifts\t7\n10\tE\tMisc\t8\n11\tI\tSalary\t9\n12\tI\tOther\t10\n'
    } >"$DATA/meta/categories.tsv"
    printf '%s-01\t3\t50000\n%s-01\t4\t300000\n' "$y0" "$y0" >"$DATA/meta/quotas.tsv"
    printf '%s-01\t5000000\n' "$y0" >"$DATA/meta/budget.tsv"
    printf '%s-01\tT\t3\n' "$y1" >"$DATA/meta/rollover.tsv"
    s1=$(date -d '-30 days' +%F)
    s2=$(date -d "$(date +%Y-%m-01) -2 months" +%F)
    printf '20\tE\t4000\t3\t1\tgym\tweek\t1\t%s\t-\t1\t0\t-\n21\tE\t80000\t4\t2\trent\tmonth\t1\t%s\t-\t3\t0\t-\n' "$s1" "$s2" >"$DATA/meta/schedule.tsv"
    : >"$DATA/meta/trash.tsv"
    echo 2 >"$DATA/meta/version"
    awk -v y0="$y0" -v y1="$y1" -v rows="$ROWS" -v dir="$DATA" '
    BEGIN {
        srand(42); id = 100
        for (y = y0; y <= y1; y++) for (m = 1; m <= 12; m++) {
            ym = sprintf("%04d-%02d", y, m); f = dir "/" ym ".tsv"
            for (i = 1; i <= rows; i++) {
                d = sprintf("%s-%02d", ym, 1 + int(rand() * 28))
                if (i % 50 == 3) {
                    id++; tid = id
                    printf "%d\t%s\t-\tTO\t5000\t-\t1\t%d\t-\t-\n", id, d, tid > f
                    id++
                    printf "%d\t%s\t-\tTI\t5000\t-\t2\t%d\t-\t-\n", id, d, tid > f
                    continue
                }
                id++; par = "-"; note = "n" id
                if (i % 20 == 1) { pid = id; pd = d; k = "E"; a = 10000; c = 3 + int(rand() * 8); w = 1 + int(rand() * 2); pc = c; pw = w; note = "parent" }
                else if (i % 20 == 2) { k = "E"; a = 3000; c = pc; w = pw; d = pd; par = pid }
                else {
                    k = (rand() < 0.15) ? "I" : "E"; a = 100 + int(rand() * 20000); w = 1 + int(rand() * 2)
                    c = (k == "I") ? 11 + int(rand() * 2) : 3 + int(rand() * 8)
                }
                printf "%d\t%s\t-\t%s\t%d\t%d\t%d\t-\t%s\t%s\n", id, d, k, a, c, w, note, par > f
            }
            close(f)
        }
        print id + 1000 > (dir "/meta/seq")
    }'
}

selfcheck() {
    local cur want got
    cur=$(date +%Y-%m)
    echo "rows: $(cat "$DATA"/20??-??.tsv | wc -l) in $(ls "$DATA"/20??-??.tsv | wc -l) files, $(du -sh "$DATA" | cut -f1)"
    echo "verify: $("$KZ" verify 2>&1 | tail -1)"
    want=$(awk -F'\t' '$4 == "E" && $10 !~ /^[0-9]+$/ { s += $5 } END { printf "%.2f", s / 100 }' "$DATA/$cur.tsv")
    got=$("$KZ" budget show --month "$cur" --format tsv | awk -F'\t' '$1 == "spent" { print $2 }')
    echo "spent $cur: awk $want, kreuzer $got $([[ $want == "$got" ]] && echo OK || echo MISMATCH)"
}

# ------------------------------------------------------------------ CLI timings
cli_bench() {
    local cur
    cur=$(date +%Y-%m)
    tcmd "process: bash -c : (floor)" bash -c :
    tcmd "process: source all modules" env KREUZER_LIBDIR="$ROOT/lib/kreuzer" bash -c 'source "$KREUZER_LIBDIR/main.sh"'
    tcmd "cli: --version" "$KZ" --version
    tcmd "cli: __complete (completion)" "$KZ" __complete tx add -c ""
    tcmd "cli: tx list (month)" "$KZ" tx list --month "$cur" --format tsv
    tcmd "cli: wallet list" "$KZ" wallet list --format tsv
    tcmd "cli: category list" "$KZ" category list --format tsv
    tcmd "cli: budget show" "$KZ" budget show --format tsv
    tcmd "cli: due" "$KZ" due --format tsv
    tcmd "cli: export (month)" "$KZ" export "$cur"
    tcmd "cli: verify (all months)" "$KZ" verify
    tcmd "cli: tx add (write + undo snapshot)" "$KZ" tx add -e -a 1 -c Food -w Cash
}

# ------------------------------------------------------------------ in-process timings
# Sources the library and measures functions in one shell, which is what the
# interface does between key presses.
lib_mode() {
    local s TODAY
    stty() { return 1; } # no terminal in a benchmark: keep the fixed size below
    KREUZER_LIBDIR=$ROOT/lib/kreuzer
    # shellcheck source=/dev/null
    source "$KREUZER_LIBDIR/main.sh"
    config_load
    config_apply
    theme_apply
    keys_build
    ((ENC)) && trap crypt_close EXIT
    store_init
    migrate_run
    printf -v MONTH '%(%Y-%m)T' -1
    printf -v DAY '%(%F)T' -1
    TODAY=$DAY
    ROWS=40
    COLS=140
    SHOWVIZ=0
    QUERY="n12"
    term_layout
    screen_cycle() {
        SCREEN=$1
        SEL=0
        TOPROW=0
        DVER=$((DVER + 1))
        balances_load
        "screen_${1}_load"
        draw_clamp_selection
        draw
    }
    jb() { journal_begin bench; }
    save_cycle() {
        journal_begin bench
        tx_save "" "" "$TODAY" - E 100 3 1 bench
        journal_commit
    }

    tcmd "lib: store_months (find + sort)" store_months
    tcmd "lib: balances_load (all months)" balances_load
    balances_load
    tcmd "lib: tx_load_month" tx_load_month
    tcmd "lib: totals_load_categories" totals_load_categories "$MONTH"
    tcmd "lib: totals_month" totals_month "$MONTH"
    tcmd "lib: budget_for_month (with rollover)" budget_for_month "$MONTH"
    tcmd "lib: rollover_calc (all months)" rollover_calc "$MONTH" T 1
    tcmd "lib: sched_scan due" sched_scan due "$TODAY"
    tcmd "lib: sched_scan next" sched_scan next "$TODAY"
    HZ=m3
    tcmd "lib: wallets_project (3 months)" wallets_project
    HZ=now
    tcmd "lib: calc_eval (one keystroke)" calc_eval "(12.5+7.5)*3-ans/4"
    for s in dashboard transactions daily categories wallets budget search trash scheduled; do
        tcmd "reload+draw: $s" screen_cycle "$s"
    done
    echo
    echo "empty-search phases:"
    QUERY=""
    SCREEN=search
    mapfile -t BENCH_MF < <(store_months)

    tcmd "empty: balances_load" balances_load
    tcmd "empty: screen_search_load" screen_search_load
    screen_search_load
    tcmd "empty: draw only" draw
    QUERY="n12"
    RUNS_SAVE=$RUNS
    RUNS=1
    QUERY=""
    tcmd "reload+draw: search (empty query, all rows)" screen_cycle search
    QUERY="n12"
    RUNS=$RUNS_SAVE
    screen_cycle dashboard >/dev/null
    tcmd "draw only (cursor move): dashboard" draw
    screen_cycle transactions >/dev/null
    tcmd "draw only (cursor move): transactions" draw
    tcmd "journal_begin (snapshot)" jb
    journal_discard
    tcmd "save: snapshot + write + diff" save_cycle
}

# ------------------------------------------------------------------ main
header() {
    echo "kreuzer $("$KZ" --version | cut -d' ' -f2), bash $BASH_VERSION, $(awk --version | head -1 | cut -d, -f1)"
    echo "cpus: $(nproc), data filesystem: $(stat -f -c %T "$DIR"), runs per figure: $RUNS (median)"
    [[ $(stat -f -c %T "$DIR") == tmpfs ]] && echo "WARNING: $DIR is on tmpfs, numbers will look better than real use"
    return 0
}

case $cmd in
    __lib) lib_mode ;;
    run)
        [[ -n $LABEL ]] || { ((ENC)) && LABEL=enc || LABEL=plain; }
        export XDG_CONFIG_HOME=$DIR/conf ROOT DIR RUNS ENC
        OUTF=$DIR/results-$LABEL.tsv
        export OUTF
        mkdir -p "$DIR"
        ((NOGEN)) || gen
        header
        selfcheck
        if ((ENC)); then
            command -v gocryptfs >/dev/null || die "gocryptfs is not installed"
            printf 'bench passphrase\n' >"$DIR/pw"
            chmod 600 "$DIR/pw"
            export KREUZER_PASSFILE=$DIR/pw
            "$KZ" encrypt --yes --delete-plain >/dev/null || die "encrypt failed"
            echo "data is now encrypted (CLI calls pay a mount each time)"
        fi
        : >"$OUTF"
        echo
        cli_bench
        echo
        bash "${BASH_SOURCE[0]}" __lib
        echo
        echo "results: $OUTF"
        ;;
    compare)
        [[ -r $DIR/results-$A.tsv && -r $DIR/results-$B.tsv ]] || die "need $DIR/results-$A.tsv and results-$B.tsv"
        awk -F'\t' -v a="$A" -v b="$B" '
      NR == FNR { v[$1] = $2; ord[++n] = $1; next }
      { w[$1] = $2 }
      END { printf "%-46s %8s %8s %7s\n", "", a, b, "ratio"
                  for (i = 1; i <= n; i++) { k = ord[i]; printf "%-46s %8s %8s %6.1fx\n", k, v[k], w[k], (v[k] > 0) ? w[k] / v[k] : 0 } }' \
            "$DIR/results-$A.tsv" "$DIR/results-$B.tsv"
        ;;
    clean)
        grep -q "$DIR" /proc/self/mountinfo && die "something under $DIR is mounted"
        rm -rf "$DIR"
        echo "removed $DIR"
        ;;
    *) die "usage: bench.sh run|compare|clean (see the header)" ;;
esac
