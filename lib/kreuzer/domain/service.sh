# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# domain/service.sh - rules for changing data, shared by the CLI and the forms
#
# Depends on : data/*, core/*, domain/alerts.sh
# Provides   : svc_* (see below)
# Globals    : SVC_ERR SVC_DRY SVC_ID SVC_KIND SVC_NAME SVC_DATE SVC_TIME SVC_NOTE
#              SVC_MONTH SVC_CAT SVC_WAL SVC_ROW CLEAN TF TF_FILE
#
# Every svc_* function returns 0, or 1 with a message in SVC_ERR. None of them
# prints or prompts, so a form shows the message in its status line and the CLI
# prints it. Rules enforced here for sub-entries:
#   - a child has the same kind, date and wallet as its parent
#   - the children of an entry add up to at most its amount
#   - an entry cannot be moved under itself or its own descendants
#   - only income and expense rows can have children (not transfer rows)

SVC_ERR=""; SVC_DRY=0
SVC_ID=""; SVC_KIND=""; SVC_NAME=""; SVC_DATE=""; SVC_TIME=""; SVC_NOTE=""
SVC_MONTH=""; SVC_CAT=""; SVC_WAL=""; SVC_ROW=""; CLEAN=""
TF=(); TF_FILE=""

# ------------------------------------------------------------------ input parsing
svc_clean_note() { # -> SVC_NOTE ("-" when empty)
  local n=${1//$'\t'/ }; n=${n//$'\n'/ }
  text_trim "$n"; n=${TRIM:0:200}; SVC_NOTE=${n:--}
}

svc_clean_name() { # -> CLEAN
  local n=${1//$'\t'/ }; n=${n//$'\n'/ }
  text_trim "$n"; CLEAN=${TRIM:0:60}
}

svc_parse_amount() { money_parse "$1" || { SVC_ERR="bad amount '$1' (use 12 or 12.50)"; return 1; }; }

svc_parse_amount_signed() { money_parse_signed "$1" || { SVC_ERR="bad amount '$1' (use 12, 12.50 or -5)"; return 1; }; }

svc_parse_date() { # -> SVC_DATE (ISO)
  if [[ ${1,,} == today ]]; then printf -v SVC_DATE '%(%F)T' -1; return 0; fi
  if [[ $1 =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ && $(date -d "$1" +%F 2>/dev/null) == "$1" ]]; then SVC_DATE=$1; return 0; fi
  if date_parse "$1"; then SVC_DATE=$PD; return 0; fi
  SVC_ERR="bad date '$1' (use DD/MM/YYYY, DD/MM, YYYY-MM-DD or today)"; return 1
}

svc_parse_time() { # -> SVC_TIME ("-" for none)
  case ${1,,} in
    "" | none | -) SVC_TIME=-; return 0 ;;
    now) printf -v SVC_TIME '%(%H:%M)T' -1; return 0 ;;
  esac
  [[ $1 =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]] || { SVC_ERR="bad time '$1' (use HH:MM, now or none)"; return 1; }
  printf -v SVC_TIME '%02d:%s' "$((10#${1%%:*}))" "${1#*:}"
}

# ------------------------------------------------------------------ lookups
# A reference is a numeric id or an exact name (case-insensitive). The id wins.
svc_find_category() { # ref [kind] -> SVC_ID SVC_KIND SVC_NAME
  local -a m
  mapfile -t m < <(awk -F'\t' -v r="$1" -v k="${2:-}" '$1==r && (k=="" || $2==k)' "$CATS")
  ((${#m[@]})) || mapfile -t m < <(awk -F'\t' -v r="$1" -v k="${2:-}" 'tolower($3)==tolower(r) && (k=="" || $2==k)' "$CATS")
  case ${#m[@]} in
    0) SVC_ERR="no category '$1'"; return 1 ;;
    1) IFS=$'\t' read -r SVC_ID SVC_KIND SVC_NAME _ <<<"${m[0]}" ;;
    *) SVC_ERR="the category name '$1' is ambiguous (income and expense); use the id"; return 1 ;;
  esac
}

svc_find_wallet() { # ref -> SVC_ID SVC_NAME
  local -a m
  mapfile -t m < <(awk -F'\t' -v r="$1" '$1==r' "$WALS")
  ((${#m[@]})) || mapfile -t m < <(awk -F'\t' -v r="$1" 'tolower($2)==tolower(r)' "$WALS")
  case ${#m[@]} in
    0) SVC_ERR="no wallet '$1'"; return 1 ;;
    1) IFS=$'\t' read -r SVC_ID SVC_NAME _ <<<"${m[0]}" ;;
    *) SVC_ERR="the wallet name '$1' is ambiguous; use the id"; return 1 ;;
  esac
}

svc_check_refs() { # kind category_id wallet_id
  awk -F'\t' -v c="$2" -v k="$1" '$1==c && $2==k { f = 1 } END { exit !f }' "$CATS" ||
    { SVC_ERR="category $2 does not exist or is not of this kind"; return 1; }
  awk -F'\t' -v w="$3" '$1==w { f = 1 } END { exit !f }' "$WALS" ||
    { SVC_ERR="wallet $3 does not exist"; return 1; }
}

# ------------------------------------------------------------------ transactions
svc_tx_load() { # id -> TF TF_FILE
  [[ $1 =~ ^[0-9]+$ ]] || { SVC_ERR="'$1' is not a transaction id"; return 1; }
  tx_find "$1" || { SVC_ERR="no transaction $1"; return 1; }
}

# svc_parent_check ID KIND : the row must be able to be a parent of KIND (loads TF).
svc_parent_check() {
  svc_tx_load "$1" || return 1
  [[ ${TF[3]} == I || ${TF[3]} == E ]] && [[ ${TF[7]} == - ]] ||
    { SVC_ERR="entry $1 is part of a transfer and cannot have sub-entries"; return 1; }
  [[ ${TF[3]} == "$2" ]] ||
    { SVC_ERR="a sub-entry must be the same kind as its parent (entry $1 is of kind ${TF[3]})"; return 1; }
}

# svc_fit PARENT_FILE PARENT_ID PARENT_AMOUNT EXCLUDE_ID CENTS : does CENTS fit
# into what the parent has left, not counting row EXCLUDE_ID?
svc_fit() {
  local rem
  tx_children_sum "$1" "$2" "$4"
  rem=$(($3 - TC_SUM))
  ((rem >= $5)) && return 0
  money_format "$rem"; SVC_ERR="the amount is above what is left in entry $2 ($M)"; return 1
}

# svc_tx_add KIND CENTS CAT WAL DATE TIME NOTE PARENT -> NID SVC_MONTH SVC_CAT SVC_WAL
# CAT and WAL are ids, DATE is ISO, TIME "HH:MM" or "-", NOTE "-" for none,
# PARENT an id or "-". With a parent, DATE and WAL are taken from it.
svc_tx_add() {
  local kind=$1 cents=$2 cat=$3 wal=$4 d=$5 t=$6 note=$7 par=${8:--}
  [[ $kind == I || $kind == E ]] || { SVC_ERR="the kind must be income or expense"; return 1; }
  ((cents > 0)) || { SVC_ERR="the amount must be above zero"; return 1; }
  if [[ $par != - ]]; then
    svc_parent_check "$par" "$kind" || return 1
    d=${TF[1]}; wal=${TF[6]}
    [[ -n $cat ]] || cat=${TF[5]}
    svc_fit "$TF_FILE" "$par" "${TF[4]}" "" "$cents" || return 1
  fi
  svc_check_refs "$kind" "$cat" "$wal" || return 1
  tx_save "" "" "$d" "$t" "$kind" "$cents" "$cat" "$wal" "$note" "$par"
  SVC_MONTH=${d:0:7}; SVC_CAT=$cat; SVC_WAL=$wal
}

# svc_tx_edit ID CENTS CAT WAL DATE TIME NOTE PARENT
# "" keeps a value; "-" clears TIME, NOTE or PARENT. SVC_DRY=1 checks only.
svc_tx_edit() {
  local id=$1 cents=$2 cat=$3 wal=$4 d=$5 t=$6 note=$7 par=$8
  local kind oldfile oldd oldw oldpar newpar ids pd pw pc pfile
  svc_tx_load "$id" || return 1
  [[ ${TF[3]} == I || ${TF[3]} == E ]] && [[ ${TF[7]} == - ]] ||
    { SVC_ERR="entry $id belongs to a transfer; edit transfers in the interface, or delete and add again"; return 1; }
  oldfile=$TF_FILE; kind=${TF[3]}; oldd=${TF[1]}; oldw=${TF[6]}; oldpar=${TF[9]}
  [[ -n $cents ]] || cents=${TF[4]}
  [[ -n $cat ]] || cat=${TF[5]}
  [[ -n $wal ]] || wal=$oldw
  [[ -n $d ]] || d=$oldd
  [[ -n $t ]] || t=${TF[2]}
  [[ -n $note ]] || note=${TF[8]}
  newpar=$oldpar; [[ -n $par ]] && newpar=$par
  ((cents > 0)) || { SVC_ERR="the amount must be above zero"; return 1; }

  if [[ $newpar != - && $newpar != "$oldpar" ]]; then
    [[ $newpar != "$id" ]] || { SVC_ERR="an entry cannot be its own parent"; return 1; }
    ids=" $(tx_subtree_ids "$oldfile" "$id") "
    [[ $ids != *" $newpar "* ]] || { SVC_ERR="entry $newpar is inside entry $id"; return 1; }
    svc_parent_check "$newpar" "$kind" || return 1
    pd=${TF[1]}; pw=${TF[6]}; pc=${TF[4]}; pfile=$TF_FILE
    d=$pd; wal=$pw
    svc_fit "$pfile" "$newpar" "$pc" "$id" "$cents" || return 1
  elif [[ $newpar != - ]]; then
    if [[ $d != "$oldd" || $wal != "$oldw" ]]; then
      SVC_ERR="entry $id is a sub-entry and follows its parent's date and wallet; change the parent, or detach it first"; return 1
    fi
    svc_tx_load "$newpar" || return 1
    pc=${TF[4]}; pfile=$TF_FILE
    svc_fit "$pfile" "$newpar" "$pc" "$id" "$cents" || return 1
  fi

  tx_children_sum "$oldfile" "$id"
  if ((cents < TC_SUM)); then
    money_format "$TC_SUM"; SVC_ERR="the amount is below the total of its sub-entries ($M)"; return 1
  fi
  svc_check_refs "$kind" "$cat" "$wal" || return 1
  ((SVC_DRY)) && return 0
  if [[ $d != "$oldd" || $wal != "$oldw" ]]; then tx_move_descendants "$oldfile" "$id" "$d" "$wal"; fi
  tx_save "$id" "$oldd" "$d" "$t" "$kind" "$cents" "$cat" "$wal" "$note" "$newpar"
  SVC_MONTH=${d:0:7}; SVC_CAT=$cat; SVC_WAL=$wal
}

# svc_transfer_add CENTS FROM TO FEE DATE TIME NOTE -> SVC_MONTH FEEC
svc_transfer_add() {
  local cents=$1 from=$2 to=$3 fee=$4 d=$5 t=$6 note=$7
  ((cents > 0)) || { SVC_ERR="the amount must be above zero"; return 1; }
  [[ $from != "$to" ]] || { SVC_ERR="choose two different wallets"; return 1; }
  awk -F'\t' -v a="$from" -v b="$to" '$1==a { x = 1 } $1==b { y = 1 } END { exit !(x && y) }' "$WALS" ||
    { SVC_ERR="both wallets must exist"; return 1; }
  tx_save_transfer "" "" "$d" "$t" "$cents" "$from" "$to" "$fee" "$note"
  SVC_MONTH=${d:0:7}
}

# ------------------------------------------------------------------ categories, wallets, budget
svc_category_add() { # kind name -> NID
  svc_clean_name "$2"
  [[ -n $CLEAN ]] || { SVC_ERR="the name is empty"; return 1; }
  if category_name_exists "$1" "$CLEAN"; then SVC_ERR="a category named '$CLEAN' already exists"; return 1; fi
  category_create "$1" "$CLEAN"
}

svc_category_rename() { # id name
  local kind
  kind=$(awk -F'\t' -v i="$1" '$1==i { print $2 }' "$CATS")
  [[ -n $kind ]] || { SVC_ERR="no category $1"; return 1; }
  svc_clean_name "$2"
  [[ -n $CLEAN ]] || { SVC_ERR="the name is empty"; return 1; }
  if category_name_exists "$kind" "$CLEAN" "$1"; then SVC_ERR="a category named '$CLEAN' already exists"; return 1; fi
  category_rename "$1" "$CLEAN"
}

svc_category_quota() { # id cents (0 removes)
  awk -F'\t' -v i="$1" '$1==i && $2=="E" { f = 1 } END { exit !f }' "$CATS" ||
    { SVC_ERR="only expense categories have quotas"; return 1; }
  budget_set_quota "$1" "$2"
}

svc_category_delete() { trash_meta "$CATS" C "$1" || { SVC_ERR="no category $1"; return 1; }; }

svc_wallet_check() { # name exclude_id lower upper
  [[ -n $1 ]] || { SVC_ERR="the name is empty"; return 1; }
  if wallet_name_exists "$1" "$2"; then SVC_ERR="a wallet named '$1' already exists"; return 1; fi
  if [[ $3 != - && $4 != - ]] && (($4 <= $3)); then SVC_ERR="the upper bound must be above the lower bound"; return 1; fi
  return 0
}

svc_wallet_add() { # name open_cents open_date lower upper -> NID
  svc_clean_name "$1"; svc_wallet_check "$CLEAN" "" "$4" "$5" || return 1
  wallet_create "$CLEAN" "$2" "$3" "$4" "$5"
}

svc_wallet_update() { # id name open_cents open_date lower upper
  svc_clean_name "$2"; svc_wallet_check "$CLEAN" "$1" "$5" "$6" || return 1
  wallet_update "$1" "$CLEAN" "$3" "$4" "$5" "$6"
}

svc_wallet_delete() { trash_meta "$WALS" W "$1" || { SVC_ERR="no wallet $1"; return 1; }; }

svc_budget_set() { # month cents (0 removes)
  [[ $1 =~ ^[0-9]{4}-(0[1-9]|1[0-2])$ ]] || { SVC_ERR="month must look like 2026-11"; return 1; }
  budget_set_month "$1" "$2"
}

# ------------------------------------------------------------------ trash
svc_trash_row() { # id -> SVC_ROW
  [[ $1 =~ ^[0-9]+$ ]] || { SVC_ERR="'$1' is not a trash id"; return 1; }
  SVC_ROW=$(awk -F'\t' -v i="$1" '$1==i' "$TRASH")
  [[ -n $SVC_ROW ]] || { SVC_ERR="no trash item $1"; return 1; }
}

# Restoring must not break the amount rule: simulate month file plus the rows
# to restore, and refuse when an id already exists or a parent would be overfull.
svc_restore_tx_check() { # trash id
  local ids src f out
  local -a rows
  ids=$(trash_tx_closure restore "$1")
  src=$(awk -F'\t' -v i="$1" '$1==i { print $4 }' "$TRASH")
  f="$DATA/$src"; [[ -f $f ]] || f=/dev/null
  mapfile -t rows < <(trash_rows_by_ids "$ids" | cut -f5-)
  out=$(awk -F'\t' '
    { if ($1 in amt) { dup = $1; next } amt[$1] = $5; par[$1] = $10 }
    END {
      if (dup != "") { print "entry " dup " already exists"; exit 1 }
      for (i in par) if (par[i] ~ /^[0-9]+$/) {
        if (!(par[i] in amt)) { print "the parent " par[i] " of entry " i " is missing"; exit 1 }
        sum[par[i]] += amt[i]
      }
      for (p in sum) if (sum[p] > amt[p]) {
        print "restoring would make the sub-entries of entry " p " add up to " sum[p] ", above its amount " amt[p]; exit 1 }
    }' "$f" <(printf '%s\n' "${rows[@]}"))
  [[ -z $out ]] && return 0
  SVC_ERR=$out; return 1
}

svc_trash_restore() { # trash id
  local kind r1 r2 r3 r8
  svc_trash_row "$1" || return 1
  IFS=$'\t' read -r _ _ kind _ r1 r2 r3 _ _ _ _ r8 _ <<<"$SVC_ROW"
  case $kind in
    C) if category_name_exists "$r2" "$r3"; then SVC_ERR="a category named '$r3' exists already; rename it first"; return 1; fi ;;
    W) if wallet_name_exists "$r2"; then SVC_ERR="a wallet named '$r2' exists already; rename it first"; return 1; fi ;;
    T) [[ $r8 == - ]] && { svc_restore_tx_check "$1" || return 1; } ;;
  esac
  trash_restore "$SVC_ROW"
}

svc_trash_purge() { svc_trash_row "$1" || return 1; trash_purge "$SVC_ROW"; }

svc_trash_empty() { : >"$TRASH"; budget_prune_quotas; }

# svc_rollover_set MONTH TARGET N : TARGET is T or an expense category id. N is
# 0 to 12; 0 removes the decision. A month that has not happened yet, has no
# budget, or has nothing left over or overspent cannot be rolled over.
svc_rollover_set() {
  local cur
  [[ $1 =~ ^[0-9]{4}-(0[1-9]|1[0-2])$ ]] || { SVC_ERR="month must look like 2026-11"; return 1; }
  [[ $3 =~ ^[0-9]+$ ]] && (($3 <= 12)) || { SVC_ERR="the number of months must be 0 to 12"; return 1; }
  printf -v cur '%(%Y-%m)T' -1
  if [[ $1 > $cur ]]; then SVC_ERR="$1 has not happened yet"; return 1; fi
  if [[ $2 != T ]]; then
    awk -F'\t' -v i="$2" '$1 == i && $2 == "E" { f = 1 } END { exit !f }' "$CATS" ||
      { SVC_ERR="only expense categories have a quota to roll over"; return 1; }
  fi
  if (($3 > 0)); then
    rollover_calc "$1" "$2" 1
    ((RBASE > 0)) || { SVC_ERR="no budget is set for $1, so there is nothing to roll over"; return 1; }
    ((RRES != 0)) || { SVC_ERR="nothing is left over or overspent in $1"; return 1; }
  fi
  rollover_set "$1" "$2" "$3"
}