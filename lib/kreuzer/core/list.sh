# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# core/list.sh - list helpers
#
# Provides : list_cycle

# list_cycle VARNAME item...
# Advances VARNAME to the next item, wrapping around. A value not in the list
# becomes the first item. Underscored names avoid clashing with the nameref.
list_cycle() {
    local -n _v=$1
    shift
    local -a _a=("$@")
    local _i
    for _i in "${!_a[@]}"; do
        [[ ${_a[_i]} == "$_v" ]] && break
    done
    _v=${_a[(_i + 1) % ${#_a[@]}]}
}
