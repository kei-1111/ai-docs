#!/usr/bin/env bash
# Tests scripts/gemini_exec.sh and scripts/gemini_review.sh against a stub agy
# that imitates headless agy's log lines and soft-denied tool calls.
set -u

root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
work=$(mktemp -d "${TMPDIR:-/tmp}/gemini-harness-test.XXXXXX") || exit 1
work=$(cd "$work" && pwd -P) || exit 1
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/bin" "$work/repo/scripts" "$work/extra" "$work/tmp"
cat > "$work/bin/agy" <<'STUB'
#!/usr/bin/env bash
n=$(( $(cat "$STUB_STATE/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$STUB_STATE/count"
printf '%s\n' "$@" > "$STUB_STATE/args-$n"
log='' conv=''
while [ $# -gt 0 ]; do
  case "$1" in
    --log-file) log=$2; shift ;;
    --conversation) conv=$2; shift ;;
  esac
  shift
done
started() { echo "I1220 session.go:221] Print mode: conversation=${conv:-0a1b2c3d-0000-4000-8000-000000000001}, sending message" >> "$log"; }
deny() { echo 'I1220 tool_confirmation_manager.go:283] Print mode: soft-denying tool confirmation "ReadFile" at step 2' >> "$log"; }
case "$STUB_SCENARIO" in
  clean) started; echo 'ANSWER' ;;
  deny-then-ok)
    started
    if [ "$n" -eq 1 ]; then echo 'PREAMBLE'; deny; else echo 'RESUMED ANSWER'; fi ;;
  always-deny) started; echo 'PREAMBLE'; deny ;;
  no-print-mode) echo 'I1220 server.go:1] something else' >> "$log"; echo 'ANSWER' ;;
esac
exit 0
STUB
chmod +x "$work/bin/agy"
printf '#!/usr/bin/env bash\necho "== always loaded"\n' > "$work/repo/scripts/list_matching_rules.sh"
cp "$root/scripts/gemini_exec.sh" "$root/scripts/gemini_review.sh" "$work/repo/scripts/"
chmod +x "$work/repo/scripts/"*.sh
(
  cd "$work/repo" &&
    git init -q &&
    echo one > file.txt &&
    git add -A &&
    git -c user.name=t -c user.email=t@example.invalid commit -qm init &&
    git init -q --bare "$work/origin.git" &&
    git remote add origin "$work/origin.git" &&
    git push -q origin HEAD:refs/heads/main &&
    echo two > file.txt
) || exit 1
echo 'Review this.' > "$work/prompt.txt"

fail=0
check() { # check <description> <command...>
  if "${@:2}"; then echo "ok   - $1"; else echo "FAIL - $1"; fail=1; fi
}
run() { # run <scenario> <script> <args...>: sets $out, $status, $state
  state=$(mktemp -d "$work/state.XXXXXX")
  out=$(cd "$work/repo" && PATH="$work/bin:$PATH" TMPDIR="$work/tmp" STUB_STATE=$state STUB_SCENARIO=$1 \
    "./scripts/$2" "${@:3}" 2>&1)
  status=$?
}
has() { grep -qF -- "$1" <<<"$out"; }
attempts() { [ "$(cat "$state/count")" -eq "$1" ]; }

run clean gemini_exec.sh "$work/prompt.txt"
check 'clean run succeeds' [ "$status" -eq 0 ]
check 'clean run prints the answer' has 'ANSWER'
check 'clean run makes one attempt' attempts 1

run deny-then-ok gemini_exec.sh "$work/prompt.txt"
check 'soft-deny then success exits 0' [ "$status" -eq 0 ]
check 'resumed answer is the output' has 'RESUMED ANSWER'
check 'denied preamble is not the output' eval '! has PREAMBLE'
check 'soft-deny triggers exactly one resume' attempts 2
check 'resume continues the same conversation' \
  grep -qx '0a1b2c3d-0000-4000-8000-000000000001' "$state/args-2"

run always-deny gemini_exec.sh "$work/prompt.txt"
check 'soft-deny on every attempt fails' [ "$status" -ne 0 ]
check 'failure names the denial' has 'denied a tool call on all 3 attempts'
check 'preamble of a denied attempt is never printed' eval '! has PREAMBLE'
check 'attempts stop at three' attempts 3

run no-print-mode gemini_exec.sh "$work/prompt.txt"
check 'missing Print mode log lines fail' [ "$status" -ne 0 ]
check 'failure says the log format changed' has 'log format changed'
check 'output without Print mode lines is not accepted' eval '! has ANSWER'

run clean gemini_review.sh -d "$work/extra"
check 'review with -d succeeds' [ "$status" -eq 0 ]
check '-d is forwarded as --add-dir' \
  grep -qxF "$work/extra" <(grep -A1 -x -- '--add-dir' "$state/args-1")
check 'context dir is still readable' \
  grep -q 'gemini-review\.' <(grep -A1 -x -- '--add-dir' "$state/args-1")

run clean gemini_review.sh -d "$work/missing"
check '-d with a missing directory fails' [ "$status" -ne 0 ]

run clean gemini_review.sh -d ''
check '-d with an empty argument fails' [ "$status" -ne 0 ]

run clean gemini_review.sh -d --
check '-d followed by -- fails' [ "$status" -ne 0 ]

mkdir -p "$work/repo/sub/rel"
echo 'Relative prompt.' > "$work/repo/sub/p.txt"
state=$(mktemp -d "$work/state.XXXXXX")
out=$(cd "$work/repo/sub" && PATH="$work/bin:$PATH" TMPDIR="$work/tmp" STUB_STATE=$state STUB_SCENARIO=clean \
  ../scripts/gemini_exec.sh p.txt rel 2>&1)
status=$?
check 'relative paths from a subdirectory succeed' [ "$status" -eq 0 ]
check 'relative prompt file reaches agy' grep -qF 'Relative prompt.' "$state/args-1"
check 'relative extra dir is made absolute' \
  grep -qxF "$work/repo/sub/rel" <(grep -A1 -x -- '--add-dir' "$state/args-1")

ln -s "$work/tmp" "$work/tmplink"
state=$(mktemp -d "$work/state.XXXXXX")
out=$(cd "$work/repo" && PATH="$work/bin:$PATH" TMPDIR="$work/tmplink" STUB_STATE=$state STUB_SCENARIO=clean \
  ./scripts/gemini_review.sh 2>&1)
status=$?
ctx_root=$(grep -A1 -x -- '--add-dir' "$state/args-1" | grep 'gemini-review\.' | head -1)
check 'review through a symlinked TMPDIR succeeds' [ "$status" -eq 0 ]
check 'the prompt names the context dir by the same path as its readable root' \
  grep -qF "$ctx_root/target.diff" "$state/args-1"

run clean gemini_exec.sh "$work/prompt.txt" "$work/missing"
check 'a missing extra dir fails' [ "$status" -ne 0 ]

[ "$fail" -eq 0 ] && echo 'gemini harness tests passed'
exit "$fail"
