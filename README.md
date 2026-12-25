# gh-sync

A `zsh(1)` script to clone and synchronize all of your GitHub repositories locally over the `git(1)` SSH transport (`git@github.com:<owner>/<repo>.git`).

> **Note:** GitHub retired the unauthenticated `git://` protocol in March 2022, so `gh-sync.zsh` uses each repository's SSH `git(1)` URL (`git@github.com:<owner>/<repo>.git`). Make sure your SSH key is added to your GitHub account.

## Features

- **Full pagination:** Follows GitHub REST API `Link: <...>; rel="next"` headers (`per_page=100`) so large accounts with hundreds or thousands of repositories are retrieved completely.
- **Glob selection:** Any positional CLI arguments are treated as `zsh` extended glob patterns matched against both `<repo>` and `<owner>/<repo>`.
- **Category switches:**
  - `-f`, `--forks` — download your forked repositories (repos you forked from others)
  - `-s`, `--starred` — download your starred repositories
  - `-F`, `--forked-by-others` — download your original repositories that have been forked by other GitHub users
  - `-o`, `--owned` — download all of your owned repositories (useful when combining with `-s`)
- **In-place updates:** If a selected repository already exists locally, runs `git fetch --all --tags --prune` and `git pull --ff-only --tags` to bring commits and tags up to date without causing unexpected merge commits.
- **Collision-safe layout:** Owned repositories go under `<dir>/<repo>`; third-party starred repositories go under `<dir>/starred/<owner>/<repo>`.

## Requirements

- `zsh`
- `curl`
- `jq`
- `git` (with SSH access to `github.com`)
- Optional: GitHub CLI (`gh`) for automatic token discovery via `gh auth token`

## Setup & Installation

Install with `make(1)` (defaults to `PREFIX=/usr/local`, installing `gh-sync` into `$(PREFIX)/bin` and docs into `$(PREFIX)/share/doc/gh-sync`):

```zsh
make install                    # installs /usr/local/bin/gh-sync
make PREFIX="$HOME/.local" install
make uninstall
```

Or run directly from the checkout:

```zsh
chmod +x gh-sync.zsh

# Authenticate using a Personal Access Token (or `gh auth login`)
export GITHUB_TOKEN="ghp_..."
```

Without a token, you can still query public repositories by passing `-u <username>` (subject to GitHub's 60 requests/hour unauthenticated rate limit).

## Make Targets

| Target | Description |
| --- | --- |
| `make` / `make check` | Validate `gh-sync.zsh` syntax with `zsh -n` |
| `make install` | Install script (`0755`) to `$(DESTDIR)$(BINDIR)/$(TARGET_NAME)` and docs (`0644`) to `$(DESTDIR)$(DOCDIR)` |
| `make uninstall` | Remove installed script and documentation |
| `make diff` | Generate a unified `diff(1)` report (`gh-sync.diff`, or override `DIFF_OUT`, `DIFF_REF`, `DIFF_BASE`) |
| `make diff-installed` | Generate a unified `diff(1)` report comparing the installed script against `gh-sync.zsh` |
| `make clean` | Remove generated diff reports and temporary files |
| `make clobber` | Run `clean` and remove logs/archives |
| `make distclean` | Run `clobber` and remove local `config.mk` overrides |
| `make help` | Show targets and overridable variables |

## Usage

```zsh
# 1. Clone/update all of your owned GitHub repos into the current directory
./gh-sync.zsh

# 2. Filter repos using zsh glob patterns (quote globs so your shell doesn't expand them)
./gh-sync.zsh 'dotfiles*' '*vim*'

# I. Download/update only your forked repos
./gh-sync.zsh -f

# II. Download/update only your starred repos
./gh-sync.zsh -s

# III. Download/update only your original repos forked by other GitHub users
./gh-sync.zsh -F

# Combine categories, target directory, case-insensitive globs, or dry-run
./gh-sync.zsh -o -s -d ~/src 'zsh-*'
./gh-sync.zsh -fF -n -i 'demo*'
```

## CLI Options

| Flag | Description |
| --- | --- |
| `-f`, `--forks` | Select your forked repositories |
| `-s`, `--starred` | Select your starred repositories |
| `-F`, `--forked-by-others` | Select your original repositories forked by other users |
| `-o`, `--owned` | Select all of your owned repositories |
| `-u`, `--user <username>` | GitHub username (optional if authenticated; required if not) |
| `-d`, `--dir <path>` | Base local directory (default: `.`) |
| `-i`, `--ignore-case` | Case-insensitive glob matching |
| `-n`, `--dry-run` | Show what would be cloned or updated without modifying disk |
| `-h`, `--help` | Show usage information |

When no category switches (`-f`, `-s`, `-F`, `-o`) are passed, all owned repositories are selected by default. When one or more category switches are passed, their deduplicated union is selected.

## License

MIT License — see [LICENSE.md](LICENSE.md).
