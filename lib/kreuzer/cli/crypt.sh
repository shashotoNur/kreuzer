# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/crypt.sh - kreuzer encrypt | decrypt | passwd, and the first-run offer
#
# Depends on : data/crypt.sh, cli/args.sh, data/store.sh, config/config.sh
# Provides   : cli_crypt_cmd cli_encrypt cli_decrypt cli_passwd cli_offer_encryption
#
# Order of work, so that a failure at any point leaves usable data:
# copy, verify, switch the setting, and only then retire the old copy.

# Asked once, at the very first start, when nothing is stored yet. Existing data
# is converted with `kreuzer encrypt` instead of silently.
cli_offer_encryption() {
    local a
    [[ -t 0 && -t 1 ]] || return 0
    config_apply
    crypt_paths
    if compgen -G "${CFG[data_dir]}/*.tsv" >/dev/null || [[ -d ${CFG[data_dir]}/meta ]]; then return 0; fi
    if ! command -v gocryptfs >/dev/null; then
        echo "Encryption of your data is available once gocryptfs is installed (sudo pacman -S gocryptfs fuse3); then run: $APP encrypt"
        return 0
    fi
    echo
    echo "Your data can be encrypted at rest (gocryptfs). You will enter a passphrase"
    echo "each time you start $APP. Lose the passphrase and the master key, and the"
    echo "data is gone."
    read -r -p "Encrypt your data? [y/N]: " a
    if [[ $a == [yY]* ]]; then
        if crypt_setup_new; then CFG[encrypted]=on; else echo "Continuing without encryption. You can try again with: $APP encrypt"; fi
    else echo "You can turn it on later with: $APP encrypt"; fi
}

cli_crypt_cmd() { # encrypt|decrypt|passwd args...
    local c=$1
    shift
    cli_parse "$@" || cli_usage_err "$CLI_ERR"
    case $c in
        encrypt) cli_encrypt ;;
        decrypt) cli_decrypt ;;
        passwd) cli_passwd ;;
    esac
}

# stamp of now, for names
cli_crypt_stamp() { printf -v CRYPT_STAMP '%(%Y%m%d-%H%M%S)T' -1; }

cli_encrypt() {
    local bak plain a
    crypt_enabled && cli_fail "the data is already encrypted (turn it off with: $APP decrypt)"
    crypt_require_tools || exit 1
    store_init
    migrate_run
    crypt_paths
    cli_confirm "Encrypt the data in $DATA? A plain backup and the old directory are kept until you delete them."
    crypt_setup_new || cli_fail "encryption was not set up; nothing changed"
    cli_crypt_stamp
    bak="$DATA.pre-encrypt.$CRYPT_STAMP.tar.gz"
    tar -czf "$bak" -C "${DATA%/*}" "${DATA##*/}" || {
        rm -rf "$CIPHER"
        cli_fail "cannot write the backup $bak; nothing changed"
    }
    crypt_mount || {
        rm -rf "$CIPHER"
        cli_fail "cannot mount the new encrypted directory; nothing changed"
    }
    CRYPT_OWNER=1
    if ! { crypt_copy "$DATA" "$CRYPT_MOUNT" && crypt_verify_copy "$DATA" "$CRYPT_MOUNT"; }; then
        crypt_close
        rm -rf "$CIPHER"
        cli_fail "the encrypted copy did not verify; nothing changed"
    fi
    CFG[encrypted]=on
    if ! config_write; then
        CFG[encrypted]=off
        crypt_close
        rm -rf "$CIPHER"
        cli_fail "cannot write the configuration; nothing changed"
    fi
    crypt_close
    plain="$DATA.plain-$CRYPT_STAMP"
    mv "$DATA" "$plain" || cli_fail "encrypted, but could not move $DATA aside; move it away yourself"
    echo "Encrypted. Data now lives in $CIPHER."
    echo "Still on disk, unencrypted: $plain and $bak"
    if [[ -n ${OPT[delete-plain]:-} ]]; then
        a=y
    elif [[ -z ${OPT[yes]:-} && -t 0 ]]; then
        read -r -p "Delete those two now? (an ordinary delete, not a secure erase) [y/N] " a
    else a=n; fi
    if [[ $a == [yY]* ]]; then
        rm -rf "$plain" "$bak"
        echo "deleted"
    else echo "Delete them yourself once you have checked the data: rm -rf '$plain' '$bak'"; fi
}

cli_decrypt() {
    local target a
    crypt_enabled || cli_fail "the data is not encrypted"
    store_set_paths
    crypt_require_tools || exit 1
    target=${CFG[data_dir]}
    [[ -z $(ls -A "$target" 2>/dev/null) ]] || cli_fail "$target exists and is not empty; move it away first"
    cli_confirm "Turn encryption off? The data will be stored unencrypted in $target."
    if [[ -n ${OPT[master-key]:-} ]]; then
        [[ -t 0 ]] || cli_fail "--master-key needs a terminal"
        IFS= read -rsp "Master key: " CRYPT_MASTERKEY
        echo
    fi
    crypt_open exclusive
    mkdir -p "$target" || cli_fail "cannot create $target"
    if ! { crypt_copy "$CRYPT_MOUNT" "$target" && crypt_verify_copy "$CRYPT_MOUNT" "$target"; }; then
        rm -rf "$target"
        CRYPT_MASTERKEY=""
        cli_fail "the copy did not verify; the data is still encrypted"
    fi
    CFG[encrypted]=off
    if ! config_write; then
        CFG[encrypted]=on
        rm -rf "$target"
        CRYPT_MASTERKEY=""
        cli_fail "cannot write the configuration; the data is still encrypted"
    fi
    CRYPT_MASTERKEY=""
    crypt_close
    echo "Decrypted. The data is now stored unencrypted in $target, and $APP will not ask for a passphrase."
    if [[ -n ${OPT[remove-encrypted]:-} ]]; then
        a=y
    elif [[ -z ${OPT[yes]:-} && -t 0 ]]; then
        read -r -p "Delete the encrypted copy $CIPHER? [y/N] " a
    else a=n; fi
    if [[ $a == [yY]* ]]; then
        rm -rf "$CIPHER"
        echo "deleted $CIPHER"
    else echo "Kept $CIPHER (still protected by your passphrase). Delete it when you no longer need it."; fi
}

# gocryptfs asks for the old and the new passphrase itself.
cli_passwd() {
    crypt_enabled || cli_fail "the data is not encrypted"
    [[ -t 0 ]] || cli_fail "changing the passphrase needs a terminal"
    store_set_paths
    crypt_require_tools || exit 1
    crypt_ensure_run || exit 1
    exec 9>"$LOCKF"
    flock -n 9 || cli_fail "another $APP instance is using the data"
    gocryptfs -passwd "$CIPHER" 9>&-
}
