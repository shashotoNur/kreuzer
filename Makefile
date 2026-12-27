# kreuzer - check, test, build, install

NAME    := kreuzer
VERSION := $(shell sed -n 's/^VERSION="\(.*\)"$$/\1/p' lib/$(NAME)/main.sh)
PREFIX  ?= /usr/local
DESTDIR ?=
BINDIR  := $(DESTDIR)$(PREFIX)/bin
LIBDIR  := $(DESTDIR)$(PREFIX)/lib/$(NAME)
MANDIR  := $(DESTDIR)$(PREFIX)/share/man/man1
DOCDIR  := $(DESTDIR)$(PREFIX)/share/doc/$(NAME)
SOURCES := bin/$(NAME) $(shell find lib tools -name '*.sh' | sort)
BASHCOMP := $(DESTDIR)$(PREFIX)/share/bash-completion/completions
ZSHCOMP  := $(DESTDIR)$(PREFIX)/share/zsh/site-functions
FISHCOMP := $(DESTDIR)$(PREFIX)/share/fish/vendor_completions.d

SHELL := bash
# Recipes start with '>' instead of a tab: editors and copy-paste silently turn
# tabs into spaces, which breaks make with a confusing error.
.RECIPEPREFIX := >

.PHONY: check test dist man install uninstall clean bench

check:
> @for f in $(SOURCES) tests/*.sh; do bash -n "$$f" || exit 1; done; echo "syntax ok: $(words $(SOURCES)) files"
> @if command -v shellcheck >/dev/null; then shellcheck -x -S warning $(SOURCES) tests/*.sh; else echo "shellcheck not found, skipped"; fi

test:
> @if command -v bats >/dev/null; then bats tests/bats; \
>  else echo "bats not found, running smoke tests only"; \
>  for t in tests/smoke_*.sh; do bash "$$t" >/dev/null || { echo "FAILED: $$t"; exit 1; }; echo "ok $$t"; done; fi

# One standalone script, for sharing or copying onto a machine without the tree.
dist:
> bash tools/dist.sh dist/$(NAME)
> @echo "built dist/$(NAME) ($(VERSION))"

# The generated page is committed, so building a package needs no pandoc.
man: man/$(NAME).1

man/$(NAME).1: man/$(NAME).1.md lib/$(NAME)/main.sh
> @command -v pandoc >/dev/null || { echo "pandoc not found: sudo pacman -S pandoc"; exit 1; }
> pandoc -s -t man -M footer="$(NAME) $(VERSION)" man/$(NAME).1.md -o $@

install:
> install -Dm755 bin/$(NAME) "$(BINDIR)/$(NAME)"
> cd lib/$(NAME) && find . -name '*.sh' -exec install -Dm644 {} "$(LIBDIR)/{}" \;
> if [ -f man/$(NAME).1 ]; then install -Dm644 man/$(NAME).1 "$(MANDIR)/$(NAME).1"; fi
> for f in README.md docs/architecture.md docs/data-format.md docs/keybindings.md docs/cli.md docs/encryption.md; do install -Dm644 "$$f" "$(DOCDIR)/$${f##*/}"; done
> install -d "$(BASHCOMP)" "$(ZSHCOMP)" "$(FISHCOMP)"
> bin/$(NAME) completion bash > "$(BASHCOMP)/$(NAME)"
> bin/$(NAME) completion zsh > "$(ZSHCOMP)/_$(NAME)"
> bin/$(NAME) completion fish > "$(FISHCOMP)/$(NAME).fish"
> chmod 644 "$(BASHCOMP)/$(NAME)" "$(ZSHCOMP)/_$(NAME)" "$(FISHCOMP)/$(NAME).fish"

uninstall:
> rm -f "$(BINDIR)/$(NAME)" "$(MANDIR)/$(NAME).1" "$(BASHCOMP)/$(NAME)" "$(ZSHCOMP)/_$(NAME)" "$(FISHCOMP)/$(NAME).fish"
> rm -rf "$(LIBDIR)" "$(DOCDIR)"

clean:
> rm -rf dist

bench:
> bash tools/bench.sh run
