#!/usr/bin/env bash
# Review harness for the gemini-review skill: determines the review target,
# writes its diff and the applicable rule list to a context directory (Gemini
# cannot run git), and runs the review through scripts/gemini_exec.sh.
# Verifying the findings stays with the caller.
# Usage: scripts/gemini_review.sh [-p <PR-number>] [-f <focus>] [-d <readable-dir>]... [--dry-run]
set -u -o pipefail

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

repo=$(git rev-parse --show-toplevel 2>/dev/null) || die 'not inside a git repository'

pr='' focus='' dry_run=0
extra_dirs=()
while [ $# -gt 0 ]; do
  case "$1" in
    -p) shift; pr=${1:-}; [ -n "$pr" ] || die '-p needs a PR number' ;;
    -f) shift; focus=${1:-}; [ -n "$focus" ] || die '-f needs focus text' ;;
    -d) shift; [ -n "${1:-}" ] && [ -d "$1" ] || die '-d needs an existing directory'
        d=$(CDPATH='' cd -P -- "$1" && pwd) || die "cannot resolve $1"; extra_dirs+=("$d") ;;
    --dry-run) dry_run=1 ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done
cd "$repo" || die "cannot cd to $repo"

ctx=$(mktemp -d "${TMPDIR:-/tmp}/gemini-review.XXXXXX") || die 'mktemp failed'
ctx=$(CDPATH='' cd -P -- "$ctx" && pwd) || die "cannot resolve $ctx"

# --- Determine the target: plan mode cannot run git, so the diff is written out.
# The reviewer reads changed files from the workspace, so a PR must be checked out.
git() { command git -c core.quotePath=false "$@"; }
if [ -n "$pr" ]; then
  head_oid=$(gh pr view "$pr" --json headRefOid -q .headRefOid) || die "gh pr view $pr failed"
  [ "$(git rev-parse HEAD)" = "$head_oid" ] && [ -z "$(git status --porcelain)" ] ||
    die "the workspace is not a clean checkout of PR #$pr's head; run gh pr checkout $pr first"
  target_desc="PR #$pr"
  gh pr diff "$pr" > "$ctx/target.diff" || die "gh pr diff $pr failed"
  changed=$(gh pr diff "$pr" --name-only) || die "gh pr diff $pr --name-only failed"
else
  git fetch origin main -q || echo 'WARNING: git fetch origin main failed; using the existing origin/main' >&2
  git rev-parse --verify --quiet refs/remotes/origin/main >/dev/null || die 'no origin/main to compare with'
  base=$(git merge-base origin/main HEAD) || die 'no merge base of origin/main and HEAD'
  target_desc="everything the current branch holds beyond origin/main, committed or not (read in full every untracked file listed in $ctx/untracked.txt)"
  git diff --submodule=diff "$base" > "$ctx/target.diff" || die "git diff $base failed"
  tracked=$(git diff --no-renames --name-only "$base") || die "git diff $base --name-only failed"
  untracked=$(git ls-files --others --exclude-standard) || die 'git ls-files failed'
  inside=$(git submodule --quiet foreach --recursive '
    files=$(git -c core.quotePath=false ls-files --others --exclude-standard) || exit 1
    [ -z "$files" ] || printf "%s\n" "$files" | while IFS= read -r file; do printf "%s/%s\n" "$displaypath" "$file"; done
  ') || die 'cannot list the untracked files of the submodules'
  untracked=$(printf '%s\n' "$untracked" "$inside" | sed '/^$/d')
  printf '%s\n' "$untracked" > "$ctx/untracked.txt" || die "cannot write $ctx/untracked.txt"
  changed=$(printf '%s\n' "$tracked" "$untracked" | sed '/^$/d')
fi
[ -n "$changed" ] || die 'nothing to review for the chosen target'

files=()
while IFS= read -r f; do
  [ -n "$f" ] && files+=("$f")
done <<EOF
$changed
EOF
rules=$(./scripts/list_matching_rules.sh "${files[@]}") ||
  die 'rule enumeration failed (scripts/list_matching_rules.sh)'
printf '%s\n' "$rules" > "$ctx/rules.txt"

prompt="You are an independent code reviewer for the repository in your workspace.

Review target: $target_desc. Its diff is in $ctx/target.diff. Read every changed file in full in the workspace — judge in context, not from hunks.

Review against the project conventions: read every rule file listed in $ctx/rules.txt (the list was produced mechanically from the changed paths).${focus:+

Additional review focus from the caller: $focus}

Hunt for defects first: wrong logic, missed edge cases (empty, null, boundary, cancellation, concurrency), broken caller expectations, silent failure, and convention violations.

Output format, per finding: severity (high/medium/low) / file:line / problem / failure scenario / suggested fix.
Read the cited code and verify each claim before reporting it. Do NOT invent findings — \"no findings\" is a valid outcome. End with a one-paragraph overall verdict."
printf '%s\n' "$prompt" > "$ctx/prompt.txt"

if [ "$dry_run" -eq 1 ]; then
  echo "--- prompt ($ctx/prompt.txt) ---"
  cat "$ctx/prompt.txt"
  exit 0
fi

echo "context: $ctx"
exec ./scripts/gemini_exec.sh "$ctx/prompt.txt" "$ctx" ${extra_dirs[@]+"${extra_dirs[@]}"}
