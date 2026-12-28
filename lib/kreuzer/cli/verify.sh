# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/verify.sh - kreuzer verify
#
# Depends on : data/verify.sh, data/migrate.sh (STORE_FORMAT), VERSIONF
# Provides   : cli_verify

# Refuses unmigrated data: format 1 rows have 9 columns, so every row would be
# reported as broken, which is noise and not information.
cli_verify() {
    local v=0
    [[ -s $VERSIONF ]] && v=$(<"$VERSIONF")
    ((v == STORE_FORMAT)) || log_die "the data is not in format $STORE_FORMAT yet (found ${v:-none}); start $APP once to convert it"
    verify_run
}
