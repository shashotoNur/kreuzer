# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/history.sh - kreuzer undo | redo
#
# Depends on : data/journal.sh, cli/args.sh
# Provides   : cli_history

# Takes the same lock as the interface, so it fails while the interface runs.
# A step that removes something asks first, or needs --yes without a terminal.
cli_history() { # undo|redo [--yes]
    local dir=$1 rc
    shift
    cli_parse "$@" || cli_usage_err "$CLI_ERR"
    store_init
    migrate_run
    journal_prepare "$dir"
    rc=$?
    ((rc == 0)) || cli_fail "$JMSG"
    ((JNEED)) && cli_confirm "$JPLAN"
    journal_apply "$dir"
    echo "$JMSG"
}
