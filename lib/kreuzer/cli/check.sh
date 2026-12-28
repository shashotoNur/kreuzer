# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cli/check.sh - environment report for bug reports and first installs
#
# Depends on : core/deps.sh, config/config.sh, data/store.sh
# Provides   : cli_check

# Reports what the display layer decided, because a wrong guess there is hard
# to diagnose from a screenshot.
cli_check() {
    local mode=unicode colors
    deps_check
    config_apply
    store_set_paths
    theme_apply
    ((ASCII)) && mode=ascii
    colors=$COLORMODE
    ((NOCOL)) && colors=none
    echo "$APP $VERSION, bash $BASH_VERSION"
    echo "config:  $CONF_FILE"
    echo "data:    $DATA"
    if crypt_enabled; then echo "encryption: on ($CIPHER)"; else echo "encryption: off"; fi
    command -v gocryptfs >/dev/null && echo "gocryptfs: found" || echo "gocryptfs: not installed (needed only for encryption)"
    echo "display: $mode, colors: $colors"
    [[ $(locale charmap 2>/dev/null) == UTF-8 ]] || echo "note: locale is not UTF-8, so ascii=auto uses the ASCII display"
    echo "all required tools found"
}
