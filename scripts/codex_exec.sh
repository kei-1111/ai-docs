#!/usr/bin/env bash
# Read-only Codex runner shared by codex_review.sh and second-opinion: runs
# `codex exec --sandbox read-only` from the repository root with the model
# pinned in codex_model.sh, the prompt on stdin (a long inline argument can
# hang the CLI at startup), and prints the final message, failing when it is
# blank.
# Usage: scripts/codex_exec.sh <prompt-file>
set -u -o pipefail

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

. "$(dirname "$0")/codex_model.sh" || die 'cannot load codex_model.sh'
[ $# -eq 1 ] || { echo 'usage: scripts/codex_exec.sh <prompt-file>' >&2; exit 2; }
prompt_file=$1
[ -s "$prompt_file" ] || die "prompt file missing or empty: $prompt_file"
command -v codex >/dev/null 2>&1 || die 'codex CLI not found on PATH'
repo=$(git rev-parse --show-toplevel 2>/dev/null) || die 'not inside a git repository'
cd "$repo" || die "cannot cd to $repo"

out=$(mktemp -d "${TMPDIR:-/tmp}/codex-exec.XXXXXX") || die 'mktemp failed'
codex exec -m "$CODEX_MODEL" -c "model_reasoning_effort=$CODEX_EFFORT" --sandbox read-only \
  -o "$out/response.md" - < "$prompt_file" > "$out/session.log" 2>&1
rc=$?
[ -f "$out/response.md" ] && cat "$out/response.md"
echo
echo "codex log: $out"
[ "$rc" -eq 0 ] || die "codex exec failed with status $rc (log: $out/session.log)"
grep -q '[^[:space:]]' "$out/response.md" 2>/dev/null ||
  die "codex produced no final message (log: $out/session.log)"
