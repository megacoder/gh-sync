# Engineering & Design Notes (`gh-sync`)

This log captures key design decisions, architecture, and operational details so a programmer can scan it to gain a quick, complete understanding of `gh-sync`. Entries are numbered and maintained in **reverse chronological order** (newest first, oldest last).

---

## 4. Product Architecture & Developer Overview (2026-12-25)

`gh-sync` is a self-contained `zsh(1)` tool (`gh-sync.zsh`) with a POSIX/GNU-compatible `Makefile` wrapper for installing, inspecting, and synchronizing all repositories associated with a GitHub account over SSH.

- **Repository layout:**
  - `gh-sync.zsh` — Standalone executable script implementing CLI parsing, GitHub REST API discovery, glob filtering, and git clone/update operations.
  - `Makefile` — Standard Unix packaging (`install`/`uninstall`), syntax verification (`check`), unified diff reporting (`diff`, `diff-installed`), and cleanup (`clean`/`clobber`/`distclean`).
  - `README.md` — End-user setup, CLI reference, and usage examples.
  - `LICENSE.md` — MIT License terms.
  - `NOTES.md` — This reverse-chronological engineering log.
- **Runtime pipeline:**
  1. Verify required external commands (`curl`, `jq`, `git`).
  2. Parse short/bundled/long CLI switches and collect positional zsh glob patterns.
  3. Resolve authentication (`GITHUB_TOKEN` -> `GH_TOKEN` -> `gh auth token` -> unauthenticated `-u <user>` fallback) and confirm the authenticated login via `GET /user`.
  4. Paginate GitHub REST endpoints into a temporary TSV manifest (`full_name`, `owner`, `name`, `ssh_url`, `source`).
  5. Deduplicate by `full_name`, filter via zsh `extended_glob` against both `<repo>` and `<owner>/<repo>`, map to local directories, and clone or fast-forward/tag-sync each match.
  6. Exit `0` only if zero repositories failed; otherwise continue through the full batch and exit non-zero after printing a summary count (`cloned`, `updated`, `skipped`, `failed`, `matched`).

---

## 3. Makefile Packaging, Diff Reporting & Cleanup Targets (2026-12-25)

Added `Makefile` (commit `1d2477c`) and updated `.gitignore` and `README.md` to support standard `make(1)` workflows.

- **Installation & staging:** Uses `PREFIX` (default `/usr/local`), `DESTDIR`, `BINDIR` (`$(PREFIX)/bin`), `DOCDIR` (`$(PREFIX)/share/doc/gh-sync`), and `TARGET_NAME` (default `gh-sync`). `install` depends on `check` (`zsh -n gh-sync.zsh`) so broken syntax is caught before installation. `uninstall` removes both the binary and installed documentation files and prunes `$(DOCDIR)` if empty.
- **Unified `diff(1)` reporting:**
  - `make diff` writes a unified diff (`DIFFFLAGS ?= -u`) to `$(DIFF_OUT)` (default `gh-sync.diff`) and prints it. Resolution order: explicit `DIFF_BASE` file -> `git diff` against `DIFF_REF` (default `HEAD`) -> installed binary at `$(DESTDIR)$(BINDIR)/$(TARGET_NAME)`.
  - `make diff-installed` explicitly compares the installed copy against `gh-sync.zsh`.
  - Both targets explicitly handle `diff(1)` exit status `1` (differences found) as success while still aborting on exit status `> 1` (actual error).
- **Cleanup hierarchy:** `clean` removes diff/patch/temp/backup files; `clobber` extends `clean` to logs and tarballs; `distclean` extends `clobber` to local `config.mk` overrides.

---

## 2. MIT Licensing (2026-12-25)

Added `LICENSE.md` (commit `af57beb`) under the MIT License (Copyright 2026 Tommy Reynolds). Named `LICENSE.md` so it renders cleanly as Markdown and is automatically detected by GitHub's license metadata parser in the repository's About sidebar and tab bar.

---

## 1. Initial `gh-sync.zsh` Design & Core Synchronization Engine (2026-12-25)

Created the initial `megacoder/gh-sync` repository (commit `5bfc15a`) containing `gh-sync.zsh`, `README.md`, and `.gitignore`.

- **Git transport choice:** Uses each repository's `.ssh_url` (`git@github.com:<owner>/<repo>.git`) rather than `git://`, because GitHub permanently retired the unauthenticated `git://` protocol in March 2022.
- **Large-account pagination:** `github_api_paginate` requests `per_page=100` and follows HTTP `Link: <...>; rel="next"` headers (matched case-insensitively for HTTP/2 compatibility) until exhausted, avoiding arbitrary result caps. HTTP non-2xx responses extract and display GitHub's JSON `.message`.
- **Credential hygiene:** When a token is present, the `Authorization: Bearer ...` header is written inside a `umask 077` temporary `curl` config file (`-K`) under a `mktemp -d` directory cleaned via `EXIT`/`INT`/`TERM` traps, keeping the token out of process listings (`ps`).
- **Category selection semantics:**
  - Passing no category flags defaults to all owned repos (`-o`).
  - Passing any combination of `-f` (repos you forked: `.fork == true`), `-F` (your original repos forked by others: `.fork == false && .forks_count > 0`), `-s` (starred repos), or `-o` (all owned repos) selects their deduplicated union.
  - Owned-repo filters (`-o`, `-f`, `-F`) share a single paginated pass over `/user/repos?affiliation=owner` (or `/users/<user>/repos?type=owner`), minimizing API calls.
- **Glob matching:** Enables `extended_glob` and expands user patterns via `${~pat}` (with `(#i)` when `-i`/`--ignore-case` is set), matching against both `<repo>` and `<owner>/<repo>`.
- **Local directory layout & collision avoidance:** Owned repos map to `<dir>/<repo>`. Third-party starred repos map to `<dir>/starred/<owner>/<repo>` to prevent name collisions between identically named repos across different owners or with the user's own repos.
- **Safe local updates:** For existing clones, `sync_repo` reads from a dedicated file descriptor (`-u 3`) so `git` never consumes the repo list stdin, runs `git fetch --all --tags --prune`, and — when on a non-bare, non-detached branch with a configured upstream — runs `git pull --ff-only --tags`. Non-fast-forward or dirty trees warn and record a failure without creating unexpected merge commits or aborting the rest of the batch.
