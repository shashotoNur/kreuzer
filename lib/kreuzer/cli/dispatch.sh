# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/dispatch.sh - route `kreuzer NOUN VERB ...` to its handler
#
# Depends on : cli/*, data/store.sh, data/migrate.sh
# Provides   : cli_dispatch
#
# Reading verbs take no lock, so they work while the interface is open. Writing
# verbs take the same lock as the interface and fail if it is running.

cli_dispatch() { # noun verb args...
    local noun=$1 verb=${2:-} ro=0
    if [[ $verb == -h || $verb == --help ]]; then
        cli_usage
        return 0
    fi
    [[ -n $verb ]] || cli_usage_err "usage: $APP $noun VERB [options] (see $APP --help)"
    case $noun:$verb in
        tx:add | tx:transfer | tx:edit | tx:delete | \
            category:add | category:rename | category:set-quota | category:delete | \
            wallet:add | wallet:edit | wallet:delete | \
            budget:set | budget:rollover | \
            schedule:add | schedule:edit | schedule:delete | schedule:confirm | schedule:skip | schedule:postpone | \
            trash:restore | trash:purge | trash:empty) ;;
        tx:list | tx:show | category:list | wallet:list | budget:show | schedule:list | trash:list) ro=1 ;;
        *) cli_usage_err "unknown command '$noun $verb' (see $APP --help)" ;;
    esac
    shift 2
    cli_parse "$@" || cli_usage_err "$CLI_ERR"
    case ${OPT[format]:-table} in table | tsv | json) ;; *) cli_usage_err "unknown format '${OPT[format]}' (table, tsv or json)" ;; esac
    if ((ro)); then
        store_open_read
        cli_require_format
        # Reading verbs take no lock, but the readers expect every meta file to
        # exist. Creating an empty one is harmless and race-free (touch).
        touch "$CATS" "$WALS" "$QUOTAS" "$BUDG" "$TRASH" "$ROLL" "$SCHED" 2>/dev/null || true
    else
        store_init
        migrate_run
    fi
    case $noun:$verb in
        tx:add) cli_journaled cli_tx_add ;;
        tx:transfer) cli_journaled cli_tx_transfer ;;
        tx:list) cli_tx_list ;;
        tx:show) cli_tx_show ;;
        tx:edit) cli_journaled cli_tx_edit ;;
        tx:delete) cli_tx_delete ;;
        category:list) cli_category_list ;;
        category:add) cli_journaled cli_category_add ;;
        category:rename) cli_journaled cli_category_rename ;;
        category:set-quota) cli_journaled cli_category_set_quota ;;
        category:delete) cli_category_delete ;;
        wallet:list) cli_wallet_list ;;
        wallet:add) cli_journaled cli_wallet_add ;;
        wallet:edit) cli_journaled cli_wallet_edit ;;
        wallet:delete) cli_wallet_delete ;;
        budget:show) cli_budget_show ;;
        budget:set) cli_journaled cli_budget_set ;;
        budget:rollover) cli_journaled cli_budget_rollover ;;
        schedule:list) cli_schedule_list ;;
        schedule:add) cli_journaled cli_schedule_add ;;
        schedule:edit) cli_journaled cli_schedule_edit ;;
        schedule:confirm) cli_journaled cli_schedule_confirm ;;
        schedule:skip) cli_journaled cli_schedule_skip ;;
        schedule:postpone) cli_journaled cli_schedule_postpone ;;
        schedule:delete) cli_schedule_delete ;;
        trash:list) cli_trash_list ;;
        trash:restore) cli_trash_restore ;;
        trash:purge) cli_trash_purge ;;
        trash:empty) cli_trash_empty ;;
    esac
}
