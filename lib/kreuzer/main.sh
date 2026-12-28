# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# main.sh - bootstrap: runtime environment, module loading, entry point
#
# Defines main() but does not call it. The launcher does, and tests can source
# this file without starting the UI.

# User text (search queries, notes) is expanded unquoted in a few places on
# purpose. With globbing off, a '*' typed by the user can never match files.
set -f
# Bracket ranges like [ -~] must mean ASCII, not locale collation order.
shopt -s globasciiranges
# Financial data: private to the owner unless the user changes that.
umask 077

APP="kreuzer"
VERSION="1.0.0"

if ((BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4))); then
    echo "$APP needs bash 4.4 or newer" >&2; exit 1
fi

# Lets tests source this file directly, without the launcher.
: "${KREUZER_LIBDIR:=${BASH_SOURCE[0]%/*}}"

# Load order. Function bodies are resolved at call time, so only top-level
# declarations (arrays, constants) depend on this order.
KREUZER_MODULES=(
    core/log core/text core/list core/money core/dates core/deps
    config/config config/keys
    ui/theme ui/state
    data/store data/crypt data/categories data/wallets data/transactions data/budget data/rollover data/schedule data/trash data/journal data/verify data/migrate
    domain/balances domain/totals domain/series domain/alerts domain/service domain/calc
    ui/term ui/input ui/canvas ui/widgets ui/datetime ui/form ui/draw ui/calc
    viz/bars viz/pie viz/blocks viz/entry
    screens/common screens/dashboard screens/transactions screens/daily screens/categories
    screens/wallets screens/budget screens/search screens/trash screens/scheduled
    forms/entry forms/transfer forms/category forms/wallet forms/budget forms/settings forms/schedule
    app/actions app/due
    cli/help cli/setup cli/export cli/backup cli/check cli/verify cli/args cli/tx cli/entities cli/dispatch cli/complete cli/completion cli/history cli/crypt cli/schedule
)

# Must stay at top level: inside a function, `declare` in the modules would
# create function-local variables. The bundled build (tools/dist.sh) has the
# modules inline already and sets KREUZER_BUNDLED to skip loading.
if [[ -z ${KREUZER_BUNDLED:-} ]]; then
    for _module in "${KREUZER_MODULES[@]}"; do
        if [[ ! -r $KREUZER_LIBDIR/$_module.sh ]]; then
            # printf, not log_die: core/log may be the missing module.
            printf '%s: missing module %s.sh in %s\n' "$APP" "$_module" "$KREUZER_LIBDIR" >&2
            exit 1
        fi
        # shellcheck source=/dev/null
        source "$KREUZER_LIBDIR/$_module.sh"
    done
    unset _module
fi

# Order is deliberate: informational flags work without a config file, config is
# loaded before anything that needs paths, and the first-run questions only run
# for commands that need data, so --help never creates files. --passfile is taken
# out first so every command accepts it anywhere on the line.
main() {
    local -a rest=()
    while (($#)); do
        case $1 in
            --passfile)
                KREUZER_PASSFILE=${2:-}
                shift
                (($#)) && shift
                ;;
            --passfile=*)
                KREUZER_PASSFILE=${1#*=}
                shift
                ;;
            *)
                rest+=("$1")
                shift
                ;;
        esac
    done
    set -- "${rest[@]}"
    local cmd=${1:-}
    case $cmd in
        -h | --help)
            cli_usage
            return 0
            ;;
        -V | --version)
            echo "$APP $VERSION"
            return 0
            ;;
        completion)
            cli_completion "${2:-}"
            return $?
            ;;
    esac
    config_load
    case $cmd in
        --dump-keys)
            keys_dump
            return 0
            ;;
        --check)
            cli_check
            return 0
            ;;
        __complete)
            shift
            config_apply
            store_set_paths
            cli_complete "$@" 2>/dev/null
            return 0
            ;;
    esac
    # Unmount and restore the terminal however we leave, including signals.
    trap 'exit 130' INT TERM HUP
    trap 'term_cleanup; crypt_close' EXIT
    deps_check
    [[ -f $CONF_FILE ]] || cli_first_run
    config_apply
    theme_apply
    keys_build
    case $cmd in
        export)
            store_open_read
            cli_export "${2:-$(date +%Y-%m)}"; return $?
            ;;
        backup)
            store_set_paths
            cli_backup; return $?
            ;;
        verify)
            store_open_read
            cli_verify; return $?
            ;;
        due)
            shift
            cli_due "$@"; return $?
            ;;
        tx | category | wallet | budget | trash | schedule)
            shift
            cli_dispatch "$cmd" "$@"; return $?
            ;;
        undo | redo)
            shift
            cli_history "$cmd" "$@"; return $?
            ;;
        encrypt | decrypt | passwd)
            shift
            cli_crypt_cmd "$cmd" "$@"; return $?
            ;;
        "") ;;
        *)
            cli_usage >&2
            return 1
            ;;
    esac
    store_init
    migrate_run
    cli_ensure_basics
    store_auto_purge
    term_start
    main_loop
}
