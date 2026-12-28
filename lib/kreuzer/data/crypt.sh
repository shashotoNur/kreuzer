# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# data/crypt.sh - encryption at rest through gocryptfs
#
# Depends on : CFG, log_die, APP
# Provides   : crypt_enabled crypt_paths crypt_require_tools crypt_ensure_run
#              crypt_is_mounted crypt_credentials crypt_auth crypt_mount
#              crypt_unmount crypt_close crypt_open crypt_read_new_passphrase
#              crypt_setup_new crypt_copy crypt_sums crypt_verify_copy
# Globals    : CIPHER CRYPT_RUN CRYPT_MOUNT CRYPT_OWNER CRYPT_TMPPW CRYPT_MASTERKEY
#              CRYPT_FM CRYPT_AUTH KREUZER_PASSFILE
#
# The ciphertext directory (CIPHER) is mounted at CRYPT_MOUNT only while kreuzer
# runs. Every gocryptfs call closes fd 9 (9>&-): gocryptfs daemonizes, and a
# child that inherited the lock would keep it after kreuzer exits.

CRYPT_OWNER=0
CRYPT_TMPPW=""
CRYPT_MASTERKEY=""
CRYPT_FM=""
CIPHER=""
CRYPT_RUN=""
CRYPT_MOUNT=""
CRYPT_AUTH=()

# ------------------------------------------------------------------ checks and paths

crypt_enabled() { [[ ${CFG[encrypted]:-off} == on ]]; }

crypt_paths() {
    local d=${CFG[data_dir]%/}
    CIPHER=${CFG[cipher_dir]:-$d.enc}
    CRYPT_RUN=${XDG_RUNTIME_DIR:+${XDG_RUNTIME_DIR%/}/kreuzer}
    CRYPT_RUN=${CRYPT_RUN:-/tmp/kreuzer-$UID}
    CRYPT_MOUNT=$CRYPT_RUN/data
}

crypt_require_tools() {
    local t
    for t in gocryptfs sha256sum xargs stat tar; do
        command -v "$t" >/dev/null 2>&1 || {
                echo "$APP: encryption needs '$t'. Arch/CachyOS: sudo pacman -S gocryptfs fuse3" >&2
                return 1
            }
    done
    CRYPT_FM=$(command -v fusermount3 || command -v fusermount) || {
            echo "$APP: encryption needs fusermount3 (package fuse3)" >&2
            return 1
        }
    [[ -e /dev/fuse ]] || {
        echo "$APP: /dev/fuse is missing (is the fuse module loaded?)" >&2
        return 1
    }
}

# The runtime directory holds the mount point, the lock and the temporary
# passphrase file, so it must be ours and private. The /tmp fallback is
# checked for ownership because /tmp is shared.
crypt_ensure_run() {
    mkdir -p "$CRYPT_RUN" || return 1
    [[ -O $CRYPT_RUN ]] || {
        echo "$APP: $CRYPT_RUN is not owned by you; refusing to use it" >&2
        return 1
    }
    chmod 700 "$CRYPT_RUN"
}

# A mount that lost its gocryptfs process still shows up here, which is how a
# stale mount from a crash is recognised.
crypt_is_mounted() {
    awk -v m="$CRYPT_MOUNT" '$5 == m && / - fuse\.gocryptfs / { f = 1 } END { exit !f }' /proc/self/mountinfo
}

# ------------------------------------------------------------------ mounting

crypt_credentials() {
    local perms
    if [[ -n ${KREUZER_PASSFILE:-} ]]; then
        [[ -f $KREUZER_PASSFILE && -r $KREUZER_PASSFILE ]] || {
            echo "$APP: cannot read passfile $KREUZER_PASSFILE" >&2
            return 1
        }
        perms=$(stat -c %a "$KREUZER_PASSFILE")
        [[ $perms == *00 ]] || echo "$APP: warning: $KREUZER_PASSFILE is readable by others (mode $perms)" >&2
    elif [[ -z $CRYPT_MASTERKEY && ! -t 0 ]]; then
        echo "$APP: the data is encrypted: run in a terminal, or pass --passfile FILE" >&2
        return 1
    fi
}

crypt_auth() {
    CRYPT_AUTH=()
    [[ -n ${KREUZER_PASSFILE:-} ]] && CRYPT_AUTH=(-passfile "$KREUZER_PASSFILE")
    return 0
}

# Without a passfile gocryptfs prompts on the terminal itself, three tries on a
# wrong passphrase (its exit status 12). With a passfile one failure is final.
crypt_mount() {
    local try rc=1
    crypt_credentials || return 1
    mkdir -p "$CRYPT_MOUNT" || return 1
    crypt_auth
    for try in 1 2 3; do
        if [[ -n $CRYPT_MASTERKEY ]]; then
            printf '%s\n' "$CRYPT_MASTERKEY" | gocryptfs -q -masterkey=stdin "$CIPHER" "$CRYPT_MOUNT" 9>&-
        else
            gocryptfs -q "${CRYPT_AUTH[@]}" "$CIPHER" "$CRYPT_MOUNT" 9>&-
        fi
        rc=$?
        ((rc == 0)) && return 0
        if [[ -n ${KREUZER_PASSFILE:-} || -n $CRYPT_MASTERKEY || $rc -ne 12 ]]; then break; fi
        echo "$APP: wrong passphrase, try again" >&2
    done
    echo "$APP: could not unlock $CIPHER (gocryptfs status $rc)" >&2
    return 1
}

# Plain unmount first (it fails while something still uses the mount), a short
# retry, then a lazy detach as the last resort so the data is never left exposed.
crypt_unmount() {
    local i
    crypt_is_mounted || return 0
    for ((i = 0; i < 5; i++)); do
        "$CRYPT_FM" -u "$CRYPT_MOUNT" 2>/dev/null && return 0
        crypt_is_mounted || return 0
        sleep 0.2
    done
    "$CRYPT_FM" -uz "$CRYPT_MOUNT" 2>/dev/null
    crypt_is_mounted && {
        echo "$APP: could not unmount $CRYPT_MOUNT; run: $CRYPT_FM -u $CRYPT_MOUNT" >&2
        return 1
    }
    return 0
}

# Runs from the EXIT trap. Only the process that mounted unmounts.
crypt_close() {
    [[ -n $CRYPT_TMPPW ]] && {
        rm -f "$CRYPT_TMPPW"
        CRYPT_TMPPW=""
    }
    ((CRYPT_OWNER)) || return 0
    CRYPT_OWNER=0
    crypt_unmount
    return 0
}

# crypt_open exclusive|read
# exclusive: take the lock or die, clear a stale mount, mount.
# read: the same when the lock is free; when it is held (a running interface or
# writer), use its mount instead of mounting a second time.
crypt_open() {
    crypt_require_tools || exit 1
    crypt_ensure_run || exit 1
    exec 9>"$LOCKF" || log_die "cannot open $LOCKF"
    if flock -n 9; then
        if crypt_is_mounted; then
            "$CRYPT_FM" -uz "$CRYPT_MOUNT" 2>/dev/null
            sleep 0.2
        fi
        crypt_mount || exit 1
        CRYPT_OWNER=1
    elif [[ $1 == read ]] && crypt_is_mounted; then
        CRYPT_OWNER=0
    else
        log_die "another $APP instance is using $CIPHER"
    fi
}

# ------------------------------------------------------------------ setting up
# Reads a new passphrase twice and keeps it in a private tmpfs file for the
# rest of this process, so init and the first mount do not ask again.
crypt_read_new_passphrase() {
    local a b
    [[ -n ${KREUZER_PASSFILE:-} ]] && return 0
    [[ -t 0 ]] || {
        echo "$APP: setting up encryption needs a terminal, or --passfile FILE" >&2
        return 1
    }
    while :; do
        IFS= read -rsp "New passphrase (at least 8 characters): " a
        echo
        ((${#a} >= 8)) || {
            echo "Too short."
            continue
        }
        IFS= read -rsp "Repeat passphrase: " b
        echo
        [[ $a == "$b" ]] && break
        echo "They differ."
    done
    crypt_ensure_run || return 1
    CRYPT_TMPPW=$CRYPT_RUN/pw.$$
    (
        umask 077
        printf '%s\n' "$a" >"$CRYPT_TMPPW"
    )
    KREUZER_PASSFILE=$CRYPT_TMPPW
}

# Creates an empty encrypted directory. On any failure the directory is removed,
# which is safe because it was verified empty or absent before.
crypt_setup_new() {
    local a
    crypt_require_tools || return 1
    crypt_paths
    if [[ -n $(ls -A "$CIPHER" 2>/dev/null) ]]; then
        echo "$APP: $CIPHER already exists and is not empty. Move it away or set cipher_dir." >&2
        return 1
    fi
    crypt_read_new_passphrase || return 1
    crypt_credentials || return 1
    mkdir -p "$CIPHER" || return 1
    crypt_auth
    echo
    if ! gocryptfs -init "${CRYPT_AUTH[@]}" "$CIPHER" 9>&-; then
        rm -rf "$CIPHER"
        return 1
    fi
    echo
    echo "Write the master key down and keep it somewhere safe, away from this disk."
    echo "With it, the data can be unlocked if the passphrase is lost. Without both,"
    echo "the data cannot be recovered."
    if [[ -z ${OPT[yes]:-} && -t 0 ]]; then
        while :; do
            read -r -p "Type 'saved' to continue, or 'cancel': " a
            case ${a,,} in
                saved) break ;;
                cancel)
                    rm -rf "$CIPHER"
                    return 1
                    ;;
            esac
        done
    fi
    return 0
}

# ------------------------------------------------------------------ copying
# tar keeps modes and times. The lock and the journal snapshot are runtime state.
crypt_copy() { # src dst
    (
        set -o pipefail
        tar -C "$1" --exclude=./.lock --exclude=./meta/.snap -cf - . | tar -C "$2" -xf -
    )
}

crypt_sums() { # dir -> "hash  path" lines, sorted
    (cd "$1" && find . -type f ! -path ./.lock ! -path './meta/.snap/*' -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum)
}

crypt_verify_copy() { [[ $(crypt_sums "$1") == "$(crypt_sums "$2")" ]]; }
