#!/usr/bin/env bash
# Read-only Gemini runner shared by the gemini_* harnesses and second-opinion:
# runs the Antigravity CLI (`agy`) headless in plan mode, which reads files but
# cannot write or run commands, from the repository root. A tool call plan mode
# denies ends the run with empty stdout and exit status 0, so output without
# any non-blank character is a failure.
# Usage: scripts/gemini_exec.sh <prompt-file> [<extra-readable-dir>...]
set -u -o pipefail

model=gemini-4-neon-high

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

[ $# -ge 1 ] || { echo 'usage: scripts/gemini_exec.sh <prompt-file> [<extra-readable-dir>...]' >&2; exit 2; }
prompt_file=$1; shift
[ -s "$prompt_file" ] || die "prompt file missing or empty: $prompt_file"
command -v agy >/dev/null 2>&1 || die 'agy (Antigravity CLI) not found on PATH'
repo=$(git rev-parse --show-toplevel 2>/dev/null) || die 'not inside a git repository'
cd "$repo" || die "cannot cd to $repo"

add_dirs=()
for d in "$@"; do add_dirs+=(--add-dir "$d"); done

out=$(mktemp -d "${TMPDIR:-/tmp}/gemini-exec.XXXXXX") || die 'mktemp failed'
prompt="Do not run commands, edit files, or request any tool other than reading files — a denied tool call ends your turn with no output.

$(cat "$prompt_file")"
agy -p "$prompt" --model "$model" --mode plan --sandbox ${add_dirs[@]+"${add_dirs[@]}"} \
  --print-timeout 1200s < /dev/null > "$out/response.md" 2> "$out/agy.err"
rc=$?
cat "$out/response.md"
echo
echo "gemini log: $out"
[ "$rc" -eq 0 ] || die "agy failed with status $rc (stderr: $out/agy.err)"
grep -q '[^[:space:]]' "$out/response.md" ||
  die "agy produced no output (stderr: $out/agy.err): $(tail -1 "$out/agy.err")"
