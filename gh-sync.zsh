#!/usr/bin/env zsh
# gh-sync.zsh - Clone and update GitHub repositories over git/SSH.
# Dependencies: zsh, curl, jq, git (optional: gh for automatic token discovery)

setopt err_exit no_unset pipe_fail extended_glob no_bash_rematch

typeset -g tmp_dir=""
cleanup() {
  [[ -n "${tmp_dir:-}" && -d "$tmp_dir" ]] && rm -rf -- "$tmp_dir"
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

die() {
  print -u2 -- "Error: $*"
  exit 1
}

usage() {
  cat <<'EOF'
Usage: gh-sync.zsh [OPTIONS] [GLOB ...]

Clone or update GitHub repositories over SSH (git@github.com:owner/repo.git).

Behavior:
  - With no category flags (-f, -s, -F, -o), all of your owned repositories are selected.
  - With one or more category flags, the union of the requested categories is selected.
  - With no positional arguments, every selected repository is cloned or updated.
  - Positional arguments are treated as zsh glob patterns (quote them in your shell)
    matched against both <repo> and <owner>/<repo>.
  - Existing local clones are updated with remote commits and tags.

Category switches:
  -f, --forks               Download your forked repositories (repos you forked)
  -s, --starred             Download your starred repositories
  -F, --forked-by-others    Download your original repositories forked by other users
  -o, --owned               Download all of your owned repositories (useful with -s)

Other options:
  -u, --user <username>     GitHub username (optional if authenticated; required if not)
  -d, --dir <path>          Base local directory (default: current directory)
  -i, --ignore-case         Case-insensitive glob matching
  -n, --dry-run             Show what would be cloned/updated without modifying disk
  -h, --help                Show this help message

Authentication:
  Uses $GITHUB_TOKEN, $GH_TOKEN, or `gh auth token` when available (required for
  private repos and higher API rate limits). Without a token, pass -u <username>
  to fetch public repositories only.

Local layout:
  Owned repos:              <dir>/<repo>
  Third-party starred:      <dir>/starred/<owner>/<repo>
EOF
}

github_api_paginate() {
  local url="$1"
  local jq_filter="$2"
  shift 2

  local hdr_file="$tmp_dir/headers"
  local body_file="$tmp_dir/body"
  local http_code next_url line api_msg

  while [[ -n "$url" ]]; do
    http_code=$(
      curl -sSL "${curl_auth_args[@]}" \
        -H "Accept: application/vnd.github+json" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        -H "User-Agent: gh-sync-zsh" \
        -D "$hdr_file" \
        -o "$body_file" \
        -w '%{http_code}' \
        "$url"
    )

    if (( http_code < 200 || http_code >= 300 )); then
      api_msg=$(jq -r '.message // empty' "$body_file" 2>/dev/null || true)
      die "GitHub API error (HTTP $http_code) for $url${api_msg:+: $api_msg}"
    fi

    jq -r "$@" "$jq_filter" "$body_file"

    next_url=""
    while IFS= read -r line; do
      line=${line%$'\r'}
      if [[ "${line:l}" == link:* && "$line" =~ '<([^>]+)>;[[:space:]]*rel="next"' ]]; then
        next_url="${match[1]}"
        break
      fi
    done < "$hdr_file"

    url="$next_url"
  done
}

matches_patterns() {
  local name="$1"
  local full_name="$2"
  (( ${#patterns} == 0 )) && return 0

  local pat
  for pat in "${patterns[@]}"; do
    if (( ignore_case )); then
      [[ "$name" == (#i)${~pat} || "$full_name" == (#i)${~pat} ]] && return 0
    else
      [[ "$name" == ${~pat} || "$full_name" == ${~pat} ]] && return 0
    fi
  done
  return 1
}

sync_repo() {
  local full_name="$1"
  local ssh_url="$2"
  local target_dir="$3"

  if [[ -d "$target_dir" ]]; then
    if ! git -C "$target_dir" rev-parse --git-dir >/dev/null 2>&1; then
      print -u2 -- "WARN: $target_dir exists and is not a git repo; skipping $full_name"
      (( ++skipped ))
      return 0
    fi

    if (( dry_run )); then
      print -- "[dry-run] update $full_name -> $target_dir"
      return 0
    fi

    print -- "==> Updating $full_name ($target_dir)"
    if ! git -C "$target_dir" fetch --all --tags --prune; then
      print -u2 -- "ERROR: fetch failed for $full_name"
      (( ++failed ))
      return 0
    fi

    if [[ "$(git -C "$target_dir" rev-parse --is-bare-repository 2>/dev/null)" == "true" ]]; then
      print -- "    Note: bare repository; fetched refs and tags"
    elif git -C "$target_dir" symbolic-ref -q HEAD >/dev/null 2>&1; then
      if git -C "$target_dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
        if ! git -C "$target_dir" pull --ff-only --tags; then
          print -u2 -- "WARN: fast-forward pull failed for $full_name (local changes or diverged history); refs and tags were fetched"
          (( ++failed ))
          return 0
        fi
      else
        print -- "    Note: current branch has no upstream; fetched refs and tags only"
      fi
    else
      print -- "    Note: detached HEAD; fetched refs and tags only"
    fi

    (( ++updated ))
  else
    if (( dry_run )); then
      print -- "[dry-run] clone  $full_name ($ssh_url) -> $target_dir"
      return 0
    fi

    print -- "==> Cloning $full_name -> $target_dir"
    mkdir -p -- "${target_dir:h}"
    if ! git clone -- "$ssh_url" "$target_dir"; then
      print -u2 -- "ERROR: clone failed for $full_name"
      (( ++failed ))
      return 0
    fi

    git -C "$target_dir" fetch --tags >/dev/null 2>&1 || true
    (( ++cloned ))
  fi
}

main() {
  local cmd
  for cmd in curl jq git; do
    command -v "$cmd" >/dev/null 2>&1 || die "Required command not found: $cmd"
  done

  local want_forks=0
  local want_starred=0
  local want_forked_by_others=0
  local want_owned=0
  local ignore_case=0
  local dry_run=0
  local gh_user="${GITHUB_USER:-}"
  local dest_dir="."
  local -a patterns=()

  while (( $# > 0 )); do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      -f|--forks)
        want_forks=1
        ;;
      -s|--starred)
        want_starred=1
        ;;
      -F|--forked-by-others)
        want_forked_by_others=1
        ;;
      -o|--owned)
        want_owned=1
        ;;
      -i|--ignore-case)
        ignore_case=1
        ;;
      -n|--dry-run)
        dry_run=1
        ;;
      -u|--user)
        (( $# >= 2 )) || die "Option $1 requires an argument."
        gh_user="$2"
        shift
        ;;
      -u?*)
        gh_user="${1#-u}"
        ;;
      --user=*)
        gh_user="${1#*=}"
        ;;
      -d|--dir)
        (( $# >= 2 )) || die "Option $1 requires an argument."
        dest_dir="$2"
        shift
        ;;
      -d?*)
        dest_dir="${1#-d}"
        ;;
      --dir=*)
        dest_dir="${1#*=}"
        ;;
      --)
        shift
        patterns+=("$@")
        break
        ;;
      -[fsFoin]?*)
        local rest="${1#-}"
        shift
        set -- "-${rest[1]}" "-${rest[2,-1]}" "$@"
        continue
        ;;
      -*)
        die "Unknown option: $1 (use --help for usage)"
        ;;
      *)
        patterns+=("$1")
        ;;
    esac
    shift
  done

  # Default with no category flags: all owned repositories
  if (( ! want_forks && ! want_starred && ! want_forked_by_others && ! want_owned )); then
    want_owned=1
  fi

  tmp_dir=$(mktemp -d)

  # Discover authentication token (keeps token out of process arguments via curl config)
  local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  if [[ -z "$token" ]] && command -v gh >/dev/null 2>&1; then
    token=$(gh auth token 2>/dev/null || true)
  fi

  local -a curl_auth_args=()
  local auth_user=""
  if [[ -n "$token" ]]; then
    local curl_cfg="$tmp_dir/curl.cfg"
    ( umask 077; printf 'header = "Authorization: Bearer %s"\n' "$token" > "$curl_cfg" )
    curl_auth_args=(-K "$curl_cfg")

    auth_user=$(
      curl -fsSL "${curl_auth_args[@]}" \
        -H "Accept: application/vnd.github+json" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        -H "User-Agent: gh-sync-zsh" \
        "https://api.github.com/user" | jq -r '.login // empty'
    ) || die "GitHub authentication failed. Check GITHUB_TOKEN / GH_TOKEN / gh auth status."
  fi

  local use_auth_endpoints=0
  if [[ -n "$token" && ( -z "$gh_user" || "${gh_user:l}" == "${auth_user:l}" ) ]]; then
    use_auth_endpoints=1
    gh_user="$auth_user"
  elif [[ -z "$gh_user" ]]; then
    die "No GitHub token found. Set GITHUB_TOKEN, run 'gh auth login', or pass -u <username>."
  else
    [[ "$gh_user" =~ '^[A-Za-z0-9-]+$' ]] || die "Invalid GitHub username: $gh_user"
    if [[ -z "$token" ]]; then
      print -u2 -- "Note: running unauthenticated (public repos only; 60 API requests/hour limit)."
    fi
  fi

  local repos_file="$tmp_dir/repos.tsv"
  : > "$repos_file"

  # 1) Owned repositories (covers default, -o, -f, and -F in a single paginated pass)
  if (( want_owned || want_forks || want_forked_by_others )); then
    local owned_url
    if (( use_auth_endpoints )); then
      owned_url="https://api.github.com/user/repos?affiliation=owner&per_page=100"
    else
      owned_url="https://api.github.com/users/${gh_user}/repos?type=owner&per_page=100"
    fi

    local owned_jq='
      .[] | select(
        ($want_owned == 1)
        or (($want_forks == 1) and (.fork == true))
        or (($want_forked_by_others == 1) and (.fork == false) and ((.forks_count // 0) > 0))
      )
      | [.full_name, .owner.login, .name, .ssh_url, "owned"] | @tsv
    '
    github_api_paginate "$owned_url" "$owned_jq" \
      --argjson want_owned "$want_owned" \
      --argjson want_forks "$want_forks" \
      --argjson want_forked_by_others "$want_forked_by_others" \
      >> "$repos_file"
  fi

  # 2) Starred repositories (-s)
  if (( want_starred )); then
    local starred_url
    if (( use_auth_endpoints )); then
      starred_url="https://api.github.com/user/starred?per_page=100"
    else
      starred_url="https://api.github.com/users/${gh_user}/starred?per_page=100"
    fi

    local starred_jq='.[] | [.full_name, .owner.login, .name, .ssh_url, "starred"] | @tsv'
    github_api_paginate "$starred_url" "$starred_jq" >> "$repos_file"
  fi

  local -A seen_repos=()
  local cloned=0 updated=0 skipped=0 failed=0 matched=0
  local full_name owner name ssh_url source target_dir

  while IFS=$'\t' read -r -u 3 full_name owner name ssh_url source; do
    [[ -n "$full_name" ]] || continue
    (( ${+seen_repos[$full_name]} )) && continue
    seen_repos[$full_name]=1

    matches_patterns "$name" "$full_name" || continue
    (( ++matched ))

    if [[ "$source" == "owned" || "${owner:l}" == "${gh_user:l}" ]]; then
      target_dir="${dest_dir%/}/$name"
    else
      target_dir="${dest_dir%/}/starred/$owner/$name"
    fi

    sync_repo "$full_name" "$ssh_url" "$target_dir"
  done 3< "$repos_file"

  print -- "Done: $cloned cloned, $updated updated, $skipped skipped, $failed failed ($matched matched)."
  (( failed == 0 ))
}

main "$@"
