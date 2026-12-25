# Makefile for gh-sync

PKG         := gh-sync
SCRIPT      := gh-sync.zsh
TARGET_NAME ?= $(PKG)

PREFIX      ?= /usr/local
DESTDIR     ?=
BINDIR      ?= $(PREFIX)/bin
DOCDIR      ?= $(PREFIX)/share/doc/$(PKG)

INSTALL     ?= install
ZSH         ?= zsh
DIFF        ?= diff
DIFFFLAGS   ?= -u
DIFF_REF    ?= HEAD
DIFF_BASE   ?=
DIFF_OUT    ?= $(PKG).diff
RM          ?= rm -f

DOCS        := README.md LICENSE.md

.PHONY: all check install uninstall diff diff-installed clean clobber distclean help

all: check

check:
	$(ZSH) -n $(SCRIPT)

install: check
	$(INSTALL) -d -m 0755 "$(DESTDIR)$(BINDIR)"
	$(INSTALL) -m 0755 "$(SCRIPT)" "$(DESTDIR)$(BINDIR)/$(TARGET_NAME)"
	$(INSTALL) -d -m 0755 "$(DESTDIR)$(DOCDIR)"
	$(INSTALL) -m 0644 $(DOCS) "$(DESTDIR)$(DOCDIR)/"

uninstall:
	$(RM) "$(DESTDIR)$(BINDIR)/$(TARGET_NAME)"
	@for f in $(DOCS); do \
		$(RM) "$(DESTDIR)$(DOCDIR)/$$f"; \
	done
	-rmdir "$(DESTDIR)$(DOCDIR)" 2>/dev/null || true

diff:
	@rc=0; \
	if [ -n "$(DIFF_BASE)" ]; then \
		$(DIFF) $(DIFFFLAGS) "$(DIFF_BASE)" "$(SCRIPT)" > "$(DIFF_OUT)" || rc=$$?; \
	elif git rev-parse --is-inside-work-tree >/dev/null 2>&1; then \
		git diff $(DIFFFLAGS) "$(DIFF_REF)" -- . ":!$(DIFF_OUT)" > "$(DIFF_OUT)" || rc=$$?; \
	elif [ -f "$(DESTDIR)$(BINDIR)/$(TARGET_NAME)" ]; then \
		$(DIFF) $(DIFFFLAGS) "$(DESTDIR)$(BINDIR)/$(TARGET_NAME)" "$(SCRIPT)" > "$(DIFF_OUT)" || rc=$$?; \
	else \
		printf 'Error: not a git repo, no installed target at %s, and DIFF_BASE not set.\n' \
			"$(DESTDIR)$(BINDIR)/$(TARGET_NAME)" >&2; \
		exit 2; \
	fi; \
	if [ $$rc -gt 1 ]; then \
		$(RM) "$(DIFF_OUT)"; \
		exit $$rc; \
	fi; \
	if [ -s "$(DIFF_OUT)" ]; then \
		printf 'Unified diff report written to %s\n' "$(DIFF_OUT)"; \
		cat "$(DIFF_OUT)"; \
	else \
		printf 'No differences found (report: %s)\n' "$(DIFF_OUT)"; \
	fi

diff-installed:
	@if [ ! -f "$(DESTDIR)$(BINDIR)/$(TARGET_NAME)" ]; then \
		printf 'Error: installed script not found at %s\n' "$(DESTDIR)$(BINDIR)/$(TARGET_NAME)" >&2; \
		exit 2; \
	fi
	@rc=0; \
	$(DIFF) $(DIFFFLAGS) "$(DESTDIR)$(BINDIR)/$(TARGET_NAME)" "$(SCRIPT)" > "$(DIFF_OUT)" || rc=$$?; \
	if [ $$rc -gt 1 ]; then \
		$(RM) "$(DIFF_OUT)"; \
		exit $$rc; \
	fi; \
	if [ -s "$(DIFF_OUT)" ]; then \
		printf 'Unified diff report written to %s\n' "$(DIFF_OUT)"; \
		cat "$(DIFF_OUT)"; \
	else \
		printf 'Installed copy matches %s (report: %s)\n' "$(SCRIPT)" "$(DIFF_OUT)"; \
	fi

clean:
	$(RM) "$(DIFF_OUT)" *.diff *.patch *.tmp *.bak *~ *.swp .DS_Store

clobber: clean
	$(RM) *.log *.tar.gz *.tgz

distclean: clobber
	$(RM) config.mk

help:
	@printf 'Targets:\n'
	@printf '  all            Validate zsh syntax (default)\n'
	@printf '  check          Run zsh syntax check on %s\n' "$(SCRIPT)"
	@printf '  install        Install %s to %s and docs to %s\n' "$(TARGET_NAME)" "$(DESTDIR)$(BINDIR)" "$(DESTDIR)$(DOCDIR)"
	@printf '  uninstall      Remove installed script and docs\n'
	@printf '  diff           Generate unified diff report (%s)\n' "$(DIFF_OUT)"
	@printf '  diff-installed Diff installed script against %s (%s)\n' "$(SCRIPT)" "$(DIFF_OUT)"
	@printf '  clean          Remove generated diff reports and temporary files\n'
	@printf '  clobber        Run clean and remove logs/archives\n'
	@printf '  distclean      Run clobber and remove local config overrides\n'
	@printf '\nVariables (override with VAR=value):\n'
	@printf '  PREFIX=%s  DESTDIR=%s  TARGET_NAME=%s\n' "$(PREFIX)" "$(DESTDIR)" "$(TARGET_NAME)"
	@printf '  DIFF_REF=%s  DIFF_BASE=%s  DIFF_OUT=%s\n' "$(DIFF_REF)" "$(DIFF_BASE)" "$(DIFF_OUT)"
