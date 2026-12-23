# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# forms/entry.sh - income and expense form, plus helpers shared by all forms
#
# Depends on : ui/form.sh, domain/alerts.sh, data/transactions.sh, viz/entry.sh
# Provides   : entry_form entry_preview entry_pick_wallet entry_pick_categories
#              entry_pick_income entry_pick_expense entry_default_date entry_save_done
# Globals    : FKIND OLD_M OLD_AMT OLD_WAL OLD_ID LASTW
#
# Forms never reload data themselves: after a write they call entry_save_done,
# which goes through refresh so charts and caches stay consistent.

FKIND=""; OLD_M=""; OLD_AMT=0; OLD_WAL=""; OLD_ID=""; LASTW=""

# Pickers fill PICK with "id<TAB>label". Passed to form_field as pick:FN.
entry_pick_wallet() {
  local l id nm x; PICK=()
  for l in "${WB[@]}"; do IFS=$'\t' read -r id nm x <<<"$l"; PICK+=("$id"$'\t'"$nm"); done
}
entry_pick_categories() { category_list "$1"; PICK=("${CATL[@]}"); }
entry_pick_income() { entry_pick_categories I; }
entry_pick_expense() { entry_pick_categories E; }

# Default date of a new entry: the viewed day, today if the viewed month is the
# current one, otherwise the first of the viewed month. Always shown for
# confirmation, never silently applied.
entry_default_date() { # -> DMY
  local t; printf -v t '%(%F)T' -1
  if [[ $SCREEN == daily ]]; then date_display "$DAY"; else date_display "$t"; fi
}

# A save may land in a month other than the one on screen (the date field is
# free), so say where it went; otherwise the entry would seem to vanish.
entry_save_done() { # iso_date
  local m=${1:0:7} msg="Saved."
  [[ $m == "$MONTH" || $SCREEN == search || $SCREEN == daily ]] || msg="Saved in $m (not the month shown)."
  canvas_flash "$C_OK" "$msg"; refresh; widget_alerts
}

# Live preview under the form: projected wallet balance, quota and budget
# effects. It also feeds ENT_* so the charts show the state after saving. When
# editing, only the change against the old values counts (OLD_*), otherwise the
# entry would be counted twice.
entry_preview() {
  local na=0 d l id kd nm sp q nb a b col msg=""
  ENT_MONTH=$MONTH; ENT_CAT=${FID[1]}; ENT_WAL=${FID[2]}; ENT_WAL2=""
  money_parse "${FV[0]}" && na=$PM
  date_parse "${FV[3]}" && ENT_MONTH=${PD:0:7}
  ENT_AMT=$na; [[ $ENT_MONTH == "$OLD_M" ]] && ENT_AMT=$((na - OLD_AMT))
  preview_load
  PVL=()
  if balances_get "$ENT_WAL"; then
    d=$na; [[ $ENT_WAL == "$OLD_WAL" ]] && d=$((na - OLD_AMT))
    [[ $FKIND == E ]] && d=$((-d))
    nb=$((WBB + d)); money_format "$WBB"; a=$M; money_format "$nb"; b=$M; col=$C_TXT
    if [[ $WBL != - ]] && ((nb <= WBL)); then col=$C_WARN; msg="  below lower bound"; fi
    if [[ $WBU != - ]] && ((nb >= WBU)); then col=$C_OK; msg="  upper bound reached"; fi
    PVL+=("${C_DIM}$WBN${RST}  $a → ${col}$b${RST}${C_DIM}$msg${RST}")
  fi
  if [[ $FKIND == E ]]; then
    for l in "${ENT_CS[@]}"; do
      IFS=$'\t' read -r id kd nm sp q <<<"$l"
      [[ $id == "$ENT_CAT" ]] || continue
      if ((q > 0 && sp + ENT_AMT > q)); then money_format $((sp + ENT_AMT - q)); PVL+=("${C_WARN}$nm would be over its quota by $M${RST}"); fi
    done
    if ((ENT_BUD > 0 && ENT_EXP + ENT_AMT > ENT_BUD)); then
      money_format $((ENT_EXP + ENT_AMT - ENT_BUD)); PVL+=("${C_WARN}The monthly budget would be exceeded by $M${RST}")
    fi
  fi
}

# entry_form KIND [ROW] : add (no row) or edit (a tx_load row) an income or expense.
entry_form() {
  local kind=$1 row=${2:-} id="" dt k cents cat wal note tr cid wid d t nt ttl pk vz od="" tm
  local va="" vc="" vcid="" vw="" vwid="" vnt="" vtm="" vd
  ((${#WB[@]})) || { canvas_flash "$C_WARN" "Create a wallet first (screen 5)"; draw; return 0; }
  if [[ -n $row ]]; then IFS=$'\t' read -r id dt k cents cat wal note tr cid wid <<<"$row"; kind=$k; fi
  category_has_kind "$kind" || { canvas_flash "$C_WARN" "Create a category of this type first (screen 4)"; draw; return 0; }
  FKIND=$kind; OLD_M=""; OLD_AMT=0; OLD_WAL=""; OLD_ID=""
  if [[ $kind == I ]]; then ttl="Add income"; pk=entry_pick_income; vz=viz_entry_income
  else ttl="Add expense"; pk=entry_pick_expense; vz=viz_entry_expense; fi
  entry_default_date; vd=$DMY
  printf -v vtm "%(%H:%M)T" -1
  IFS=$'\t' read -r vwid vw _ <<<"${WB[0]}"
  # The last used wallet is preselected: people tend to enter in runs.
  [[ -n $LASTW ]] && balances_name "$LASTW" && { vwid=$LASTW; vw=$WNM; }
  if [[ -n $id ]]; then
    ttl=${ttl/Add/Edit}; od=${dt%% *}; tm=${dt#* }
    [[ $tm == - ]] && tm=""; [[ $note == - ]] && note=""
    date_display "$od"; vd=$DMY; money_plain "$cents"; va=${PL/./$DEC}; vtm=$tm; vnt=$note
    # A DELETED category or wallet must be chosen again; there is nothing to keep.
    vc=$cat; vcid=$cid; [[ $cat == DELETED ]] && { vc=""; vcid=""; }
    vw=$wal; vwid=$wid; [[ $wal == DELETED ]] && { vw=""; vwid=""; }
    OLD_M=${od:0:7}; OLD_AMT=$cents; OLD_WAL=$wid; OLD_ID=$id
  fi
  form_begin "$ttl" entry_preview entry_validate "$vz"
  form_field Amount money "$va" "Amount, for example 12.50"
  form_field Category "pick:$pk" "$vc" "Enter to choose, type a letter to jump" "$vcid"
  form_field Wallet "pick:entry_pick_wallet" "$vw" "Enter to choose" "$vwid"
  form_field Date date "$vd" "Arrows: segment and value. Digits: type. t: today. c: calendar"
  form_field Time time "$vtm" "Arrows: segment and value. n: now. c or Delete: clear"
  form_field Note otext "$vnt" "Optional"
  if form_run; then
    money_parse "${FV[0]}"; cents=$PM
    date_parse "${FV[3]}"; d=$PD
    t=${FV[4]}; [[ -n $t ]] || t=-
    nt=${FV[5]//$'\t'/ }; [[ -n $nt ]] || nt=-
    if [[ -n $id ]]; then
      svc_tx_edit "$id" "$cents" "${FID[1]}" "${FID[2]}" "$d" "$t" "$nt" "" ||
        { canvas_flash "$C_BAD" "Not saved: $SVC_ERR"; draw; return 0; }
    else tx_save "" "" "$d" "$t" "$kind" "$cents" "${FID[1]}" "${FID[2]}" "$nt"; fi
    LASTW=${FID[2]}
    alerts_check "${d:0:7}" "${FID[1]}" "${FID[2]}" "" "$kind"
    entry_save_done "$d"
  else draw; fi
}

# Form-level check for edits, so a refusal (for example an amount below the
# sub-entries' total) shows up on [ Save ] and the typed values are kept.
entry_validate() {
  local c d rc=0
  [[ -n $OLD_ID ]] || return 0
  money_parse "${FV[0]}"; c=$PM; date_parse "${FV[3]}"; d=$PD
  SVC_DRY=1
  svc_tx_edit "$OLD_ID" "$c" "${FID[1]}" "${FID[2]}" "$d" "${FV[4]:--}" "" "" || { FERR=$SVC_ERR; rc=1; }
  SVC_DRY=0
  return $rc
}