# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# core/text.sh - string helpers for fixed-width terminal layout
#
# Provides : text_trim text_char_width text_width text_clip text_clip_right
#            text_pad text_rpad text_repeat
# Out-vars : TRIM CW TW CLIP PAD RP REP
#
# Widths are terminal cells, not characters: CJK and emoji take two cells and
# combining marks none. Results come back through globals because the draw loop
# calls these hundreds of times per frame, and $(...) would fork each time.

# Any byte outside printable ASCII. Needs globasciiranges (set in main.sh),
# otherwise the range follows locale collation.
TEXT_NONASCII='*[^ -~]*'

# Parameter expansion only: no sed fork, no trouble with backslashes.
text_trim() { local s=$1; s=${s#"${s%%[![:space:]]*}"}; s=${s%"${s##*[![:space:]]}"}; TRIM=$s; }

# text_char_width CODEPOINT -> CW (0, 1 or 2)
# An approximation of the Unicode East Asian Width tables. Everything below
# U+0300 is one cell, which keeps the common Latin case to a single comparison.
text_char_width() {
  local cp=$1
  if ((cp < 0x300)); then CW=1
  elif ((cp <= 0x36F || (cp >= 0x200B && cp <= 0x200F) || (cp >= 0x20D0 && cp <= 0x20FF) ||
    (cp >= 0xFE00 && cp <= 0xFE0F) || (cp >= 0xFE20 && cp <= 0xFE2F))); then CW=0
  elif (((cp >= 0x1100 && cp <= 0x115F) || (cp >= 0x2E80 && cp <= 0x303E) ||
    (cp >= 0x3041 && cp <= 0x33FF) || (cp >= 0x3400 && cp <= 0x4DBF) ||
    (cp >= 0x4E00 && cp <= 0x9FFF) || (cp >= 0xA000 && cp <= 0xA4CF) ||
    (cp >= 0xAC00 && cp <= 0xD7A3) || (cp >= 0xF900 && cp <= 0xFAFF) ||
    (cp >= 0xFE30 && cp <= 0xFE6F) || (cp >= 0xFF00 && cp <= 0xFF60) ||
    (cp >= 0xFFE0 && cp <= 0xFFE6) || (cp >= 0x1F300 && cp <= 0x1F64F) ||
    (cp >= 0x1F680 && cp <= 0x1F6FF) || (cp >= 0x1F900 && cp <= 0x1F9FF) ||
    (cp >= 0x20000 && cp <= 0x3FFFD))); then CW=2
  else CW=1; fi
}

# text_width STRING -> TW : display width in cells.
text_width() {
  local s=$1 i cp w=0
  # shellcheck disable=SC2053  # the pattern is meant to glob
  if [[ $s != $TEXT_NONASCII ]]; then TW=${#s}; return 0; fi
  for ((i = 0; i < ${#s}; i++)); do
    printf -v cp '%d' "'${s:i:1}"; text_char_width "$cp"; w=$((w + CW))
  done
  TW=$w
}

# text_clip STRING WIDTH -> CLIP TW : longest prefix that fits in WIDTH cells.
# A wide character that would cross the edge is dropped, not split.
text_clip() {
  local s=$1 w=$2 i c cp used=0
  # shellcheck disable=SC2053
  if [[ $s != $TEXT_NONASCII ]]; then CLIP=${s:0:w}; TW=${#CLIP}; return 0; fi
  CLIP=""
  for ((i = 0; i < ${#s}; i++)); do
    c=${s:i:1}; printf -v cp '%d' "'$c"; text_char_width "$cp"
    ((used + CW > w)) && break
    CLIP+=$c; used=$((used + CW))
  done
  TW=$used
}

# Same, but keeps the right end (amounts stay readable with their decimals).
text_clip_right() {
  local s=$1 w=$2 i c cp used=0
  # shellcheck disable=SC2053
  if [[ $s != $TEXT_NONASCII ]]; then
    if ((w <= 0)); then CLIP=""; elif ((${#s} > w)); then CLIP=${s: -w}; else CLIP=$s; fi
    TW=${#CLIP}; return 0
  fi
  CLIP=""
  for ((i = ${#s} - 1; i >= 0; i--)); do
    c=${s:i:1}; printf -v cp '%d' "'$c"; text_char_width "$cp"
    ((used + CW > w)) && break
    CLIP=$c$CLIP; used=$((used + CW))
  done
  TW=$used
}

# Left-aligned, cut or padded to exactly w cells.
text_pad() {
  local s=$1 w=$2 n sp
  ((w < 0)) && w=0
  text_clip "$s" "$w"; PAD=$CLIP; n=$((w - TW))
  if ((n > 0)); then printf -v sp '%*s' "$n" ''; PAD+=$sp; fi
}

# Right-aligned, cut or padded to exactly w cells.
text_rpad() {
  local s=$1 w=$2 n
  ((w < 0)) && w=0
  text_clip_right "$s" "$w"; n=$((w - TW)); RP=$CLIP
  if ((n > 0)); then printf -v RP '%*s' "$n" ''; RP+=$CLIP; fi
}

# Spaces then substitution is cheaper than a loop and handles multibyte
# characters such as the box-drawing rule.
text_repeat() { local s n=$2; ((n < 0)) && n=0; printf -v s '%*s' "$n" ''; REP=${s// /$1}; }