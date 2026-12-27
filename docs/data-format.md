# Data format

All files are UTF-8, tab-separated, one record per line, under the data directory (default `~/Documents/kreuzer`). Amounts are integer cents. Dates are `YYYY-MM-DD`. A field with no value is `-`, never empty. Tabs and newlines in notes are replaced by spaces on save.

```text
~/Documents/kreuzer/
├── 2026-11.tsv        one file per month of transactions
├── meta/
│   ├── categories.tsv
│   ├── calc.tsv
│   ├── wallets.tsv
│   ├── quotas.tsv
│   ├── budget.tsv
│   ├── rollover.tsv
│   ├── schedule.tsv
│   ├── trash.tsv
│   ├── seq            last id handed out
│   ├── version        data format number
│   ├── undo.log       undo journal
│   └── undo.top       number of applied undo steps
└── .lock              held while the app runs
```

## Month file `YYYY-MM.tsv`

| Column | Content |
|---|---|
| 1 | id |
| 2 | date |
| 3 | time `HH:MM` or `-` |
| 4 | kind: `I` income, `E` expense, `TO` transfer out, `TI` transfer in |
| 5 | amount in cents, always positive |
| 6 | category id, `-` for transfer legs |
| 7 | wallet id |
| 8 | transfer id, `-` when not part of a transfer |
| 9 | note, `-` when empty |
| 10 | parent id, `-` for top-level entries |

**Sub-entries:** `parent_id` names another row in the same file. A child has the same kind (`I` or `E`), date and wallet as its parent, and the children of a row sum to at most its amount. Children are not counted in balances, totals, quotas or the budget.

A transfer is a `TO` row, a `TI` row, and optionally an `E` row for the fee (in the `Transfer fees` category). All share the transfer id in column 8. Transfers never count as income or expense.

## Format version

`meta/version` holds the format number (currently 2). A directory without the file is format 1, from releases before 0.4.0, and is converted on the next start after writing a backup tarball next to the data directory. Data from a newer format is refused. `kreuzer verify` checks the files for consistency without changing them.

## `meta/categories.tsv`

`id`, `kind` (`I` or `E`), `name`, `sort_order`. The kind never changes after creation.

## `meta/wallets.tsv`

`id`, `name`, `opening_cents`, `opening_date`, `lower`, `upper`, `sort_order`. `lower` and `upper` are cents or `-`. A wallet balance is its opening balance plus all its movements on or after the opening date, across all month files. It is computed on demand and never stored.

## `meta/quotas.tsv` and `meta/budget.tsv`

- Quotas: `effective_month`, `category_id`, `cents`.
- Budget: `effective_month`, `cents`.

Both are "effective from" records. The value for a month is the latest record at or before it, so changing a value never rewrites earlier months.

## `meta/rollover.tsv`

- Rollover: `month`, `target`, `months`.
- `target` is `T` for the overall budget or a category id.
- `months` is the number of months over which the leftover or overspend is spread. `0` removes the decision.

Installments are computed from the data files and never stored.

## `meta/schedule.tsv`

Scheduled transaction rules are stored as tab-separated records with these columns:

| Column | Content |
|---|---|
| 1 | id |
| 2 | kind: `I` income or `E` expense |
| 3 | amount in cents, always positive |
| 4 | category id |
| 5 | wallet id |
| 6 | note, `-` when empty |
| 7 | unit: `day`, `week` or `month` |
| 8 | interval: whole number `N`, `1/2` or `1/4` |
| 9 | start date (ISO) |
| 10 | end date (ISO), or `-` for no end |
| 11 | lead days |
| 12 | `k`, the number of the next occurrence |
| 13 | postponed date for that occurrence (ISO), or `-` |

**Occurrences:** Occurrence `k` is computed from the start date and `k`, never from the previous occurrence. Only the position (`k`) and the postponed date are stored. This prevents month-end clamping from causing schedule drift.

Day intervals use day arithmetic. Week intervals use `start + floor(7 * n * k)` days. Whole-month intervals use calendar months, clamped to the last day of the target month. Fractional-month intervals use 30 days multiplied by the fraction.

A postponed date replaces the regular date of the current occurrence only. Advancing, skipping or confirming an occurrence increments `k` and clears its postponed date.

## `meta/calc.tsv`

Persistent calculator entries are stored as tab-separated records with these columns:

| Column | Content |
|---|---|
| 1 | side: `L` (left) or `R` (right) |
| 2 | note, `-` when empty |
| 3 | expression |
| 4 | result |

The last 200 entries are retained. This file is not part of undo or `verify`.

## `meta/trash.tsv`

`trash_id`, `deleted_at` (epoch seconds), `kind` (`T` transaction, `C` category, `W` wallet, `S` schedule), `source_file` (the month file for `T`, otherwise `-`), then the original record verbatim. Transaction records have 10 columns since format 2. Restoring copies the record back with its original id. All rows of a transfer are trashed and restored together.

## Undo journal

`meta/undo.log` stores the undo journal, one operation per line, using the tab-separated format:

```text
id    timestamp    command    before    after
```

- `id`: sequential journal entry id.
- `timestamp`: operation timestamp (epoch seconds).
- `command`: description of the command that made the change.
- `before`: snapshot of the affected data before the operation.
- `after`: snapshot of the affected data after the operation.

`meta/undo.top` contains the number of currently applied steps. Undo decreases this number; redo increases it. A new data change after an undo discards the redo branch. The journal keeps the most recent 50 steps.

`meta/.snap` is a temporary snapshot used while recording or applying an operation. It is removed after the operation completes successfully.

## Names are resolved at read time

Month files store ids only. Category and wallet names are looked up when displaying or exporting, so renames apply to old entries, and an id missing from the tables shows as `DELETED`.