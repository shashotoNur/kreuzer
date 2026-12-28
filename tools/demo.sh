#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# tools/demo.sh - fill a throwaway directory with made-up data for screenshots
#
# Usage: tools/demo.sh [DIR]     (default /tmp/kreuzer-demo)
# Then:  XDG_CONFIG_HOME=DIR/config bin/kreuzer
#
# Dates are relative to today, covering this month and the five before it.
# Your own config and data are never touched.

set -euo pipefail

dir=${1:-/tmp/kreuzer-demo}
root=$(cd -- "${BASH_SOURCE[0]%/*}/.." && pwd)
[[ ! -e $dir ]] || { echo "$dir already exists; remove it or pick another" >&2; exit 1; }

mkdir -p "$dir/config/kreuzer"
dir=$(cd -- "$dir" && pwd)
printf '[general]\ndata_dir=%s/data\ncurrency=$\n' "$dir" >"$dir/config/kreuzer/kreuzer.conf"
export XDG_CONFIG_HOME=$dir/config

# Output is shown only on failure, so balance warnings stay quiet.
k() {
    local out
    out=$(bash "$root/bin/kreuzer" "$@" 2>&1) || { echo "$out" >&2; exit 1; }
}

first=$(date +%Y-%m-01)
today=$(date +%d)
start=$(date -d "$first -5 months" +%F)

k wallet add Bank --open 2400 --open-date "$start" --lower 500
k wallet add Cash --open 150 --open-date "$start" --lower 50
k wallet add Savings --open 5000 --open-date "$start" --upper 12000
for c in Salary Freelance; do k category add "$c" --income; done
for c in Rent Groceries Dining Transport Utilities Health Fun; do k category add "$c" --expense; done

# tx KIND DAY AMOUNT CATEGORY WALLET NOTE
# Days after today are skipped in the current month.
tx() {
    ((month != 0 || $2 <= 10#$today)) || return 0
    k tx add "--$1" -a "$3" -c "$4" -w "$5" -d "${ym}-$(printf %02d "$2")" -n "$6"
}

for month in 5 4 3 2 1 0; do
    ym=$(date -d "$first -$month months" +%Y-%m)
    v=$((month * 7 % 11)) # deterministic month-to-month variation

    tx income 1 3200 Salary Bank "monthly pay"
    ((month % 2)) || tx income 17 $((380 + v * 20)) Freelance Bank "logo design"
    tx expense 2 1100 Rent Bank "flat"
    tx expense 3 $((82 + v)) Groceries Bank "weekly shop"
    tx expense 10 $((74 + v * 2)) Groceries Bank "weekly shop"
    tx expense 18 $((91 - v)) Groceries Cash "market"
    tx expense 24 $((68 + v * 3)) Groceries Bank "weekly shop"
    tx expense 6 $((24 + v * 2)) Dining Cash "lunch"
    tx expense 14 $((41 + v)) Dining Bank "dinner out"
    tx expense 21 $((12 + v)) Dining Cash "coffee"
    tx expense 4 45 Transport Bank "transit pass"
    tx expense 19 $((16 + v)) Transport Cash "taxi"
    tx expense 7 $((96 + v * 4)) Utilities Bank "power and water"
    tx expense 8 39.99 Utilities Bank "internet"
    tx expense 12 $((22 + v * 5)) Health Bank "pharmacy"
    tx expense 15 $((35 + v * 6)) Fun Bank "cinema and games"
    if ((month != 0 || 10#$today >= 5)); then
        k tx transfer --amount 190 --from-wallet Bank --to-wallet Cash -d "$ym-05" -n "cash withdrawal"
        k tx transfer --amount 400 --from-wallet Bank --to-wallet Savings -d "$ym-05" -n "savings"
    fi
done

k budget set 2100 --month "${start:0:7}"
for q in Rent:1100 Groceries:380 Dining:120 Transport:90 Utilities:180 Health:80 Fun:100; do
    k category set-quota "${q%:*}" "${q#*:}"
done

# schedule KIND AMOUNT CATEGORY WALLET UNIT OFFSET_DAYS NOTE
schedule() {
    k schedule add "--$1" -a "$2" -c "$3" -w "$4" --every 1 --unit "$5" \
        --start "$(date -d "+$6 days" +%F)" --lead 7 -n "$7"
}
schedule income 3200 Salary Bank month 4 "monthly pay"
schedule expense 1100 Rent Bank month 5 "flat"
schedule expense 39.99 Utilities Bank month 2 "internet"
schedule expense 15 Fun Bank month 1 "music streaming"
schedule expense 180 Health Bank month 20 "insurance"

echo "Demo data is ready. Run: XDG_CONFIG_HOME=$dir/config $root/bin/kreuzer"
