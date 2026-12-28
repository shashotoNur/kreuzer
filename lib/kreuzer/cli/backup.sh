# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/backup.sh - timestamped archive of the data directory
#
# Depends on : data/store.sh paths (store_set_paths), log_die
# Provides   : cli_backup

# The archive is written next to the source, not inside it. With encryption on
# the source is the ciphertext directory, so the backup holds no plaintext and
# needs no passphrase. It may catch a write in progress if the interface is open.
cli_backup() {
    local out stamp src
    printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
    store_backup_source
    src=$BK_SRC
    [[ -d $src ]] || log_die "no data directory at $src"
    out="$src.$stamp.tar.gz"
    tar -czf "$out" -C "${src%/*}" "${src##*/}" && echo "$out"
}
