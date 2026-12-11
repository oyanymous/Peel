#!/usr/bin/env bash
# Checks that a commit message follows Conventional Commits 1.0
# (https://www.conventionalcommits.org/en/v1.0.0/), as CONTRIBUTING.md describes.
#
#   scripts/check-commit-msg.sh FILE          check the message in FILE (git's commit-msg hook)
#   scripts/check-commit-msg.sh --text "MSG"  check MSG (a pull request title, say)
#   scripts/check-commit-msg.sh --range A..B  check every commit in a git range (CI)
set -euo pipefail

TYPES="feat|fix|perf|refactor|test|docs|style|build|ci|chore|revert"
HEADER_RE="^(${TYPES})(\([a-z0-9._/-]+\))?!?: [^[:space:]].*[^.[:space:]]$|^(${TYPES})(\([a-z0-9._/-]+\))?!?: [^[:space:].]$"
MAX_HEADER=72

# Prints nothing and succeeds if the message is fine, else prints why and fails.
check() { # message label
  local message="$1" label="$2" header second
  header="$(printf '%s\n' "$message" | sed -n 1p)"
  second="$(printf '%s\n' "$message" | sed -n 2p)"

  # Messages git writes itself, and fixups that get squashed away before merging.
  if [[ "$header" =~ ^(Merge\ |Revert\ \"|fixup!\ |squash!\ |amend!\ ) ]]; then return 0; fi

  local problems=()
  [[ "$header" =~ $HEADER_RE ]] || problems+=("the first line must look like 'type(scope): description', where type is one of: ${TYPES//|/, }; with no full stop at the end")
  (( ${#header} <= MAX_HEADER )) || problems+=("the first line is ${#header} characters long; keep it to ${MAX_HEADER}")
  [[ -z "$second" ]] || problems+=("leave a blank line between the first line and the body")

  if (( ${#problems[@]} )); then
    echo "✗ $label: \"$header\"" >&2
    printf '    - %s\n' "${problems[@]}" >&2
    return 1
  fi
}

case "${1:-}" in
  --text)
    check "${2:?message missing}" "Title" ;;
  --range)
    status=0
    for sha in $(git rev-list --no-merges "${2:?range missing}"); do
      check "$(git log -1 --format=%B "$sha")" "Commit ${sha:0:7}" || status=1
    done
    if (( status )); then
      echo "See 'Commit messages' in CONTRIBUTING.md. Fix them with: git rebase -i, then reword." >&2
    fi
    exit $status ;;
  ""|-h|--help)
    sed -n '2,8p' "$0"; exit 0 ;;
  *)
    # The commit-msg hook: ignore git's comment lines.
    message="$(grep -v '^#' "$1" || true)"
    if ! check "$message" "Commit message"; then
      echo "See 'Commit messages' in CONTRIBUTING.md. Example: fix(kit): report progress for files without a duration" >&2
      exit 1
    fi ;;
esac
