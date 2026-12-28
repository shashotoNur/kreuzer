# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/help.sh - command-line help text
#
# Depends on : APP VERSION CONF_FILE
# Provides   : cli_usage

# Plain text on stdout so it works in pipes and before any config exists.
cli_usage() {
    cat <<EOF
$APP $VERSION - income, expense and budget tracker

Usage: $APP [command]
  (none)             start the interactive interface
  export [YYYY-MM]   print a month as CSV
  backup             create a .tar.gz of the data directory next to it
  verify             check the data files for consistency
  undo, redo         revert or repeat the last data change (docs/cli.md)
  due                list scheduled transactions that are due or coming up
  schedule <verb>    scheduled transactions: list add edit delete confirm skip postpone
  encrypt, decrypt   turn encryption of the data on or off; passwd changes the passphrase
  completion SHELL   print the completion script for bash, zsh or fish
    tx|category|wallet|budget|trash <verb> [options]
                     manage data without the interface:
                       tx        add transfer list show edit delete
                       category  list add rename set-quota delete
                       wallet    list add edit delete
                       budget    show set
                       trash     list restore purge empty
                     options: -a amount, -c category, -w wallet, -d date, -t time,
                     -n note, -p parent, -m month, -f format (table, tsv or json), -y yes
  --dump-keys        print the key bindings in effect
  --check            check dependencies and show paths
  -V, --version      print the version
  -h, --help         show this help

Data    ~/Documents/$APP (data_dir in the config)
Config  $CONF_FILE
Inside the app press ? for the key list. NO_COLOR disables UI colors.
EOF
}
