#!/usr/bin/env bash
# Read-only Gemini runner shared by the gemini_* harnesses and second-opinion:
# runs the Antigravity CLI (`agy`) headless in plan mode, which reads files but
# cannot write or run commands, from the repository root.
# Headless agy soft-denies any read outside the readable roots (the workspace
# and each extra dir) and ends the turn there, with exit status 0 and stdout
# holding at most a preamble. Only agy's log records the denial.
# Usage: scripts/gemini_exec.sh <prompt-file> [<extra-readable-dir>...]
set -u -o pipefail

model=gemini-4-neon-high
max_attempts=3

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

[ $# -ge 1 ] || { echo 'usage: scripts/gemini_exec.sh <prompt-file> [<extra-readable-dir>...]' >&2; exit 2; }
prompt_file=$1; shift
[ -s "$prompt_file" ] || die "prompt file missing or empty: $prompt_file"
prompt_text=$(cat "$prompt_file") || die "cannot read $prompt_file"
command -v agy >/dev/null 2>&1 || die 'agy (Antigravity CLI) not found on PATH'
repo=$(git rev-parse --show-toplevel 2>/dev/null) || die 'not inside a git repository'

add_dirs=() roots=$repo
for d in "$@"; do
  [ -n "$d" ] && [ -d "$d" ] || die "extra readable dir is not a directory: $d"
  d=$(CDPATH='' cd -P -- "$d" && pwd) || die "cannot resolve $d"
  add_dirs+=(--add-dir "$d"); roots="$roots, $d"
done
cd "$repo" || die "cannot cd to $repo"

out=$(mktemp -d "${TMPDIR:-/tmp}/gemini-exec.XXXXXX") || die 'mktemp failed'
msg="Do not run commands, edit files, or request any tool other than reading files. Read only files under these roots: $roots. A read anywhere else (including .git) is denied and ends your turn with no answer. A package or module name is not a file path: locate sources under the roots.

$prompt_text"
resume=()
attempt=0
while :; do
  attempt=$((attempt + 1))
  log="$out/cli-$attempt.log" response="$out/response-$attempt.md" err="$out/agy-$attempt.err"
  agy -p "$msg" --model "$model" --mode plan --sandbox ${add_dirs[@]+"${add_dirs[@]}"} \
    ${resume[@]+"${resume[@]}"} --log-file "$log" --print-timeout 1200s \
    < /dev/null > "$response" 2> "$err"
  rc=$?
  if ! grep -q 'Print mode: ' "$log" 2>/dev/null; then
    [ "$rc" -eq 0 ] || die "agy failed with status $rc (stderr: $err): $(tail -1 "$err")"
    die "agy wrote no 'Print mode: ' line to $log — its log format changed, so a denied tool call cannot be detected; update scripts/gemini_exec.sh (stderr: $err)"
  fi
  grep -q 'Print mode: soft-denying' "$log" || break
  [ "$attempt" -lt "$max_attempts" ] ||
    die "agy denied a tool call on all $max_attempts attempts; no answer is accepted (log: $out): $(grep -m1 'Print mode: soft-denying' "$log")"
  id=$(grep -m1 -oE 'Print mode: conversation=[0-9a-f-]+' "$log" | cut -d= -f2)
  [ -n "$id" ] ||
    die "agy denied a tool call but $log has no 'Print mode: conversation=' line — its log format changed, so the run cannot be resumed; update scripts/gemini_exec.sh"
  resume=(--conversation "$id")
  msg="Your last tool call was denied. Only reading files under the readable roots ($roots) is allowed. Do not retry it, read anything outside them, or request any other tool. Continue from where you stopped and give your complete final answer."
done

cat "$response"
echo
echo "gemini log: $out (attempts: $attempt)"
[ "$rc" -eq 0 ] || die "agy failed with status $rc (stderr: $err)"
grep -q '[^[:space:]]' "$response" ||
  die "agy produced no output (stderr: $err): $(tail -1 "$err")"
