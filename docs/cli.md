# Command line

`kreuzer NOUN VERB [options]` changes data without the interface. Exit status: 0 ok, 1 failure, 2 usage error.
Reading verbs (`list`, `show`) work while the interface is open. Writing verbs need the same lock as the interface and fail while it runs.

| Noun | Verbs |
|---|---|
| `tx` | `add`, `transfer`, `list`, `show ID`, `edit ID`, `delete ID` |
| `category` | `list`, `add NAME`, `rename REF NEW`, `set-quota REF AMOUNT`, `delete REF` |
| `wallet` | `list`, `add NAME`, `edit REF`, `delete REF` |
| `budget` | `show`, `set AMOUNT` |
| `trash` | `list`, `restore ID`, `purge ID`, `empty` |
| `budget` | `show`, `set AMOUNT`, `rollover MONTH MONTHS [--category X]` |

Options, anywhere on the line: `-a/--amount`, `-c/--category`, `-w/--wallet`, `-d/--date` (DD/MM/YYYY, DD/MM, YYYY-MM-DD, `today`), `-t/--time` (HH:MM, `now`, `none`), `-n/--note`, `-p/--parent` (id or `none`), `-m/--month`, `-f/--format` (table, tsv or json), `-y/--yes`, `-i/--income`, `-e/--expense`, `--children`, `--since`, `--until`, `--min`, `--max`, `--text`, `--from-wallet`, `--to-wallet`, `--fee`, `--name`, `--open`, `--open-date`, `--lower`, `--upper`. Use `--lower=-5` or `--` for values that start with a dash.

A category or wallet is given by id or exact name. Destructive actions and changes to an existing quota or budget ask for confirmation, or need `--yes` when there is no terminal.

## Budget rollover

Rollover spreads one month's leftover or overspend over the next 1 to 12 months (`0` removes the decision). Budgets never go below one cent. Only past months and the current one can be rolled over.

## Sub-entries

`tx add -p ID` adds a sub-entry. It has the kind, date and wallet of its parent. The sub-entries of an entry add up to at most its amount. Only top-level entries count toward balances, totals, quotas and the budget. Deleting an entry moves its sub-entries to the trash with it. Restoring a sub-entry restores its ancestors too.

## JSON

`--format json` prints an array of objects (or one object for `budget show`). Amounts, ids and bounds are numbers, dates are ISO (`2026-11-03`), and missing values are `null`. `tx show` has no JSON form.

## Completion

`kreuzer completion bash|zsh|fish` prints a completion script. `make install` installs them to the standard locations. For a manual setup: `kreuzer completion bash > ~/.local/share/bash-completion/completions/kreuzer`, `kreuzer completion zsh > ~/.zfunc/_kreuzer` (with `~/.zfunc` in `fpath`), or `kreuzer completion fish > ~/.config/fish/completions/kreuzer.fish`. Names are completed from your data: categories, wallets, trash ids, and the transaction ids of the current month.

## Undo and redo

`kreuzer undo` and `kreuzer redo` revert or repeat the last recorded change, from the interface or the command line alike (the same journal, the last 50 steps). Adds and edits of transactions, transfers, categories (add, rename), wallets, quotas, the budget and manual reordering are recorded. Deleting and restoring are not: restore from the trash. A step that would remove something asks first (`--yes` skips the question). A step whose records changed since is skipped with a message. Both commands need the same lock as the interface.