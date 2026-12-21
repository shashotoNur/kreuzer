# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# screens/common.sh - screen contract and code shared by the transaction screens
#
# Depends on : ui/state.sh, core/money, core/text, theme colours
# Provides   : screen_title screen_title_tx screen_row_tx
# Out-vars   : TL CH RR RR2
#
# A screen NAME provides screen_NAME_load, _row, _title and _viz:
#   _load   fills ROWS_DATA (raw rows), TX (rows behind the charts), SELECTABLE
#   _row    formats one raw row into RR (and RR2 when RH is 2, the card layout)
#   _title  sets TL (heading) and CH (column header, may be empty)
#   _viz    draws the chart pane
# Screens are looked up by name at call time, so a new screen is one new file
# plus an entry in SCREENS (ui/state.sh).

screen_title() { CH=""; "screen_${SCREEN}_title"; ((RH == 2)) && CH=""; return 0; }

# Heading and column header of every list that shows transactions. Columns that
# do not fit are dropped, so the header must follow the same flags as the rows.
screen_title_tx() { # heading
  local n=${#ROWS_DATA[@]} dir="↓" x
  ((TXREV)) || dir="↑"
  TL="$1 - $n items - sort: $TXSORT $dir"
  CH=""
  ((RH == 2)) && return 0
  printf -v CH '%-10s ' Date
  if ((TXTIME)); then printf -v x '%-5s ' Time; CH+=$x; fi
  printf -v x '%12s %-12s ' Amount Category; CH+=$x
  if ((TXWAL)); then printf -v x '%-10s ' Wallet; CH+=$x; fi
  CH+=Note
}

# One transaction row. Input is a tx_load row:
# id, "date time", kind, cents, category, wallet, note, transfer_id, category_id, wallet_id
# With RH=2 (narrow terminals) the row is a card: date and amount, then a second
# line with category, wallet and note.
screen_row_tx() {
  local id dt kind cents cat wal note tr cid wid d t sg col cc wc nw dtxt l2 c1 c2 c3 c4
  IFS=$'\t' read -r id dt kind cents cat wal note tr cid wid <<<"$1"
  d=${dt%% *}; t=${dt#* }
  [[ $t == - ]] && t=""
  [[ $note == - ]] && note=""
  sg=$cents; col=$C_INC
  case $kind in E) sg=$((-cents)); col=$C_EXP ;; TO) sg=$((-cents)); col=$C_XFR ;; TI) col=$C_XFR ;; esac
  money_format "$sg"; ((sg >= 0)) && M="+$M"
  # Warning colour on DELETED makes orphaned rows easy to spot.
  cc=$C_TXT; [[ $cat == DELETED ]] && cc=$C_WARN; [[ $cat == Transfer ]] && cc=$C_XFR
  RR2=""
  if ((RH == 2)); then
    dtxt="${d:8:2}/${d:5:2}"
    ((LW >= 26)) && dtxt+="/${d:0:4}"
    if [[ -n $t ]] && ((LW >= 32)); then dtxt+=" $t"; fi
    text_pad "$dtxt" $((LW - 13)); c1=$PAD
    text_rpad "$M" 12; RR="${C_DIM}$c1${RST} ${col}$RP${RST}"
    l2="  $cat"
    [[ -n $wal ]] && l2+=" · $wal"
    [[ -n $note ]] && l2+=" · $note"
    text_pad "$l2" "$LW"; RR2="${cc}$PAD${RST}"
    return 0
  fi
  text_pad "${d:8:2}/${d:5:2}/${d:0:4}" 10; c1=$PAD
  text_pad "$t" 5; c2=$PAD
  text_rpad "$M" 12; c3=$RP
  text_pad "$cat" 12; c4=$PAD
  RR="${C_DIM}$c1${RST}"
  ((TXTIME)) && RR+=" ${C_DIM}$c2${RST}"
  RR+=" ${col}$c3${RST} ${cc}$c4${RST}"
  # 37 columns are used before the note; the optional columns take their share.
  nw=$((LW - 37)); ((TXTIME)) && nw=$((nw - 6))
  if ((TXWAL)); then
    wc=$C_DIM; [[ $wal == DELETED ]] && wc=$C_WARN
    text_pad "$wal" 10; RR+=" ${wc}$PAD${RST}"; nw=$((nw - 11))
  fi
  text_pad "$note" "$nw"; RR+=" ${C_TXT}$PAD${RST}"
}