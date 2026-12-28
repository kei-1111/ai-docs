#!/usr/bin/env bash
# Review harness for the codex-review skill: determines the review target,
# enumerates the applicable rules via list_matching_rules.sh, composes the
# self-contained prompt, and runs it through scripts/codex_exec.sh.
# Verifying the findings stays with the caller.
# Usage: scripts/codex_review.sh [-p <PR-number>] [-f <focus>] [--dry-run]
set -u -o pipefail

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

cd "$(git rev-parse --show-toplevel)" || exit 1

pr='' focus='' dry_run=0
while [ $# -gt 0 ]; do
  case "$1" in
    -p) shift; pr=${1:-}; [ -n "$pr" ] || die '-p needs a PR number' ;;
    -f) shift; focus=${1:-}; [ -n "$focus" ] || die '-f needs focus text' ;;
    --dry-run) dry_run=1 ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done

# --- Determine the target and its changed files -------------------------------
git() { command git -c core.quotePath=false "$@"; }
pr_files_unknown=0
if [ -n "$pr" ]; then
  target_desc="PR #$pr — inspect it yourself with: gh pr view $pr, gh pr diff $pr"
  changed=$(gh pr diff "$pr" --name-only 2>/dev/null) ||
    { echo 'WARNING: gh pr diff failed; rule enumeration skipped' >&2; changed=''; pr_files_unknown=1; }
else
  git fetch origin main -q || echo 'WARNING: git fetch origin main failed; using the existing origin/main' >&2
  git rev-parse --verify --quiet refs/remotes/origin/main >/dev/null || die 'no origin/main to compare with'
  base=$(git merge-base origin/main HEAD) || die 'no merge base of origin/main and HEAD'
  tracked=$(git diff --no-renames --name-only "$base") || die "git diff $base failed"
  untracked=$(git ls-files --others --exclude-standard) || die 'git ls-files failed'
  inside=$(git submodule --quiet foreach --recursive '
    files=$(git -c core.quotePath=false ls-files --others --exclude-standard) || exit 1
    [ -z "$files" ] || printf "%s\n" "$files" | while IFS= read -r file; do printf "%s/%s\n" "$displaypath" "$file"; done
  ') || die 'cannot list the untracked files of the submodules'
  untracked=$(printf '%s\n' "$untracked" "$inside" | sed '/^$/d')
  target_desc="everything the current branch holds beyond origin/main, committed or not — inspect it yourself with: git diff --submodule=diff $base${untracked:+, and read these untracked files in full:
$untracked}"
  changed=$(printf '%s\n' "$tracked" "$untracked" | sed '/^$/d')
fi
[ -n "$changed" ] || [ "$pr_files_unknown" -eq 1 ] || die 'nothing to review for the chosen target'

# --- Compose the prompt -------------------------------------------------------
files=()
while IFS= read -r f; do
  [ -n "$f" ] && files+=("$f")
done <<EOF
$changed
EOF
rules=$(./scripts/list_matching_rules.sh ${files[@]+"${files[@]}"}) || {
  echo 'WARNING: rule enumeration failed — the prompt will tell Codex to enumerate the rules itself' >&2
  rules='(rule enumeration unavailable — enumerate and read the applicable .claude/rules/*.md yourself)'
}
prompt=$(mktemp "${TMPDIR:-/tmp}/codex-review-prompt.XXXXXX") || die 'mktemp failed'
{
  echo 'You are an independent code reviewer for this repository (you are in the repo root).'
  echo
  echo "Review target: $target_desc"
  [ -n "$focus" ] && { echo; echo "Additional review focus from the caller: $focus"; }
  echo
  echo 'Review against the project conventions: read AGENTS.md and every rule file listed below (the list was produced mechanically from the changed paths).'
  echo
  echo "$rules"
  echo
  echo 'Output format, per finding: severity (high/medium/low) / file:line / problem / why it matters / suggested fix.'
  echo 'Read the cited code and verify each claim before reporting it. Do NOT invent findings — "no findings" is a valid outcome. End with a one-paragraph overall verdict.'
} > "$prompt"

if [ "$dry_run" -eq 1 ]; then
  echo "--- prompt ($prompt) ---"
  cat "$prompt"
  exit 0
fi

echo "prompt: $prompt"
exec ./scripts/codex_exec.sh "$prompt"
