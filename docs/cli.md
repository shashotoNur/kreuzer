# Command line

`kreuzer NOUN VERB [options]` changes data without the interface. Exit status: 0 ok, 1 failure, 2 usage error.

Reading verbs (`list`, `show`) work while the interface is open. Writing verbs need the same lock as the interface and fail while it runs.

| Noun | Verbs |
|---|---|
| `tx` | `add`, `transfer`, `list`, `show ID`, `edit ID`, `delete ID` |
| `category` | `list`, `add NAME`, `rename REF NEW`, `set-quota REF AMOUNT`, `delete REF` |
| `wallet` | `list`, `add NAME`, `edit REF`, `delete REF` |
| `budget` | `show`, `set AMOUNT`, `rollover MONTH MONTHS [--category X]` |
| `trash` | `list`, `restore ID`, `purge ID`, `empty` |
| `schedule` | `add`, `list`, `edit ID`, `delete ID`, `confirm ID`, `skip ID`, `postpone ID DATE` |
| `due` | `list` |

Options, anywhere on the line: `-a/--amount`, `-c/--category`, `-w/--wallet`, `-d/--date` (DD/MM/YYYY, DD/MM, YYYY-MM-DD, `today`), `-t/--time` (HH:MM, `now`, `none`), `-n/--note`, `-p/--parent` (id or `none`), `-m/--month`, `-f/--format` (table, tsv or json), `-y/--yes`, `-i/--income`, `-e/--expense`, `--children`, `--since`, `--until`, `--min`, `--max`, `--text`, `--from-wallet`, `--to-wallet`, `--fee`, `--name`, `--open`, `--open-date`, `--lower`, `--upper`. Use `--lower=-5` or `--` for values that start with a dash.

A category or wallet is given by id or exact name. Destructive actions and changes to an existing quota or budget ask for confirmation, or need `--yes` when there is no terminal.

## Budget rollover

Rollover spreads one month's leftover or overspend over the next 1 to 12 months (`0` removes the decision). Budgets never go below one cent. Only past months and the current one can be rolled over.

## Sub-entries

`tx add -p ID` adds a sub-entry. It has the kind, date and wallet of its parent. The sub-entries of an entry add up to at most its amount. Only top-level entries count toward balances, totals, quotas and the budget. Deleting an entry moves its sub-entries to the trash with it. Restoring a sub-entry restores its ancestors too.

## Scheduled transactions

`schedule add -e|-i -a AMOUNT -c CATEGORY -w WALLET --every N --unit day|week|month [--start DATE] [--end DATE] [--lead DAYS] [-n NOTE]` creates a rule. `--every` is a whole number, `1/2` or `1/4` (not for days). `--lead` is how many days before the date it shows up as due (default 1).

`schedule edit ID` changes a rule. Give at least one of `--amount`, `--category`, `--wallet`, `--note`, `--unit`, `--every`, `--start`, `--end` (a date or `none`) or `--lead`. Income or expense cannot be changed.

`schedule delete ID` moves a rule to the trash, from where it can be restored. It asks for confirmation, or needs `--yes` when there is no terminal.

`due` lists occurrences whose lead window has started, including overdue ones. `schedule list` shows each rule's next occurrence.

`schedule confirm ID [--amount A] [--date D]` books the next occurrence on its scheduled date, even when that is in the future. `skip ID` moves on without booking. `postpone ID DATE` moves only that occurrence. All three act on the first pending occurrence. Nothing is ever booked automatically.

Weeks use `start + floor(7 * n * k)` days, whole months are calendar months clamped to the month end, and a fractional month is 30 days times the fraction. Changing the unit, interval or start restarts the schedule at its first occurrence on or after today.

In the interface, `9` opens the Scheduled screen. At start-up, due items are offered in a popup. Confirming opens the normal entry form, prefilled and dated on the scheduled date. On Wallets, `f` shows projected balances.

## JSON

`--format json` prints an array of objects (or one object for `budget show`). Amounts, ids and bounds are numbers, dates are ISO (`2026-11-03`), and missing values are `null`. `tx show` has no JSON form.

## Completion

`kreuzer completion bash|zsh|fish` prints a completion script. `make install` installs them to the standard locations. For a manual setup: `kreuzer completion bash > ~/.local/share/bash-completion/completions/kreuzer`, `kreuzer completion zsh > ~/.zfunc/_kreuzer` (with `~/.zfunc` in `fpath`), or `kreuzer completion fish > ~/.config/fish/completions/kreuzer.fish`. Names are completed from your data: categories, wallets, trash ids, and the transaction ids of the current month.

## Undo and redo

`kreuzer undo` and `kreuzer redo` revert or repeat the last recorded change, from the interface or the command line alike (the same journal, the last 50 steps). Adds and edits of transactions, transfers, categories (add, rename), wallets, quotas, the budget and manual reordering are recorded. Deleting and restoring are not: restore from the trash. A step that would remove something asks first (`--yes` skips the question). A step whose records changed since is skipped with a message. Both commands need the same lock as the interface.