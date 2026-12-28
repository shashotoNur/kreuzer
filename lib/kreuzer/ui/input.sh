# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# ui/input.sh - keyboard and mouse input, and the resize guard
#
# Depends on : term_layout term_size_changed (ui/term.sh), RESIZED
# Provides   : input_read_key input_is_passive input_key_label
# Out-vars   : KEY KN
#
# KEY is a printable character or one of: ENTER ESC TAB SHIFT_TAB SPACE COMMA
# BACKSPACE UP DOWN LEFT RIGHT HOME END DELETE PGUP PGDN CTRL_A CTRL_D CTRL_E
# CTRL_K CTRL_U CTRL_X CTRL_Y CTRL_Z REDO UNDO WHEELUP WHEELDOWN RESIZE IGNORE
# EOF UNKNOWN.
# Space and comma get names because the config file separates keys with commas.
#
# Every loop that waits for input calls input_read_key, so the layout is
# recomputed in exactly one place and no popup, form or prompt can miss a resize.

KEY=""
KN=""

input_read_key() {
    local k ch seq rc
    KEY=""
    while :; do
        if ((RESIZED)); then
            RESIZED=0
            term_layout
            KEY=RESIZE
            return 0
        fi
        # The timeout makes an idle app look at the window size once a second. A
        # timeout and a trapped signal both end read with a status above 128.
        IFS= read -rsn1 -t 1 k
        rc=$?
        ((rc <= 128)) && break
        if term_size_changed; then
            term_layout
            KEY=RESIZE
            return 0
        fi
    done
    if ((rc != 0)); then
        KEY=EOF
        return 0
    fi
    case $k in
        "") KEY=ENTER ;;
        $'\t') KEY=TAB ;;
        " ") KEY=SPACE ;;
        ",") KEY=COMMA ;;
        $'\x7f' | $'\b') KEY=BACKSPACE ;;
        $'\x01') KEY=CTRL_A ;;
        $'\x04') KEY=CTRL_D ;;
        $'\x05') KEY=CTRL_E ;;
        $'\x0b') KEY=CTRL_K ;;
        $'\x15') KEY=CTRL_U ;;
        $'\x18') KEY=CTRL_X ;;
        $'\x19') KEY=CTRL_Y ;;
        $'\x1a') KEY=CTRL_Z ;;
        $'\e')
            # A lone Esc and an escape sequence both start with the same byte. The
            # short timeout tells them apart: sequences arrive in one burst.
            if IFS= read -rsn1 -t 0.03 ch; then
                if [[ $ch == "[" || $ch == "O" ]]; then
                    seq=""
                    while IFS= read -rsn1 -t 0.03 ch; do
                        seq+=$ch
                        [[ $ch == [A-Za-z~] ]] && break
                    done
                    case $seq in
                        A) KEY=UP ;; B) KEY=DOWN ;; C) KEY=RIGHT ;; D) KEY=LEFT ;;
                        H | 1~ | 7~) KEY=HOME ;; F | 4~ | 8~) KEY=END ;;
                        3~) KEY=DELETE ;; 5~) KEY=PGUP ;; 6~) KEY=PGDN ;; Z) KEY=SHIFT_TAB ;;
                        # SGR mouse: <button;col;row then M (press) or m (release). Buttons
                        # 64 and 65 are the wheel; the other values add modifier bits.
                        '<64;'*M | '<68;'*M | '<72;'*M) KEY=WHEELUP ;;
                        '<65;'*M | '<69;'*M | '<73;'*M) KEY=WHEELDOWN ;;
                        '<'*) KEY=IGNORE ;;
                        *) KEY=UNKNOWN ;;
                    esac
                else
                    KEY=ESC
                fi
            else
                KEY=ESC
            fi
            ;;
        *) KEY=$k ;;
    esac
}

# True for events that are not answers: waiting loops repaint and keep waiting.
input_is_passive() {
    case $KEY in
        RESIZE | IGNORE | WHEELUP | WHEELDOWN) return 0 ;;
    esac
    return 1
}

# input_key_label KEYNAME -> KN : label for footers and help ("ENTER" -> "Enter").
input_key_label() {
    case $1 in
        ENTER) KN=Enter ;; ESC) KN=Esc ;; TAB) KN=Tab ;; SPACE) KN=Space ;; COMMA) KN="," ;;
        UP) KN="↑" ;; DOWN) KN="↓" ;; LEFT) KN="←" ;; RIGHT) KN="→" ;; BACKSPACE) KN=Bksp ;;
        CTRL_D) KN="^D" ;; CTRL_U) KN="^U" ;;
        *) KN=$1 ;;
    esac
}
