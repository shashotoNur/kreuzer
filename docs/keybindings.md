# Key bindings

These are the defaults. Change them in the `[keys]` section of `~/.config/kreuzer/kreuzer.conf`: one line per action, `action=key1,key2`. Special names: `ENTER ESC TAB UP DOWN LEFT RIGHT SPACE COMMA BACKSPACE`. Startup fails with a clear message if two actions share a key. `kreuzer --dump-keys` prints the bindings in effect and is the authority if this page is out of date.

| Action | Default | Effect |
|---|---|---|
| `up` | `k`, Up | move up |
| `down` | `j`, Down | move down |
| `top` | `g` | first item |
| `bottom` | `G` | last item |
| `page_up` | `Ctrl-U` | half a page up |
| `page_down` | `Ctrl-D` | half a page down |
| `select` | Enter | open or edit |
| `back` | Esc | return to the dashboard |
| `next_screen` | Tab | next screen |
| `goto_dashboard` | `1` | Dashboard |
| `goto_transactions` | `2` | Transactions |
| `goto_daily` | `3` | Daily |
| `goto_categories` | `4` | Categories |
| `goto_wallets` | `5` | Wallets |
| `goto_budget` | `6` | Budget |
| `goto_search` | `7` | Search |
| `goto_trash` | `8` | Trash |
| `calc` | `=` | open the calculator |
| `prev_month` | `[` | previous month |
| `next_month` | `]` | next month |
| `prev_day` | `h`, Left | previous day (previous month outside Daily) |
| `next_day` | `l`, Right | next day (next month outside Daily) |
| `add` | `a` | add an item for the current screen |
| `add_income` | `i` | quick income |
| `add_expense` | `x` | quick expense |
| `add_transfer` | `t` | quick transfer |
| `add_child` | `A` | add a sub-entry under the selected entry |
| `toggle_node` | `o` | expand or collapse the selected entry |
| `toggle_all` | `O` | expand or collapse all |
| `edit` | `e` | edit the selected item |
| `rollover` | `R` | roll over the selected month (Budget screen) or the selected category for the viewed month (Categories screen) |
| `delete` | `d` | move the selected item to the trash |
| `move_up` | `K` | move item up (manual order only) |
| `move_down` | `J` | move item down (manual order only) |
| `sort` | `s` | next sort key |
| `sort_reverse` | `S` | reverse the sort |
| `search` | `/` | search all months |
| `restore` | `r` | restore (Trash) |
| `undo` | `u` | undo the last data change |
| `redo` | `U` | redo the last undone data change |
| `goto_scheduled` | `9` | Scheduled |
| `sched_confirm` | `c` | confirm the selected scheduled item |
| `sched_skip` | `n` | skip the selected scheduled item |
| `sched_postpone` | `p` | postpone the selected scheduled item |
| `horizon` | `f` | Wallets: cycle the future view |
| `purge` | `D` | delete forever (Trash) |
| `empty_trash` | `E` | empty the trash |
| `toggle_viz` | `v` | show or hide the charts |
| `settings` | `C` | settings |
| `help` | `?` | key help |
| `quit` | `q` | quit |

`u` and `U` work on every screen. Undo and redo ask first when they would remove something. Inside a form, `u` and `U` step through field changes instead, as before, and are not affected by rebinding.

Fixed keys that cannot be rebound: Page Up, Page Down, Home and End scroll lists. The mouse wheel moves the selection by three rows. In the full-screen chart view, the movement keys, Page Up and Down, Home, End and the wheel scroll the charts. In the help, Up, Down and the wheel scroll. In forms, Tab and Shift-Tab move between fields, Enter edits or chooses, and Esc cancels. In text fields: Left, Right, Home, End, Backspace, Delete, `Ctrl-A`, `Ctrl-E`, `Ctrl-K` and `Ctrl-U` work as usual.

## Forms and inputs

In forms, `u` undoes and `U` redoes accepted field changes.

In an edit form, the **Parent** field moves the entry under another entry of the same month or detaches it. A sub-entry's date and wallet follow its parent.

- **Text fields:** `Ctrl-Z` undoes and `Ctrl-Y` redoes typing.
- **Date fields:** Left/Right moves between date segments; Up/Down changes the selected segment; digits enter values; `t` selects today; `c` opens the calendar.
- **Time fields:** Left/Right moves between time segments; Up/Down changes the selected segment; digits enter values; `n` selects the current time; `c` or Delete clears the field.
- **Calendar:** Arrow keys navigate dates; PgUp/PgDn changes the month; `t` selects today; Enter confirms; Esc cancels.
- **Mouse wheel:** Moves between form fields and picker items.

Search syntax: free words match category, wallet and note. `from:DD/MM/YYYY`, `to:DD/MM/YYYY`, `min:12.50` and `max:99` filter. A word wrapped in slashes, such as `/rent|food/`, is a regular expression.

## Calculator

`=` opens it over any list screen. Type a note (optional) and an expression: numbers, `+ - * / ^`, parentheses, unary minus, postfix `%` (`50%` is 0.5) and `ans`, the result of the most recent entry. The result shows live. Left sends the calculation to the left column, Right to the right one, Enter to the active column. Tab switches between the note and the expression, Up and Down copy older entries of the active column back into the fields, Shift-Tab switches the active column, Ctrl-X deletes the selected entry, Esc closes. Move the cursor in a field with Home, End, Ctrl-A and Ctrl-E. Entries are stored in `meta/calc.tsv` (the last 200). Results are rounded to two decimals; arithmetic is binary floating point.