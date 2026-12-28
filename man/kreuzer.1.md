---
title: KREUZER
section: 1
header: User Commands
footer: kreuzer 1.0.0
---

# NAME

kreuzer - income, expense and budget tracker for the terminal

# SYNOPSIS

**kreuzer** [*command*]

# DESCRIPTION

**kreuzer** is a full-screen terminal application for recording income and expenses across several wallets, tracking category quotas and a monthly budget, and visualising them with charts. Data is stored as plain tab-separated files, one per month.

Without a command it starts the interactive interface. Press **?** inside it for the key list.

# COMMANDS

**export** [*YYYY-MM*]
:   Print a month as CSV on standard output. Defaults to the current month. Expenses and outgoing transfers are negative.

**backup**
:   Write a timestamped `.tar.gz` of the data directory next to it and print its path.

**undo**, **redo**
:   Revert or repeat the last recorded data change. See /usr/share/doc/kreuzer/cli.md.

**verify**
:   Check the data files for consistency (ids, amounts, transfers, sub-entry rules) without changing them. Exit status 1 when a problem is found.

**tx**, **category**, **wallet**, **budget**, **trash** *verb* [*options*]
:   Manage data from the command line. See /usr/share/doc/kreuzer/cli.md.

**schedule** *verb* [*options*]
:   Manage scheduled transactions. See /usr/share/doc/kreuzer/cli.md.

**due** [**list**]
:   List scheduled transactions that are due or coming up.

**completion** *shell*
:   Print the completion script for **bash**, **zsh** or **fish**.

**encrypt**, **decrypt**, **passwd**
:   Turn encryption of the data on or off, or change the passphrase. See /usr/share/doc/kreuzer/encryption.md.

**\--passfile** *file*
:   Read the encryption passphrase from a file (mode 600), for use without a terminal.

**\--dump-keys**
:   Print the key bindings in effect, in configuration file syntax.

**\--check**
:   Verify required tools and show the configuration and data paths.

**-V**, **\--version**
:   Print the version.

**-h**, **\--help**
:   Print a short usage text.

# FILES

*~/.config/kreuzer/kreuzer.conf*
:   Settings (`[general]`) and key bindings (`[keys]`). Created on first run. `$XDG_CONFIG_HOME` is honoured.

*~/Documents/kreuzer/*
:   Data directory, changeable with `data_dir` in the configuration. Holds one `YYYY-MM.tsv` file per month, a `meta/` directory, and a lock file.

# ENVIRONMENT

**NO_COLOR**
:   When set and non-empty, colours are disabled and chart slices use distinct glyphs.

**XDG_CONFIG_HOME**
:   Base directory for the configuration file.

**KREUZER_PASSFILE**
:   File with the encryption passphrase, like **\-\-passfile**.

**COLORTERM**
:   With `colors=auto`, truecolor is used when this is `truecolor` or `24bit`.

**XDG_RUNTIME_DIR**
:   Base directory for the mount point of encrypted data. Falls back to */tmp/kreuzer-UID*.

**KREUZER_LIBDIR**
:   Override the library directory (development and tests).

# CONFIGURATION

The `[general]` section accepts `data_dir`, `cipher_dir`, `encrypted` (`off` or `on`), `currency`, `currency_pos` (`prefix` or `suffix`), `thousands`, `decimal`, `pie_aspect` (terminal cell height divided by width, usually 2.0), `auto_purge_days` (0 disables), `ascii`, `colors` and `mouse`. The `[keys]` section maps each action to one or more comma-separated keys. Two actions bound to the same key are rejected at startup.

**encrypted**
:   `off` (default) or `on`. Enables or disables data encryption.

**cipher_dir**
:   Directory used to store encryption keys and cipher-related files.

**ascii**
:   `auto` (default), `on` or `off`. In `auto` mode the interface falls back to plain ASCII characters when the locale is not UTF-8 or `TERM` is `linux`.

**colors**
:   `auto` (default), `truecolor` or `256`. In `auto` mode truecolor is used only when `COLORTERM` is `truecolor` or `24bit`, otherwise the 256-colour palette. `NO_COLOR` overrides both.

**mouse**
:   `on` (default) or `off`. When on, the wheel scrolls lists, and the terminal's own text selection needs Shift held.

# EXIT STATUS

**0** on success, **1** on an error such as a missing dependency, an invalid configuration, or a data directory already in use by another instance.

# REQUIREMENTS

bash 4.4 or newer, GNU awk, coreutils, util-linux, findutils, grep and tar. A terminal of at least 20 columns by 8 rows. The layout adapts to the width; UTF-8 and truecolor are recommended.

# SEE ALSO

The documentation in */usr/share/doc/kreuzer* (architecture, command line, data format, encryption and key bindings).