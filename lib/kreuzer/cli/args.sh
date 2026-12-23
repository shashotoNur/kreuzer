# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/args.sh - option parsing, output and confirmation for the noun-verb commands
#
# Depends on : domain/service.sh, core/money, VERSIONF, STORE_FORMAT
# Provides   : cli_parse cli_fail cli_usage_err cli_confirm cli_emit cli_month
#              cli_money_out cli_alerts cli_require_format
# Globals    : OPT ARGS CLI_ERR CLI_MONTH CLI_AMT
#
# Exit codes: 0 ok, 1 failure, 2 usage error. Options may appear anywhere.
# `--` ends option parsing (needed for a positional that starts with a dash).

CLI_ERR=""; CLI_MONTH=""; CLI_AMT=""
declare -gA OPT=()
ARGS=()
declare -gA CLI_SHORT=([a]=amount [c]=category [w]=wallet [d]=date [t]=time [n]=note [p]=parent [m]=month [f]=format)
CLI_OPTS=" amount category wallet date time note parent month format name open open-date lower upper since until min max text from-wallet to-wallet fee "

cli_fail() { printf '%s: %s\n' "$APP" "$*" >&2; exit 1; }
cli_usage_err() { printf '%s: %s\n' "$APP" "$*" >&2; exit 2; }

cli_known_opt() { [[ $CLI_OPTS == *" $1 "* ]] || { CLI_ERR="unknown option --$1"; return 1; }; }

# Fills OPT (name -> value) and ARGS (positionals). Status 1 with CLI_ERR set.
cli_parse() {
  local a k
  OPT=(); ARGS=()
  while (($#)); do
    a=$1; shift
    case $a in
      --) ARGS+=("$@"); break ;;
      -y | --yes) OPT[yes]=1 ;;
      -i | --income) OPT[income]=1 ;;
      -e | --expense) OPT[expense]=1 ;;
      --children) OPT[children]=1 ;;
      --*=*) k=${a%%=*}; k=${k#--}
        cli_known_opt "$k" || return 1
        OPT[$k]=${a#*=} ;;
      --?*) k=${a#--}
        cli_known_opt "$k" || return 1
        (($#)) || { CLI_ERR="--$k needs a value"; return 1; }
        OPT[$k]=$1; shift ;;
      -?) k=${CLI_SHORT[${a#-}]:-}
        [[ -n $k ]] || { CLI_ERR="unknown option $a"; return 1; }
        (($#)) || { CLI_ERR="$a needs a value"; return 1; }
        OPT[$k]=$1; shift ;;
      *) ARGS+=("$a") ;;
    esac
  done
}

# Refuses data that is not in the current format, like `verify` does.
cli_require_format() {
  local v=0
  [[ -s $VERSIONF ]] && v=$(<"$VERSIONF")
  ((v == STORE_FORMAT)) || log_die "the data is not in format $STORE_FORMAT yet (found ${v:-none}); start $APP once to convert it"
}

# Destructive or discouraged actions need --yes, or an answer on a terminal.
cli_confirm() { # question
  local a
  [[ -n ${OPT[yes]:-} ]] && return 0
  [[ -t 0 && -t 2 ]] || cli_fail "$1 Pass --yes to confirm."
  read -r -p "$1 [y/N] " a
  [[ $a == [yY]* ]] || cli_fail "cancelled"
}

# Warnings and good news from the alert checks go to stderr.
cli_alerts() {
  local a
  for a in "${ALERTS[@]}"; do
    if [[ ${a:0:1} == G ]]; then printf 'note: %s\n' "${a:2}" >&2; else printf 'warning: %s\n' "${a:2}" >&2; fi
  done
  ALERTS=()
}

cli_month() { # --month or the current month -> CLI_MONTH
  CLI_MONTH=${OPT[month]:-}
  if [[ -z $CLI_MONTH ]]; then printf -v CLI_MONTH '%(%Y-%m)T' -1
  elif [[ ! $CLI_MONTH =~ ^[0-9]{4}-(0[1-9]|1[0-2])$ ]]; then cli_usage_err "month must look like 2026-11"; fi
}

# Plain decimals for tsv (machine readable), currency format for tables.
cli_money_out() { # cents -> CLI_AMT
  if [[ ${OPT[format]:-table} == tsv ]]; then money_plain "$1"; CLI_AMT=$PL; else money_format "$1"; CLI_AMT=$M; fi
}

# Reads TSV on stdin, first line is the header.
cli_emit() {
  if [[ ${OPT[format]:-table} == tsv ]]; then cat; return 0; fi
  awk -F'\t' '
    { for (i = 1; i <= NF; i++) { r[NR, i] = $i; if (length($i) > w[i]) w[i] = length($i) } if (NF > nf) nf = NF }
    END { for (n = 1; n <= NR; n++) { line = ""; for (i = 1; i <= nf; i++) line = line sprintf("%-" w[i] "s  ", r[n, i]); sub(/ +$/, "", line); print line } }'
}