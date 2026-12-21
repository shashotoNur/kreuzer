# Changelog

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0]

### Added
- Responsive layout with width breakpoints, a tab bar, and two-line cards on narrow terminals.
- Vertical scrolling for forms, the full-screen chart view, the help and the alerts popup, with scroll markers.
- Resize handling in every popup, prompt and form, with a one-second size check as a fallback for lost `SIGWINCH`.
- Mouse wheel scrolling (`mouse` setting) and `Ctrl-D`/`Ctrl-U` half-page keys.

### Changed
- The minimum terminal size is now 20 columns by 8 rows.

## [0.1.1]

### Added
- `ascii` (`auto`, `on`, `off`) and `colors` (`auto`, `truecolor`, `256`) settings, with automatic fallback for non-UTF-8 locales, the Linux console and terminals without truecolor.
- Config, key, display-width, theme and terminal (tmux) tests, and a GitHub Actions workflow.

### Fixed
- Columns misaligned with CJK text and emoji.
- Month and day names followed the system locale and mixed languages.
- Settings in the config file were ignored (the `config_load` section variable).

## [0.1.0]

First release.

### Added
- Full-screen terminal interface with eight screens: dashboard, transactions, daily, categories, wallets, budget, search and trash.
- Income and expense categories with optional monthly quotas, and a monthly budget, with warnings that never block entry.
- Multiple wallets, transfers with optional fees, and lower and upper bound alerts.
- Pie charts per month and per day, quota and budget bars, wallet sparklines, and live previews in entry forms.
- Trash with restore and permanent delete.
- Search across all months, sorting, manual reordering, configurable key bindings.
- `export`, `backup`, `--check` and `--dump-keys` commands.
- Modular source tree, single-file build (`make dist`), man page and test suite.
