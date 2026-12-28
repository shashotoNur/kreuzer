# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/complete.sh - candidates for shell completion (hidden: kreuzer __complete)
#
# Depends on : cli/args.sh (CLI_OPTS CLI_SHORT), data/store.sh paths
# Provides   : cli_complete
# Globals    : CN OK
#
# Called as `kreuzer __complete WORD...` with the words after "kreuzer"; the
# last one is being completed and may be empty. Prints the matching candidates,
# one per line, and always succeeds. Read-only: no lock, no prompts, no writes.

CLI_TOP=(tx category wallet budget schedule due trash export backup verify undo redo encrypt decrypt passwd completion)
CN=()
OK=""

complete_print() { # prefix candidate...
    local p=$1 c
    shift
    for c in "$@"; do [[ $c == "$p"* ]] && printf '%s\n' "$c"; done
    return 0
}

complete_names() { # file column -> CN (sorted, unique)
    CN=()
    [[ -r $1 ]] || return 0
    mapfile -t CN < <(awk -F'\t' -v c="$2" '{ print $c }' "$1" | sort -u)
}

complete_months() {
    local f
    CN=()
    while IFS= read -r f; do
        f=${f##*/}
        CN+=("${f%.tsv}")
    done < <(store_months)
}

# Ids of the current month only: a full history would be too long to scan by eye.
complete_tx_ids() {
    local f
    CN=()
    printf -v f '%(%Y-%m)T' -1
    f="$DATA/$f.tsv"
    [[ -r $f ]] && mapfile -t CN < <(cut -f1 "$f" | sort -n | tail -n 50)
    return 0
}

# complete_option_key WORD -> OK : the long name of an option that takes a
# value. Status 1 for flags (--yes), for --opt=value, and for non-options.
complete_option_key() {
    local a=$1
    OK=""
    case $a in
        --*=*) return 1 ;;
        --?*) [[ $CLI_OPTS == *" ${a#--} "* ]] && {
            OK=${a#--}
            return 0
        } ;;
        -?) [[ -n ${CLI_SHORT[${a#-}]:-} ]] && {
            OK=${CLI_SHORT[${a#-}]}
            return 0
        } ;;
    esac
    return 1
}

complete_option_value() { # option cur
    complete_option_key "$1"
    case $OK in
        category)
            complete_names "$CATS" 3
            complete_print "$2" "${CN[@]}"
            ;;
        wallet | from-wallet | to-wallet)
            complete_names "$WALS" 2
            complete_print "$2" "${CN[@]}"
            ;;
        format) complete_print "$2" table tsv json ;;
        month)
            complete_months
            complete_print "$2" "${CN[@]}"
            ;;
        parent)
            complete_tx_ids
            complete_print "$2" none "${CN[@]}"
            ;;
        time) complete_print "$2" now none ;;
        date | since | until | open-date) complete_print "$2" today ;;
        unit) complete_print "$2" day week month ;;
        every) complete_print "$2" 1 2 3 1/2 1/4 ;;
        lower | upper) complete_print "$2" none ;;
    esac
    return 0
}

cli_complete() {
    local -a w=("$@") verbs ol
    local n cur prev="" noun="" verb="" pos=0 i a
    ((${#w[@]})) || w=("")
    n=${#w[@]}
    cur=${w[n - 1]}
    ((n > 1)) && prev=${w[n - 2]}

    if complete_option_key "$prev"; then
        complete_option_value "$prev" "$cur"
        return 0
    fi

    # Words before the current one: the first plain word is the noun, the second
    # the verb, the rest are positionals. An option that takes a value consumes it.
    for ((i = 0; i < n - 1; i++)); do
        a=${w[i]}
        case $a in
            -*) complete_option_key "$a" && i=$((i + 1)) ;;
            *) if [[ -z $noun ]]; then noun=$a; elif [[ -z $verb ]]; then verb=$a; else pos=$((pos + 1)); fi ;;
        esac
    done

    if [[ -z $noun ]]; then
        if [[ $cur == -* ]]; then
            complete_print "$cur" --help --version --dump-keys --check
        else complete_print "$cur" "${CLI_TOP[@]}"; fi
        return 0
    fi
    case $noun in
        tx) verbs=(add transfer list show edit delete) ;;
        category) verbs=(list add rename set-quota delete) ;;
        wallet) verbs=(list add edit delete) ;;
        budget) verbs=(show set rollover) ;;
        schedule) verbs=(list add edit delete confirm skip postpone) ;;
        trash) verbs=(list restore purge empty) ;;
        export)
            [[ -z $verb && $cur != -* ]] && {
                complete_months
                complete_print "$cur" "${CN[@]}"
            }
            return 0
            ;;
        completion)
            [[ -z $verb ]] && complete_print "$cur" bash zsh fish
            return 0
            ;;
        *) return 0 ;;
    esac
    if [[ -z $verb ]]; then
        complete_print "$cur" "${verbs[@]}"
        return 0
    fi

    if [[ $cur == -* ]]; then
        case $noun:$verb in
            tx:add) ol=(--income --expense --amount --category --wallet --date --time --note --parent) ;;
            tx:transfer) ol=(--amount --from-wallet --to-wallet --fee --date --time --note) ;;
            tx:list) ol=(--month --category --wallet --since --until --min --max --text --children --format) ;;
            tx:edit) ol=(--amount --category --wallet --date --time --note --parent) ;;
            tx:delete | category:set-quota | category:delete | wallet:delete | trash:purge | trash:empty) ol=(--yes) ;;
            category:list | budget:show) ol=(--month --format) ;;
            category:add) ol=(--income --expense) ;;
            wallet:list | trash:list) ol=(--format) ;;
            wallet:add) ol=(--open --open-date --lower --upper) ;;
            wallet:edit) ol=(--name --open --open-date --lower --upper) ;;
            budget:set) ol=(--month --yes) ;;
            schedule:add) ol=(--income --expense --amount --category --wallet --every --unit --start --end --lead --note) ;;
            schedule:edit) ol=(--amount --category --wallet --every --unit --start --end --lead --note) ;;
            schedule:confirm) ol=(--amount --date) ;;
            schedule:delete) ol=(--yes) ;;
            schedule:list) ol=(--format) ;;
            *) ol=() ;;
        esac
        complete_print "$cur" "${ol[@]}"
        return 0
    fi
    case $noun:$verb in
        tx:show | tx:edit | tx:delete) ((pos == 0)) && {
            complete_tx_ids
            complete_print "$cur" "${CN[@]}"
        } ;;
        category:rename | category:set-quota | category:delete) ((pos == 0)) && {
            complete_names "$CATS" 3
            complete_print "$cur" "${CN[@]}"
        } ;;
        wallet:edit | wallet:delete) ((pos == 0)) && {
            complete_names "$WALS" 2
            complete_print "$cur" "${CN[@]}"
        } ;;
        schedule:edit | schedule:delete | schedule:confirm | schedule:skip | schedule:postpone) ((pos == 0)) && {
            complete_names "$SCHED" 1
            complete_print "$cur" "${CN[@]}"
        } ;;
        trash:restore | trash:purge) ((pos == 0)) && {
            complete_names "$TRASH" 1
            complete_print "$cur" "${CN[@]}"
        } ;;
    esac
    return 0
}
