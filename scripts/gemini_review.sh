#!/usr/bin/env bash
# Review harness for the gemini-review skill: determines the review target,
# writes its diff and the applicable rule list to a context directory, and runs
# the Antigravity CLI (`agy`) headless in plan mode, which reads files but
# cannot write or run commands. A tool call plan mode denies ends the run with
# empty stdout and exit status 0, so empty output is treated as a failure.
# Verifying the findings stays with the caller.
# Usage: scripts/gemini_review.sh [-p <PR-number>] [-f <focus>] [--dry-run]
set -u -o pipefail

model=gemini-4-neon-high

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

repo=$(git rev-parse --show-toplevel 2>/dev/null) || die 'not inside a git repository'
cd "$repo" || die "cannot cd to $repo"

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
command -v agy >/dev/null 2>&1 || die 'agy (Antigravity CLI) not found on PATH'

ctx=$(mktemp -d "${TMPDIR:-/tmp}/gemini-review.XXXXXX") || die 'mktemp failed'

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
elif [ -n "$(git status --porcelain)" ]; then
  target_desc="the uncommitted working-tree changes (read in full every untracked file listed in $ctx/untracked.txt)"
  git diff HEAD > "$ctx/target.diff" || die 'git diff HEAD failed'
  git ls-files --others --exclude-standard > "$ctx/untracked.txt"
  changed=$(
    git diff HEAD --name-only
    cat "$ctx/untracked.txt"
  )
else
  git fetch origin main -q || die 'git fetch origin main failed'
  target_desc='the current branch vs origin/main'
  git diff origin/main...HEAD > "$ctx/target.diff" || die 'git diff origin/main...HEAD failed'
  changed=$(git diff origin/main...HEAD --name-only)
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

prompt="You are an independent code reviewer for the repository in your workspace. You can only read files: do not run commands, edit files, or request any other tool — a denied tool call ends your turn with no output.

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

agy -p "$prompt" --model "$model" --mode plan --sandbox --add-dir "$ctx" \
  --print-timeout 1200s < /dev/null > "$ctx/review.md" 2> "$ctx/agy.err"
rc=$?
cat "$ctx/review.md"
echo
echo "context: $ctx"
[ "$rc" -eq 0 ] || die "agy failed with status $rc (stderr: $ctx/agy.err)"
grep -q '[^[:space:]]' "$ctx/review.md" || die "agy produced no output (stderr: $ctx/agy.err): $(tail -1 "$ctx/agy.err")"
