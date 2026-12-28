# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# data/journal.sh - undo journal: record changes, check them, apply them back
#
# Depends on : data/store.sh, store_months, store_atomic, store_next_id
# Provides   : journal_begin journal_commit journal_discard journal_prepare journal_apply
# Globals    : JSNAP JLABEL JIDS JTOPN JOPS JMSG JPLAN JNEED JLBL JLIMIT
#
# meta/undo.log, one line per record change:
#   step_id  time  label  file  key_columns  before  after
# file is relative to the data directory. before and after are whole rows with
# tabs as 0x1F, or "~" for no record. meta/undo.top holds the number of applied
# steps; steps above it can be redone.
#
# Changes are found by diffing snapshots, not by instrumenting writers. The trash
# is deliberately not tracked: restoring is a trash feature.

JLIMIT=50
JSNAP=""
JLABEL=""
JIDS=()
JTOPN=0
JOPS=()
JMSG=""
JPLAN=""
JNEED=0
JLBL=""
JK=""
JG=""
JC=""
JU=0
JF_LABEL=""
JF_FILE=""
JF_KC=""
JF_B=""
JF_A=""
JF_ABS=""

# Records are matched by key columns, not by line number, so a changed order
# in a file does not matter. awk gets the key columns as kc.
JKEYFN='function key_of(line,   n, p, f, i, k) {
  n = split(kc, p, ","); split(line, f, "\t"); k = ""
  for (i = 1; i <= n; i++) k = k (i > 1 ? "|" : "") f[p[i]]
  return k }'

# Reads before and after file; prints one log line per record that differs. Row
# text goes through ENVIRON, never -v, which would process backslash escapes.
# Exit 3 when a row contains the 0x1F separator: such a change cannot be stored.
JDIFF='function enc(s) { gsub(/\t/, "\037", s); return s }
  FILENAME == ARGV[1] { if ($0 == "") next; if (index($0, "\037")) bad = 1; k = key_of($0); if (!(k in b)) ord[++n] = k; b[k] = $0; next }
  { if ($0 == "") next; if (index($0, "\037")) bad = 1; k = key_of($0); if (!(k in b) && !(k in a)) ord[++n] = k; a[k] = $0 }
  END {
      if (bad) exit 3
      for (i = 1; i <= n; i++) {
          k = ord[i]; bv = (k in b) ? b[k] : "~"; av = (k in a) ? a[k] : "~"
          if (bv != av) print ENVIRON["J_SID"] "\t" ENVIRON["J_TS"] "\t" ENVIRON["J_LABEL"] "\t" ENVIRON["J_FILE"] "\t" kc "\t" (bv == "~" ? "~" : enc(bv)) "\t" (av == "~" ? "~" : enc(av))
      }
  }'

# ------------------------------------------------------------------ recording
journal_discard() {
    [[ -n $JSNAP ]] && rm -rf "$JSNAP"
    JSNAP=""
    return 0
}

# The snapshot lives inside the data directory, not in /tmp, so a crash leaves
# nothing outside it and the next journal_begin sweeps the leftover.
journal_begin() { # label
    JLABEL=${1//$'\t'/ }
    JLABEL=${JLABEL:0:60}
    [[ -n $JLABEL ]] || JLABEL=change
    JSNAP="$DATA/meta/.snap"
    rm -rf "$JSNAP"
    mkdir -p "$JSNAP/meta" || {
        JSNAP=""
        return 0
    }
    find "$DATA" -maxdepth 1 -name '*.tsv' -exec cp -p -t "$JSNAP" {} +
    cp -p -t "$JSNAP/meta" "$CATS" "$WALS" "$QUOTAS" "$BUDG" "$ROLL" "$SCHED"
}

journal_sums() { # ARRAY BASE : "crc size" per tsv file, keyed by path relative to BASE
    # shellcheck disable=SC2178  # _m is a nameref to the caller's associative array
    local -n _m=$1
    local base=$2 crc size path
    _m=()
    while read -r crc size path; do _m["${path#"$base"/}"]="$crc $size"; done \
        < <(find "$base" -type f -name '*.tsv' -exec cksum {} + 2>/dev/null)
}

journal_live_sums() { # ARRAY : the same for the live files that are tracked
    # shellcheck disable=SC2178  # _m is a nameref to the caller's associative array
    local -n _m=$1
    local crc size path
    _m=()
    while read -r crc size path; do _m["${path#"$DATA"/}"]="$crc $size"; done \
        < <(
            find "$DATA" -maxdepth 1 -name '*.tsv' -exec cksum {} + 2>/dev/null
            cksum "$CATS" "$WALS" "$QUOTAS" "$BUDG" "$ROLL" "$SCHED" 2>/dev/null
        )
}

journal_read() { # -> JIDS (step ids, oldest first) and JTOPN
    JIDS=()
    JTOPN=0
    if [[ -s $JLOG ]]; then mapfile -t JIDS < <(awk -F'\t' '!s[$1]++ { print $1 }' "$JLOG"); fi
    if [[ -s $JTOP ]]; then JTOPN=$(<"$JTOP"); fi
    [[ $JTOPN =~ ^[0-9]+$ ]] || JTOPN=0
    ((JTOPN > ${#JIDS[@]})) && JTOPN=${#JIDS[@]}
    return 0
}

# Appends the changes made since journal_begin as one step. Does nothing when
# nothing changed, so it is safe to call after every save. A step recorded
# after an undo replaces the steps that could have been redone.
journal_commit() {
    [[ -n $JSNAP && -d $JSNAP ]] || return 0
    local -A jb=() ja=() seen=()
    local -a chg=() keep
    local n kc sid ts ops="" out rc before after drop
    journal_sums jb "$JSNAP"
    journal_live_sums ja
    for n in "${!jb[@]}" "${!ja[@]}"; do
        [[ -n ${seen[$n]:-} ]] && continue
        seen[$n]=1
        [[ ${jb[$n]:-} == "${ja[$n]:-}" ]] || chg+=("$n")
    done
    ((${#chg[@]})) || {
        journal_discard
        return 0
    }
    # Step ids come from the log, not from the shared id counter, so recording a
    # step never uses up a transaction id.
    sid=1
    [[ -s $JLOG ]] && sid=$(awk -F'\t' '$1 + 0 > m { m = $1 + 0 } END { print m + 1 }' "$JLOG")
    printf -v ts '%(%s)T' -1
    for n in "${chg[@]}"; do
        kc=1
        [[ $n == meta/quotas.tsv || $n == meta/rollover.tsv ]] && kc=1,2
        before=/dev/null
        [[ -f $JSNAP/$n ]] && before=$JSNAP/$n
        after=/dev/null
        [[ -f $DATA/$n ]] && after=$DATA/$n
        out=$(J_SID=$sid J_TS=$ts J_LABEL=$JLABEL J_FILE=$n awk -F'\t' -v kc="$kc" "$JKEYFN $JDIFF" "$before" "$after")
        rc=$?
        if ((rc == 3)); then
            journal_discard
            return 0
        fi
        [[ -n $out ]] && ops+=$out$'\n'
    done
    [[ -n $ops ]] || {
        journal_discard
        return 0
    }
    journal_read
    keep=("${JIDS[@]:0:JTOPN}")
    drop=$((${#keep[@]} + 1 - JLIMIT))
    ((drop < 0)) && drop=0
    keep=("${keep[@]:drop}")
    {
        [[ -s $JLOG ]] && J_KEEP="${keep[*]}" awk -F'\t' 'BEGIN { n = split(ENVIRON["J_KEEP"], a, " "); for (i = 1; i <= n; i++) k[a[i]] = 1 } $1 in k' "$JLOG"
        printf '%s' "$ops"
    } | store_atomic "$JLOG"
    echo $((${#keep[@]} + 1)) >"$JTOP"
    journal_discard
}

# ------------------------------------------------------------------ reading a step
journal_cell() {
    local -a f
    IFS=$'\t' read -ra f <<<"$1"
    JC=${f[$2 - 1]:-}
}

journal_key() { # ROW KEYCOLS -> JK
    local -a f p
    local i
    IFS=$'\t' read -ra f <<<"$1"
    IFS=, read -ra p <<<"$2"
    JK=""
    for i in "${!p[@]}"; do JK+="${JK:+|}${f[p[i] - 1]}"; done
}

# journal_parse LINE -> JF_* (rows decoded, JK the record key)
journal_parse() {
    local sid ts eb ea
    IFS=$'\t' read -r sid ts JF_LABEL JF_FILE JF_KC eb ea <<<"$1"
    JF_B=${eb//$'\x1f'/$'\t'}
    JF_A=${ea//$'\x1f'/$'\t'}
    if [[ $JF_B != "~" ]]; then journal_key "$JF_B" "$JF_KC"; else journal_key "$JF_A" "$JF_KC"; fi
    JF_ABS="$DATA/$JF_FILE"
}

journal_get() { # file keycols key -> JG (the live row); status 1 when absent
    JG=""
    [[ -f $1 ]] || return 1
    JG=$(awk -F'\t' -v kc="$2" -v key="$3" "$JKEYFN"' key_of($0) == key { print; exit }' "$1")
    [[ -n $JG ]]
}

# Sets one record to ROW, or removes it when ROW is "~". Replaces in place, so a
# changed record keeps its position; a missing one is appended.
journal_set() { # file keycols key row
    local file=$1
    if [[ ! -f $file ]]; then
        [[ $4 == "~" ]] && return 0
        : >"$file"
    fi
    KZROW=$4 awk -F'\t' -v kc="$2" -v key="$3" "$JKEYFN"'
    { if (key_of($0) == key) { if (!seen && ENVIRON["KZROW"] != "~") print ENVIRON["KZROW"]; seen = 1; next } print }
    END { if (!seen && ENVIRON["KZROW"] != "~") print ENVIRON["KZROW"] }' "$file" | store_atomic "$file"
}

journal_usage() { # column id -> JU : transactions that use a category (6) or wallet (7)
    local -a mf
    JU=0
    mapfile -t mf < <(store_months)
    ((${#mf[@]})) || return 0
    JU=$(awk -F'\t' -v c="$1" -v id="$2" '$c == id { n++ } END { print n + 0 }' "${mf[@]}")
}

# ------------------------------------------------------------------ undo and redo
# A step is stale when any record differs from what the step expects to find.
journal_stale() { # undo|redo
    local line want cur
    for line in "${JOPS[@]}"; do
        journal_parse "$line"
        if [[ $1 == undo ]]; then want=$JF_A; else want=$JF_B; fi
        if journal_get "$JF_ABS" "$JF_KC" "$JK"; then cur=$JG; else cur="~"; fi
        [[ $cur == "$want" ]] || return 0
    done
    return 1
}

# Decides whether the step removes anything and writes the question into JPLAN.
# Transactions are counted as a net figure: a subtree moved between months, or a
# transfer rewritten under new ids, removes rows and adds the same number back.
journal_plan() { # undo|redo
    local line tgt cur rem=0 add=0 net verb=Undo p id txt="" part
    local -a parts=()
    [[ $1 == redo ]] && verb=Redo
    JNEED=0
    JPLAN=""
    for line in "${JOPS[@]}"; do
        journal_parse "$line"
        if [[ $1 == undo ]]; then
            tgt=$JF_B
            cur=$JF_A
        else
            tgt=$JF_A
            cur=$JF_B
        fi
        case $JF_FILE in
            meta/categories.tsv)
                if [[ $tgt == "~" ]]; then
                    journal_cell "$cur" 1
                    id=$JC
                    journal_cell "$cur" 3
                    p="category '$JC'"
                    journal_usage 6 "$id"
                    ((JU > 0)) && p+=" ($JU transactions will show DELETED)"
                    parts+=("$p")
                fi
                ;;
            meta/wallets.tsv)
                if [[ $tgt == "~" ]]; then
                    journal_cell "$cur" 1
                    id=$JC
                    journal_cell "$cur" 2
                    p="wallet '$JC'"
                    journal_usage 7 "$id"
                    ((JU > 0)) && p+=" ($JU transactions will show DELETED)"
                    parts+=("$p")
                fi
                ;;
            meta/quotas.tsv) [[ $tgt == "~" ]] && parts+=("a category quota") ;;
            meta/rollover.tsv) [[ $tgt == "~" ]] && parts+=("a rollover setting") ;;
            meta/schedule.tsv) [[ $tgt == "~" ]] && parts+=("a schedule") ;;
            meta/budget.tsv) [[ $tgt == "~" ]] && parts+=("a monthly budget") ;;
            *)
                [[ $tgt == "~" ]] && rem=$((rem + 1))
                [[ $cur == "~" ]] && add=$((add + 1))
                ;;
        esac
    done
    net=$((rem - add))
    if ((net > 0)); then
        part="$net transaction"
        ((net > 1)) && part+=s
        parts=("$part" "${parts[@]}")
    fi
    ((${#parts[@]})) || return 0
    for part in "${parts[@]}"; do txt+="${txt:+, }$part"; done
    JNEED=1
    JPLAN="$verb '$JLBL' removes $txt. Continue?"
}

# Status 0: ready (JNEED says whether to ask first). 1: nothing to do. 2: the step
# was stale and has been skipped, so the next older step is up next.
journal_prepare() { # undo|redo
    local sid
    journal_read
    JNEED=0
    if [[ $1 == undo ]]; then
        ((JTOPN > 0)) || {
            JMSG="Nothing to undo"
            return 1
        }
        sid=${JIDS[JTOPN - 1]}
    else
        ((JTOPN < ${#JIDS[@]})) || {
            JMSG="Nothing to redo"
            return 1
        }
        sid=${JIDS[JTOPN]}
    fi
    mapfile -t JOPS < <(awk -F'\t' -v s="$sid" '$1 == s' "$JLOG")
    journal_parse "${JOPS[0]}"
    JLBL=$JF_LABEL
    if journal_stale "$1"; then
        if [[ $1 == undo ]]; then JTOPN=$((JTOPN - 1)); else JTOPN=$((JTOPN + 1)); fi
        echo "$JTOPN" >"$JTOP"
        JMSG="Skipped '$JLBL': the data changed since. Restoring deleted items is done in the trash."
        return 2
    fi
    journal_plan "$1"
    return 0
}

journal_apply() { # undo|redo, after a successful journal_prepare
    local i n=${#JOPS[@]} tgt
    for ((i = 0; i < n; i++)); do
        journal_parse "${JOPS[i]}"
        if [[ $1 == undo ]]; then tgt=$JF_B; else tgt=$JF_A; fi
        journal_set "$JF_ABS" "$JF_KC" "$JK" "$tgt"
    done
    if [[ $1 == undo ]]; then
        JTOPN=$((JTOPN - 1))
        JMSG="Undone: $JLBL"
    else
        JTOPN=$((JTOPN + 1))
        JMSG="Redone: $JLBL"
    fi
    echo "$JTOPN" >"$JTOP"
}
