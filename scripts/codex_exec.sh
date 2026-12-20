#!/usr/bin/env bash
# Read-only Codex runner shared by codex_review.sh and second-opinion: runs
# `codex exec --sandbox read-only` from the repository root with the model
# pinned here, the prompt on stdin (a long inline argument can hang the CLI at
# startup), and prints the final message, failing when it is blank.
# Usage: scripts/codex_exec.sh <prompt-file>
set -u -o pipefail

model=gpt-6.3-astra
effort=high

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

[ $# -eq 1 ] || { echo 'usage: scripts/codex_exec.sh <prompt-file>' >&2; exit 2; }
prompt_file=$1
[ -s "$prompt_file" ] || die "prompt file missing or empty: $prompt_file"
command -v codex >/dev/null 2>&1 || die 'codex CLI not found on PATH'
repo=$(git rev-parse --show-toplevel 2>/dev/null) || die 'not inside a git repository'
cd "$repo" || die "cannot cd to $repo"

out=$(mktemp -d "${TMPDIR:-/tmp}/codex-exec.XXXXXX") || die 'mktemp failed'
codex exec -m "$model" -c "model_reasoning_effort=$effort" --sandbox read-only \
  -o "$out/response.md" - < "$prompt_file" > "$out/session.log" 2>&1
rc=$?
[ -f "$out/response.md" ] && cat "$out/response.md"
echo
echo "codex log: $out"
[ "$rc" -eq 0 ] || die "codex exec failed with status $rc (log: $out/session.log)"
grep -q '[^[:space:]]' "$out/response.md" 2>/dev/null ||
  die "codex produced no final message (log: $out/session.log)"
