# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# data/verify.sh - consistency check of the month files
#
# Depends on : data/store.sh (store_months, SEQ)
# Provides   : verify_run
#
# Read-only: it takes no lock, so it can run while the app is open (it may then
# report a half-finished write; run it again). Output is one "error:" line per
# problem, then a summary. Status 1 when anything is wrong.

verify_run() {
    local -a mf
    local seq=0
    mapfile -t mf < <(store_months)
    [[ -s $SEQ ]] && seq=$(<"$SEQ")
    ((${#mf[@]})) || {
        echo "ok: no transactions"
        return 0
    }
    # One awk pass over all files, because ids must be unique across files and a
    # transfer can span months.
    awk -F'\t' -v seq="$seq" '
    function err(m) { print "error: " m; bad++ }
    FNR == 1 { fname = FILENAME; sub(/.*\//, "", fname); nf++ }
    NF == 0 { next }
    {
        id = $1
        if (NF != 10) { err(fname ":" FNR ": expected 10 columns, found " NF); next }
        if (id !~ /^[0-9]+$/) { err(fname ":" FNR ": bad id \"" id "\""); next }
        if (id in file) { err("duplicate id " id " (" file[id] " and " fname ")"); next }
        n++
        file[id] = fname
        date[id] = $2; kind[id] = $4; amt[id] = $5; wal[id] = $7; tr[id] = $8; par[id] = $10
        if (id + 0 > seq + 0) err("id " id " (" fname ") is above the id counter " seq)
        if ($4 !~ /^(I|E|TO|TI)$/) err("id " id " (" fname "): unknown kind \"" $4 "\"")
        if ($5 !~ /^[0-9]+$/ || $5 + 0 <= 0) err("id " id " (" fname "): amount must be a positive integer")
        if (substr($2, 1, 7) != substr(fname, 1, 7)) err("id " id ": date " $2 " is not in " fname)
        if (($4 == "TO" || $4 == "TI")) { tset[$8] = 1; cnt[$8 SUBSEP $4]++ }
        if (($4 == "TO" || $4 == "TI") && $8 == "-") err("id " id ": transfer row without a transfer id")
    }
    END {
        for (id in par) {
            p = par[id]; if (p == "-") continue
            lab = "id " id " (" file[id] ")"
            if (!(p in kind)) { err(lab ": parent " p " does not exist"); continue }
            if (file[p] != file[id]) err(lab ": parent " p " is in another month file")
            if (kind[id] !~ /^(I|E)$/ || kind[p] !~ /^(I|E)$/) err(lab ": transfer rows cannot have sub-entries")
            else if (kind[id] != kind[p]) err(lab ": kind differs from its parent " p)
            if (tr[id] != "-" || tr[p] != "-") err(lab ": transfer-set rows cannot have sub-entries")
            if (date[id] != date[p]) err(lab ": date differs from its parent " p)
            if (wal[id] != wal[p]) err(lab ": wallet differs from its parent " p)
            sum[p] += amt[id]
            x = id; steps = 0
            while (x != "-" && (x in par) && steps < 10000) { x = par[x]; steps++ }
            if (steps >= 10000) err(lab ": parent chain loops")
        }
        for (p in sum) if (sum[p] > amt[p]) err("id " p ": sub-entries total " sum[p] ", above its amount " amt[p])
        for (t in tset)
            if (cnt[t SUBSEP "TO"] != 1 || cnt[t SUBSEP "TI"] != 1) err("transfer " t ": expected exactly one TO and one TI row")
        if (bad) { print bad " problem(s) found"; exit 1 }
        print "ok: " n " transactions in " nf " files"
    }' "${mf[@]}"
}
