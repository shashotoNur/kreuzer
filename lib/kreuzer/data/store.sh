# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# data/store.sh - data directory, locking, atomic file helpers, id counter
#
# Depends on : CFG, log_die, data/crypt.sh
# Provides   : store_set_paths store_init store_open_read store_backup_source
#              store_auto_purge store_atomic store_row_remove store_next_id
#              store_max_sort store_swap_sort store_months
# Globals    : DATA CATS WALS QUOTAS BUDG TRASH SEQ VERSIONF ROLL SCHED CALC
#              JLOG JTOP LOCKF BK_SRC NID MS
#
# Storage format: tab-separated files, one row per record. Empty fields are never
# written (a "-" is used instead) because `read` with a tab separator collapses
# empty fields and shifts every column after them.

# ------------------------------------------------------------------ setup

# With encryption on, the data directory is the gocryptfs mount point and the
# lock lives next to it, outside the mount: the lock must be held before the
# mount exists, and it must never be a file inside the encrypted view.
store_set_paths() {
    crypt_paths
    if crypt_enabled; then
        DATA=$CRYPT_MOUNT
        LOCKF=$CRYPT_RUN/lock
    else
        DATA=${CFG[data_dir]}
        LOCKF=$DATA/.lock
    fi
    CATS="$DATA/meta/categories.tsv"
    WALS="$DATA/meta/wallets.tsv"
    QUOTAS="$DATA/meta/quotas.tsv"
    BUDG="$DATA/meta/budget.tsv"
    TRASH="$DATA/meta/trash.tsv"
    SEQ="$DATA/meta/seq"
    VERSIONF="$DATA/meta/version"
    ROLL="$DATA/meta/rollover.tsv"
    SCHED="$DATA/meta/schedule.tsv"
    CALC="$DATA/meta/calc.tsv"
    JLOG="$DATA/meta/undo.log"
    JTOP="$DATA/meta/undo.top"
}

store_init() {
    store_set_paths
    if crypt_enabled; then
        crypt_open exclusive
    else
        mkdir -p "$DATA/meta" || log_die "cannot create $DATA"
        # fd 9 stays open for the life of the process, which holds the lock. The lock
        # is advisory and protects against two instances rewriting the same file.
        exec 9>"$LOCKF"
        flock -n 9 || log_die "another $APP instance is using $DATA"
    fi
    mkdir -p "$DATA/meta" || log_die "cannot create $DATA"
    touch "$CATS" "$WALS" "$QUOTAS" "$BUDG" "$TRASH" "$ROLL" "$SCHED"
}

# For commands that only read: no lock when the data is plain; when encrypted,
# reuse the mount of a running instance or mount for the duration of the command.
store_open_read() {
    store_set_paths
    crypt_enabled && crypt_open read
    return 0
}

# What a backup archives: the ciphertext when encrypted, so it never holds plaintext.
store_backup_source() { if crypt_enabled; then BK_SRC=$CIPHER; else BK_SRC=$DATA; fi; }

store_auto_purge() {
    local d=${CFG[auto_purge_days]}
    [[ $d =~ ^[0-9]+$ ]] && ((d > 0)) || return 0
    awk -F'\t' -v c=$(($(date +%s) - d * 86400)) '$2>=c' "$TRASH" | store_atomic "$TRASH"
}

# ------------------------------------------------------------------ file helpers

# Reads stdin into FILE via a temp file in the same directory, so the final mv is
# an atomic rename on one filesystem. A crash leaves either the old or the new
# file, never a half-written one.
store_atomic() {
    local f=$1 t
    t=$(mktemp "$f.XXXXXX") || return 1
    cat >"$t" && mv -f "$t" "$f"
}

store_row_remove() {
    [[ -f $1 ]] || return 0
    awk -F'\t' -v id="$2" '$1!=id' "$1" | store_atomic "$1"
}

# ------------------------------------------------------------------ ids, ordering, months

# Ids come from one counter shared by all record types, so an id is never reused
# and a restored item always finds its old references.
store_next_id() {
    local n=0
    [[ -s $SEQ ]] && n=$(<"$SEQ")
    n=$((n + 1))
    echo "$n" >"$SEQ"
    NID=$n
}

# store_max_sort FILE COLUMN -> MS (highest sort_order, 0 for an empty file)
store_max_sort() { MS=$(awk -F'\t' -v c="$2" '$c+0>m{m=$c+0} END{print m+0}' "$1"); }

# Exchanges the sort_order values of two records (manual reordering).
store_swap_sort() { # file sortcol idA idB
    awk -F'\t' -v OFS='\t' -v c="$2" -v a="$3" -v b="$4" '
    { l[NR]=$0; id[NR]=$1; if ($1==a) sa=$c; if ($1==b) sb=$c }
    END { for (i=1;i<=NR;i++) { $0=l[i]; if (id[i]==a) $c=sb; else if (id[i]==b) $c=sa; print } }' "$1" | store_atomic "$1"
}

store_months() { find "$DATA" -maxdepth 1 -name '[0-9][0-9][0-9][0-9]-[0-9][0-9].tsv' 2>/dev/null | sort; }
