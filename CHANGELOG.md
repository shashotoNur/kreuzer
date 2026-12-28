# Changelog

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0]

### Added
- Screenshots, a website (`site/`) deployed with GitHub Pages, and `tools/demo.sh` to fill a throwaway directory with demo data.
- AUR install instructions and the meaning of the name in the README.

### Changed
- Code cleanup: four-space indentation, grouped functions, shorter comments and unused code removed.

### Fixed
- The quota chart heading read "Quota cli_usage" instead of "Quota usage".
- `tx list` ran the `date` command to set its default sort key.
- The chart smoke test failed with `TERM=linux`.

## [0.9.0]

### Changed

- Faster reloads: one-pass budget history, incremental wallet balances, search that loads only the ancestors of matches (and no longer fails with tens of thousands of matches), cached row rendering, a rollover that reads only the months it needs, and much faster loading of large and empty searches.

## [0.8.0]

### Added
- Scheduled transactions: rules every N days, weeks or months (N a whole number, 1/2 or 1/4), with reminders before the date, confirm, skip and postpone, a Scheduled screen, a start-up popup, an "Upcoming" block on the dashboard, `kreuzer schedule` and `kreuzer due`.
- Future view on Wallets with projected balances.
- Optional rollover of a month's leftover or overspend over 1 to 12 months, for the budget and for category quotas.
- A persistent two-column calculator (`=`) with a live result and `ans`.

## [0.7.0]

### Added
- Optional encryption at rest with gocryptfs: offered at the first start, `kreuzer encrypt` for existing data, `kreuzer decrypt` to go back to plaintext for good, and `kreuzer passwd`.
- `--passfile` and `KREUZER_PASSFILE` for non-interactive use of encrypted data.

## [0.6.0]

### Added
- Undo and redo of data changes (`u`, `U`, `kreuzer undo`, `kreuzer redo`): adds and edits of transactions, transfers, categories, wallets, quotas and the budget, and manual reordering. Removals ask first, stale steps are skipped. The last 50 steps are kept across sessions.

## [0.5.0]

### Added
- Sub-entries in the interface: collapsible tree in Transactions, Daily and Search (`o`, `O`), add a sub-entry with `A`, and a Parent field in the edit form to move an entry or detach it.
- The form shows how much is left in the parent while you type.
- Search lists matching sub-entries under their dimmed parents.

### Changed
- Sub-entries never count toward charts, balances, quotas or the budget (as in 0.4.0), now also in the transaction lists.

## [0.4.0]

### Added
- Command line for transactions, categories, wallets, budget and trash, with table, TSV and JSON output (`docs/cli.md`).
- Sub-entries: an entry can have children that add up to at most its amount (CLI for now). Deleting a parent trashes its children, restoring a child restores its ancestors.
- `kreuzer verify`, a read-only consistency check of the data files.
- Completions for bash, zsh and fish, including category and wallet names.
- Export has `id` and `parent_id` columns.

### Changed
- Data format 2 (a `parent_id` column). The first start converts existing data and writes a backup tarball next to the data directory. Older versions cannot read format 2.

## [0.3.0]

### Added
- Segmented date and time inputs, a calendar popup, and a clearable time field. Dates can no longer be invalid.
- New entries open with today's date (the viewed day on the Daily screen) and the current time.
- Undo and redo for typing in text fields (`Ctrl-Z`, `Ctrl-Y`) and for accepted fields in forms (`u`, `U`).
- Mouse wheel navigation in forms and pickers.

### Fixed
- The line editor misplaced the cursor next to wide characters.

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
