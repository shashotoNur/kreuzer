# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# data/trash.sh - move records to trash, restore, purge
#
# Depends on : data/store.sh, data/transactions.sh (tx_subtree_ids)
# Provides   : trash_meta trash_rows_by_ids trash_tx trash_tx_closure
#              trash_restore trash_purge
# Globals    : NOW TRASH_N
#
# meta/trash.tsv columns: trash_id, deleted_at (epoch), kind (T C W S),
# source_file, then the original record verbatim, so restoring keeps its id.
# Rows of one transfer travel together. Deleting a sub-entry node trashes its
# subtree; restore brings back ancestors and subtree, not siblings; purge also
# purges trashed descendants, which could never be restored.

trash_meta() { # file kind(C|W) id
    local line
    line=$(awk -F'\t' -v i="$3" '$1==i' "$1")
    [[ -n $line ]] || return 1
    printf -v NOW '%(%s)T' -1
    store_next_id
    printf '%s\t%s\t%s\t-\t%s\n' "$NID" "$NOW" "$2" "$line" >>"$TRASH"
    store_row_remove "$1" "$3"
}

# trash_rows_by_ids "ID ID ..." : the trash rows with those trash ids.
trash_rows_by_ids() {
    awk -F'\t' -v ids="$1" 'BEGIN { n = split(ids, a, " "); for (i = 1; i <= n; i++) s[a[i]] = 1 } $1 in s' "$TRASH"
}

# trash_tx ID ISO_DATE TRANSFER_ID -> TRASH_N (rows moved)
# Trash rows are written before the month file is rewritten, so a crash leaves
# a duplicate (reported by verify) and never a lost row.
trash_tx() {
    local f="$DATA/${2:0:7}.tsv" src="${2:0:7}.tsv" line ids
    TRASH_N=0
    printf -v NOW '%(%s)T' -1
    if [[ $3 != - ]]; then
        while IFS= read -r line; do
            store_next_id
            printf '%s\t%s\tT\t%s\t%s\n' "$NID" "$NOW" "$src" "$line" >>"$TRASH"
            TRASH_N=$((TRASH_N + 1))
        done < <(awk -F'\t' -v t="$3" '$8==t' "$f")
        awk -F'\t' -v t="$3" '$8!=t' "$f" | store_atomic "$f"
    else
        ids=$(tx_subtree_ids "$f" "$1")
        [[ -n $ids ]] || return 1
        while IFS= read -r line; do
            store_next_id
            printf '%s\t%s\tT\t%s\t%s\n' "$NID" "$NOW" "$src" "$line" >>"$TRASH"
            TRASH_N=$((TRASH_N + 1))
        done < <(awk -F'\t' -v ids="$ids" 'BEGIN { n = split(ids, a, " "); for (i = 1; i <= n; i++) s[a[i]] = 1 } $1 in s' "$f")
        awk -F'\t' -v ids="$ids" 'BEGIN { n = split(ids, a, " "); for (i = 1; i <= n; i++) s[a[i]] = 1 } !($1 in s)' "$f" | store_atomic "$f"
    fi
}

# trash_tx_closure restore|purge TRASH_ID : trash ids to act on, space separated.
# Both modes include the item and its trashed descendants; restore adds its
# trashed ancestors up to the top. Siblings are never included.
trash_tx_closure() {
    awk -F'\t' -v mode="$1" -v root="$2" '
    $3 == "T" { tid[$5] = $1; par[$5] = $14; if ($1 == root) r = $5 }
    END {
        if (r == "") exit
        d[r] = 1
        do { ch = 0; for (i in par) if (!(i in d) && (par[i] in d)) { d[i] = 1; ch = 1 } } while (ch)
        if (mode == "restore") { x = r; while ((par[x] in tid) && !(par[x] in d) && !(par[x] in a)) { x = par[x]; a[x] = 1 } }
        for (i in d) printf "%s ", tid[i]
        for (i in a) printf "%s ", tid[i]
        print ""
    }' "$TRASH"
}

# A restored category or wallet goes to the end of its list: reusing the old sort
# position could collide with a sort_order that was handed out since.
trash_restore() { # one trash row
    local tid ts kind src r1 r2 r3 r4 r5 r6 r7 r8 r9 r10 l so ids
    local -a sib
    IFS=$'\t' read -r tid ts kind src r1 r2 r3 r4 r5 r6 r7 r8 r9 r10 <<<"$1"
    case $kind in
        T)
            if [[ $r8 != - ]]; then
                mapfile -t sib < <(awk -F'\t' -v t="$r8" '$3=="T" && $12==t' "$TRASH")
            else
                ids=$(trash_tx_closure restore "$tid")
                mapfile -t sib < <(trash_rows_by_ids "$ids")
            fi
            for l in "${sib[@]}"; do
                printf '%s\n' "$(cut -f5- <<<"$l")" >>"$DATA/$(cut -f4 <<<"$l")"
                store_row_remove "$TRASH" "$(cut -f1 <<<"$l")"
            done
            ;;
        C)
            store_max_sort "$CATS" 4
            so=$((MS + 1))
            printf '%s\t%s\t%s\t%s\n' "$r1" "$r2" "$r3" "$so" >>"$CATS"
            store_row_remove "$TRASH" "$tid"
            ;;
        W)
            store_max_sort "$WALS" 7
            so=$((MS + 1))
            printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$r1" "$r2" "$r3" "$r4" "$r5" "$r6" "$so" >>"$WALS"
            store_row_remove "$TRASH" "$tid"
            ;;
        S)
            printf '%s\n' "$(cut -f5- <<<"$1")" >>"$SCHED"
            store_row_remove "$TRASH" "$tid"
            ;;
    esac
}

trash_purge() { # one trash row
    local tid ts kind src r1 r2 r3 r4 r5 r6 r7 r8 r9 r10 ids
    IFS=$'\t' read -r tid ts kind src r1 r2 r3 r4 r5 r6 r7 r8 r9 r10 <<<"$1"
    case $kind in
        T)
            if [[ $r8 != - ]]; then
                awk -F'\t' -v t="$r8" '!($3=="T" && $12==t)' "$TRASH" | store_atomic "$TRASH"
            else
                ids=$(trash_tx_closure purge "$tid")
                awk -F'\t' -v ids="$ids" 'BEGIN { n = split(ids, a, " "); for (i = 1; i <= n; i++) s[a[i]] = 1 } !($1 in s)' "$TRASH" | store_atomic "$TRASH"
            fi
            ;;
        C)
            store_row_remove "$TRASH" "$tid"
            awk -F'\t' -v c="$r1" '$2!=c' "$QUOTAS" | store_atomic "$QUOTAS"
            ;;
        *) store_row_remove "$TRASH" "$tid" ;;
    esac
}
