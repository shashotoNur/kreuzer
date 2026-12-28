# <img src="site/favicon.svg" alt="" width="32" height="32"> kreuzer

A terminal tracker for income, expenses and budgets. Full-screen, keyboard driven, written in bash. Data is plain tab-separated files, one per month, so it stays readable and easy to back up.

![Dashboard with income, expense and budget charts](docs/screenshots/dashboard.png)

The name comes from the [Kreuzer](https://en.wikipedia.org/wiki/Kreuzer) (German, roughly "KROY-tser"), a small coin once used in southern Germany, Austria and Switzerland. It was named after the cross (*Kreuz*) stamped on it.

## Screenshots

All figures are made-up demo data. Run `tools/demo.sh` to try it yourself.

### Transactions

![Transactions of one month beside the charts](docs/screenshots/transactions.png)

### Categories

![Categories with monthly quotas](docs/screenshots/categories.png)

### Wallets

![Wallet balances, bounds and history](docs/screenshots/wallets.png)

### Budget

![Monthly budget history](docs/screenshots/budget.png)

### Scheduled

![Upcoming scheduled transactions](docs/screenshots/scheduled.png)

## Features

- Income and expense categories, with an optional monthly quota per expense category.
- A monthly budget that every expense counts toward. Quotas may add up to more than the budget; you get a warning, never a block.
- Several wallets with transfers between them, optional transfer fees, and lower and upper bounds that trigger warnings or a congratulation.
- Pie charts for income and expenses per month and per day, quota and budget bars, and wallet sparklines. Entry forms show live previews.
- Trash for everything you remove, with restore and permanent delete. Orphaned transactions show `DELETED` until their category or wallet is restored.
- Search across all months, sortable lists, manual reordering, configurable key bindings.
- Persistent two-column calculator (`=`).
- Scheduled transactions with reminders, rollover of budget results.
- Command line for every record type, with table, TSV and JSON output, and shell completions.
- Optional encryption at rest (gocryptfs)

## Requirements

bash 4.4 or newer, GNU awk, and coreutils, util-linux (`flock`), findutils, grep and tar. A UTF-8 terminal with truecolor and at least 20x8 characters. Run `kreuzer --check` to verify.

gocryptfs and fuse3 are optional, needed only for encryption.

On Arch and its derivatives: `sudo pacman -S gawk coreutils util-linux findutils grep tar`.

## Install

On Arch and its derivatives, kreuzer is on the [AUR](https://aur.archlinux.org/packages/kreuzer). Use an AUR helper:

```bash
yay -S kreuzer               # or: paru -S kreuzer
```

Or build the package by hand:

```bash
git clone https://aur.archlinux.org/kreuzer.git
cd kreuzer
makepkg -si
```

From a checkout:

```bash
ln -sf "$PWD/bin/kreuzer" ~/.local/bin/kreuzer
```

System-wide:

```bash
sudo make install            # PREFIX=/usr/local by default
```

As one file, with no library directory:

```bash
make dist && install -Dm755 dist/kreuzer ~/.local/bin/kreuzer
```

## Usage

```text
kreuzer                         start the interface
kreuzer export [YYYY-MM]        print a month as CSV
kreuzer backup                  write a .tar.gz of the data directory
kreuzer verify                  check the data files for consistency
kreuzer undo|redo               revert or repeat the last data change
kreuzer due                     list scheduled transactions that are due
kreuzer schedule ...            manage scheduled transactions (docs/cli.md)
kreuzer --dump-keys             print the active key bindings
kreuzer --check                 check dependencies and show paths
kreuzer tx|category|wallet|budget|trash ...
                                change data without the interface (docs/cli.md)
kreuzer completion bash|zsh|fish
kreuzer encrypt|decrypt|passwd
```

Press `?` inside the app for the key list. The screens are numbered 1 to 9 (dashboard, transactions, daily, categories, wallets, budget, search, trash, scheduled). `i`, `x` and `t` add an income, expense or transfer from anywhere. See [docs/keybindings.md](docs/keybindings.md).

## Files

- Config: `~/.config/kreuzer/kreuzer.conf` (settings and key bindings).
- Data: `~/Documents/kreuzer/` (change with `data_dir` in the config). Format: [docs/data-format.md](docs/data-format.md).

The first start asks for your currency and creates a first wallet and starter categories.

## Documentation

- [docs/architecture.md](docs/architecture.md): layers, conventions, how to add a screen.
- [docs/cli.md](docs/cli.md): command line.
- [docs/encryption.md](docs/encryption.md): encryption at rest.
- [docs/data-format.md](docs/data-format.md): file layouts.
- [docs/keybindings.md](docs/keybindings.md): default keys.
- [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).
- `man kreuzer` after `make install`.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
