# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# screens/common.sh - screen contract and code shared by the transaction screens
#
# Depends on : ui/state.sh, core/money, core/text, theme colours
# Provides   : screen_title screen_title_tx screen_row_tx
# Out-vars   : TL CH RR RR2
#
# A screen NAME provides screen_NAME_load, _row, _title and _viz:
#   _load   fills ROWS_DATA (raw rows), TX (rows behind the charts), SELECTABLE
#   _row    formats one raw row into RR (and RR2 when RH is 2, the card layout)
#   _title  sets TL (heading) and CH (column header, may be empty)
#   _viz    draws the chart pane
# Screens are looked up by name at call time, so a new screen is one new file
# plus an entry in SCREENS (ui/state.sh).

screen_title() {
    CH=""
    "screen_${SCREEN}_title"
    ((RH == 2)) && CH=""
    return 0
}

# Heading and column header of every list that shows transactions. Columns that
# do not fit are dropped, so the header must follow the same flags as the rows.
screen_title_tx() { # heading
    local n=${#ROWS_DATA[@]} dir="↓" x
    ((TXREV)) || dir="↑"
    TL="$1 - $n items - sort: $TXSORT $dir"
    CH=""
    ((RH == 2)) && return 0
    printf -v CH '  %-10s ' Date
    if ((TXTIME)); then
        printf -v x '%-5s ' Time
        CH+=$x
    fi
    printf -v x '%12s %-12s ' Amount Category
    CH+=$x
    if ((TXWAL)); then
        printf -v x '%-10s ' Wallet
        CH+=$x
    fi
    CH+=Note
}

# ------------------------------------------------------------------ tree
# Expansion state. A node is expanded when it is in TX_EXP, flipped by EXP_ALL,
# so "expand all" is one flag and individual toggles still work on top of it.
declare -gA TX_EXP=()
EXP_ALL=0
# Parallel to ROWS_DATA, which keeps the plain 10-field rows so every reader of
# a row (edit, delete, charts) is untouched: depth, visible children, dimmed
# (a search ancestor that does not match itself), and the parent id.
ROWS_DEPTH=()
ROWS_NCH=()
ROWS_DIM=()
ROWS_PAR=()

# screen_tx_tree MODE FILE... : MODE is "all" (every row of the filter) or
# "search" (matches shown under their ancestors). Fills ROWS_DATA in tree order
# and TX with the matching top-level rows only, because children are already
# part of their parent's amount and must not reach the charts a second time.
# In search mode only the ancestors of matches are loaded in addition to the
# matches, not the whole history.
screen_tx_tree() {
    local mode=$1 n nt hf="" af="" of tf
    shift
    ROWS_DATA=()
    ROWS_DEPTH=()
    ROWS_NCH=()
    ROWS_DIM=()
    ROWS_PAR=()
    TX=()
    (($#)) || return 0
    tf=$(mktemp -p "${XDG_RUNTIME_DIR:-/dev/shm}") || return 1
    F_CHILDREN=1
    F_IDS=""
    tx_stream "$@" >"$tf"
    [[ -s $tf ]] || {
        rm -f "$tf"
        return 0
    }
    if [[ $mode == search ]]; then
        hf=$(mktemp) || {
            rm -f "$tf"
            return 1
        }
        af=$(mktemp) || {
            rm -f "$tf" "$hf"
            return 1
        }
        cut -f1 "$tf" >"$hf"
        # Ancestors only matter when a match is itself a sub-entry.
        if awk -F'\t' '$11 ~ /^[0-9]+$/ { f = 1; exit } END { exit !f }' "$tf"; then
            tx_ancestor_ids "$hf" "$@" >"$af"
            if (($(wc -l <"$af") > $(wc -l <"$hf"))); then
                tx_filter_clear
                F_CHILDREN=1
                F_IDS=$af
                tx_stream "$@" >"$tf"
                F_IDS=""
            fi
        fi
    fi
    of=$(mktemp -p "${XDG_RUNTIME_DIR:-/dev/shm}") || {
        rm -f "$tf"
        [[ -z $hf ]] || rm -f "$hf" "$af"
        return 1
    }
    awk -F'\t' -v mode="$mode" -v hf="$hf" -v exps="${!TX_EXP[*]}" -v all="$EXP_ALL" '
    function vis(i) { return mode != "search" || (i in show) }
    function walk(i, d,   k, n, shown) {
        n = nc[i] + 0; shown = 0
        for (k = 1; k <= n; k++) if (vis(kid[i, k])) shown++
        m++; OR[m] = base[i]; OP[m] = par[i]; OD[m] = d; OC[m] = shown; OM[m] = (mode == "search" && !(i in hit)) ? 1 : 0
        if (mode == "search" || mode == "search-all" || ((i in ex) != all))
            for (k = 1; k <= n; k++) if (vis(kid[i, k])) walk(kid[i, k], d + 1)
    }
    BEGIN {
        n = split(exps, e, " "); for (i = 1; i <= n; i++) ex[e[i]] = 1
        if (hf != "") while ((getline l < hf) > 0) hit[l] = 1
    }
    $1 == "" { next }
    { id = $1; par[id] = $11; line = $0; sub(/\t[^\t]*$/, "", line); base[id] = line; row[id] = 1; ord[++cnt] = id }
    END {
        for (i = 1; i <= cnt; i++) {
            id = ord[i]; p = par[id]
            if (p ~ /^[0-9]+$/ && (p in row)) { nc[p]++; kid[p, nc[p]] = id } else root[++nr] = id
        }
        if (mode == "search") for (id in hit) { x = id; while ((x in row) && !(x in show)) { show[x] = 1; x = par[x] } }
        for (i = 1; i <= nr; i++) if (vis(root[i])) walk(root[i], 1)
        # one block per array, so bash can load each with a single mapfile
        # last block: TX, the matching top-level rows in sort order
        for (i = 1; i <= cnt; i++) {
            id = ord[i]
            if (par[id] !~ /^[0-9]+$/ && (mode != "search" || (id in hit))) top[++nt] = base[id]
        }
        print m + 0
        print nt + 0
        for (i = 1; i <= m; i++) print OR[i]
        for (i = 1; i <= m; i++) print OP[i]
        for (i = 1; i <= m; i++) print OD[i]
        for (i = 1; i <= m; i++) print OC[i]
        for (i = 1; i <= m; i++) print OM[i]
        for (i = 1; i <= nt; i++) print top[i]
    }' "$tf" >"$of"
    {
        read -r n
        read -r nt
        TX=()
        if ((n)); then
            mapfile -t -n "$n" ROWS_DATA
            mapfile -t -n "$n" ROWS_PAR
            mapfile -t -n "$n" ROWS_DEPTH
            mapfile -t -n "$n" ROWS_NCH
            mapfile -t -n "$n" ROWS_DIM
        fi
        if ((nt)); then mapfile -t -n "$nt" TX; fi
    } <"$of"
    rm -f "$of" "$tf"
    [[ -z $hf ]] || rm -f "$hf" "$af"
}

# One transaction row. Input is a tx_load row (10 fields); depth, child count and
# dimming come from the parallel arrays through ROW_I (set by draw_list).
# Children replace the date with a tree branch, since they share the parent's.
# With RH=2 (narrow terminals) the row is a card: date and amount, then a second
# line with category, wallet and note.
screen_row_tx() {
    local id dt kind cents cat wal note tr cid wid d t sg col cc tc nw dtxt l2 c1 c2 c3 c4 mk ex ind np="" ri=${ROW_I:-0}
    local dep=${ROWS_DEPTH[ri]:-1} nch=${ROWS_NCH[ri]:-0} dim=${ROWS_DIM[ri]:-0}
    IFS=$'\t' read -r id dt kind cents cat wal note tr cid wid <<<"$1"
    d=${dt%% *}
    t=${dt#* }
    [[ $t == - ]] && t=""
    [[ $note == - ]] && note=""
    sg=$cents
    col=$C_INC
    case $kind in E)
        sg=$((-cents))
        col=$C_EXP
        ;;
    TO)
        sg=$((-cents))
        col=$C_XFR
        ;;
    TI) col=$C_XFR ;; esac
    money_format "$sg"
    ((sg >= 0)) && M="+$M"
    # Warning colour on DELETED makes orphaned rows easy to spot.
    cc=$C_TXT
    tc=$C_TXT
    [[ $cat == DELETED ]] && cc=$C_WARN
    [[ $cat == Transfer ]] && cc=$C_XFR
    if ((dim)); then
        col=$C_DIM
        cc=$C_DIM
        tc=$C_DIM
    fi
    mk="  "
    if ((nch > 0)); then
        ex=0
        [[ -n ${TX_EXP[$id]:-} ]] && ex=1
        ((EXP_ALL)) && ex=$((1 - ex))
        [[ $SCREEN == search ]] && ex=1
        if ((ex)); then mk="▾ "; else
            mk="▸ "
            np="[$nch] "
        fi
    fi
    note=$np$note
    if ((dep > 1)); then
        printf -v ind '%*s' $(((dep - 2) * 2)) ''
        dtxt="$ind└ "
    else
        dtxt="${d:8:2}/${d:5:2}/${d:0:4}"
    fi
    if ((RH == 2)); then
        if ((dep == 1)); then
            dtxt="${d:8:2}/${d:5:2}"
            ((LW >= 26)) && dtxt+="/${d:0:4}"
            if [[ -n $t ]] && ((LW >= 32)); then dtxt+=" $t"; fi
        fi
        text_pad "$dtxt" $((LW - 15))
        c1=$PAD
        text_rpad "$M" 12
        RR="${C_ACC}$mk${RST}${C_DIM}$c1${RST} ${col}$RP${RST}"
        l2="  $cat"
        [[ -n $wal ]] && l2+=" · $wal"
        [[ -n $note ]] && l2+=" · $note"
        text_pad "$l2" "$LW"
        RR2="${cc}$PAD${RST}"
        return 0
    fi
    text_pad "$dtxt" 10
    c1=$PAD
    text_pad "$t" 5
    c2=$PAD
    text_rpad "$M" 12
    c3=$RP
    text_pad "$cat" 12
    c4=$PAD
    RR="${C_ACC}$mk${RST}${C_DIM}$c1${RST}"
    ((TXTIME)) && RR+=" ${C_DIM}$c2${RST}"
    RR+=" ${col}$c3${RST} ${cc}$c4${RST}"
    # 39 columns are used before the note; the optional columns take their share.
    nw=$((LW - 39))
    ((TXTIME)) && nw=$((nw - 6))
    if ((TXWAL)); then
        text_pad "$wal" 10
        RR+=" ${C_DIM}$PAD${RST}"
        nw=$((nw - 11))
    fi
    text_pad "$note" "$nw"
    RR+=" ${tc}$PAD${RST}"
}
