#!/usr/bin/env bash
set -u

root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
work=$(mktemp -d "${TMPDIR:-/tmp}/review-target-test.XXXXXX") || exit 1
work=$(cd "$work" && pwd -P) || exit 1
trap 'rm -rf "$work"' EXIT

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
REAL_GIT=$(command -v git)
export REAL_GIT

mkdir -p "$work/bin" "$work/exec" "$work/tmp"
cat > "$work/bin/git" <<'STUB'
#!/usr/bin/env bash
[[ "$PWD $*" != $FAILING_GIT ]] || exit 128
exec "$REAL_GIT" "$@"
STUB
chmod +x "$work/bin/git"
ln -s "$(git --exec-path)"/* "$work/exec/" || exit 1
ln -sf "$work/bin/git" "$work/exec/git" || exit 1

make_repository() {
  git init -q "$1" && (cd "$1" && echo one > tool.txt && git add -A && git commit -qm init)
}
add_submodule() {
  (cd "$1" && git -c protocol.file.allow=always submodule --quiet add "$2" "$3" && git commit -qm "add $3")
}

fail=0
check() {
  if "${@:2}"; then echo "ok   - $harness: $1"; else echo "FAIL - $harness: $1"; fail=1; fi
}
run() {
  out=$(cd "$repo" && TMPDIR="$work/tmp" "./scripts/${harness}_review.sh" --dry-run 2>&1)
  status=$?
}
run_failing() {
  export GIT_EXEC_PATH="$work/exec" FAILING_GIT=$1
  out=$(cd "$repo" && TMPDIR="$work/tmp" PATH="$work/bin:$PATH" "./scripts/${harness}_review.sh" --dry-run 2>&1)
  status=$?
  unset GIT_EXEC_PATH FAILING_GIT
}
has() { grep -qF -- "$1" <<<"$out"; }
context() { grep -oE '/[^ ]*/target\.diff' <<<"$out" | head -1 | sed 's|/target\.diff$||'; }
lists() {
  case "$harness" in
    codex) grep -qxF -- "path: $1" <<<"$out" ;;
    gemini) grep -qxF -- "path: $1" "$(context)/rules.txt" ;;
  esac
}
names_untracked() {
  case "$harness" in
    codex) grep -qxF -- "$1" <<<"$out" ;;
    gemini) has "$(context)/untracked.txt" && grep -qxF -- "$1" "$(context)/untracked.txt" ;;
  esac
}
target_diff() {
  local command
  case "$harness" in
    codex)
      command=$(grep -oE 'git diff --submodule=diff [0-9a-f]{40}' <<<"$out") || return 1
      (cd "$repo" && $command)
      ;;
    gemini) cat "$(context)/target.diff" ;;
  esac
}
diff_has() { grep -qxF -- "$1" <<<"$(target_diff)"; }
start_branch() {
  (cd "$repo" && git checkout -q -f -B "$1" refs/remotes/origin/main && git clean -fdq) || exit 1
}
commit_file() {
  (cd "$repo" && echo committed > "$1" && git add -- "$1" && git commit -qm "add $1") || exit 1
}

make_repository "$work/nested" && make_repository "$work/tools" && add_submodule "$work/tools" "$work/nested" nested || exit 1

for harness in codex gemini; do
  repo="$work/$harness/repo"
  mkdir -p "$repo/scripts"
  printf '#!/usr/bin/env bash\nprintf "path: %%s\\n" "$@"\n' > "$repo/scripts/list_matching_rules.sh"
  cp "$root/scripts/${harness}_review.sh" "$repo/scripts/"
  chmod +x "$repo/scripts/"*.sh
  (
    cd "$repo" &&
      git init -q &&
      echo one > edited.txt &&
      printf 'kept line %s\n' 1 2 3 4 5 > Renamed.kt &&
      git add -A &&
      git commit -qm init &&
      git init -q --bare "$work/$harness/origin.git" &&
      git remote add origin "$work/$harness/origin.git" &&
      git push -q origin HEAD:refs/heads/main
  ) || exit 1

  start_branch mixed
  commit_file Committed.kt
  echo two > "$repo/edited.txt"
  echo new > "$repo/un tracked.md"
  run
  check 'a branch with commits and uncommitted changes succeeds' [ "$status" -eq 0 ]
  check 'the committed file is listed' lists Committed.kt
  check 'the edited file is listed' lists edited.txt
  check 'the untracked file is listed' lists 'un tracked.md'
  check 'the diff shows the committed change' diff_has '+committed'
  check 'the diff shows the edited change' diff_has '+two'
  check 'the reviewer is told of the untracked file' names_untracked 'un tracked.md'

  start_branch clean
  commit_file Committed.kt
  run
  check 'a clean branch with commits succeeds' [ "$status" -eq 0 ]
  check 'the commits of a clean branch are listed' lists Committed.kt
  check 'the diff shows the commits of a clean branch' diff_has '+committed'

  start_branch main
  echo two > "$repo/edited.txt"
  run
  check 'a dirty main succeeds' [ "$status" -eq 0 ]
  check 'the edited file on main is listed' lists edited.txt
  check 'the diff shows the edit on main' diff_has '+two'

  start_branch renamed
  (cd "$repo" && git mv Renamed.kt renamed.md && git commit -qm rename) || exit 1
  run
  check 'the old path of a renamed file is listed' lists Renamed.kt
  check 'the new path of a renamed file is listed' lists renamed.md

  start_branch unchanged
  run
  check 'a branch without changes fails' [ "$status" -ne 0 ]
  check 'the failure says there is nothing to review' has 'nothing to review'

  start_branch submodule
  add_submodule "$repo" "$work/tools" 'lib/a&b' &&
    (cd "$repo" && git -c protocol.file.allow=always submodule --quiet update --init --recursive &&
      git push -q origin HEAD:refs/heads/main) || exit 1
  echo new > "$repo/lib/a&b/新しい.md"
  echo new > "$repo/lib/a&b/nested/deep.md"
  run
  check 'untracked files in submodules alone are a target' [ "$status" -eq 0 ]
  for file in 'lib/a&b/新しい.md' 'lib/a&b/nested/deep.md'; do
    check "$file is listed" lists "$file"
    check "the reviewer is told of $file" names_untracked "$file"
  done
  git -C "$repo/lib/a&b" clean -fdq
  git -C "$repo/lib/a&b/nested" clean -fdq

  start_branch failing
  commit_file Committed.kt
  while IFS='|' read -r failing message; do
    run_failing "$failing"
    check "a failing git ($failing) fails the review" [ "$status" -ne 0 ]
    check "a failing git ($failing) is named" has "ERROR: $message"
  done <<'CASES'
*/repo -c core.quotePath=false merge-base *|no merge base
*/repo -c core.quotePath=false diff *--name-only *|git diff
*/repo -c core.quotePath=false ls-files *|git ls-files failed
*/repo -c core.quotePath=false submodule *|cannot list the untracked files of the submodules
*/a&b -c core.quotePath=false ls-files *|cannot list the untracked files of the submodules
CASES
  if [ "$harness" = gemini ]; then
    run_failing '*/repo -c core.quotePath=false diff --submodule=diff *'
    check 'a failing git for target.diff fails the review' [ "$status" -ne 0 ]
    check 'a failing git for target.diff is named' has 'ERROR: git diff'
  fi
  run_failing none
  check 'the git stand-in lets everything else through' [ "$status" -eq 0 ]

  start_branch unrelated
  (cd "$repo" && git checkout -q --orphan orphan && git commit -qm orphan) || exit 1
  run
  check 'an unrelated history fails' [ "$status" -ne 0 ]
  check 'the failure names the merge base' has 'no merge base'

  start_branch offline
  commit_file Committed.kt
  git -C "$repo" remote set-url origin "$work/missing.git"
  run
  check 'a failed fetch falls back to the existing origin/main' [ "$status" -eq 0 ]
  check 'a failed fetch is warned about' has 'WARNING: git fetch origin main failed'
  check 'the commits are listed without a fetch' lists Committed.kt

  git -C "$repo" update-ref -d refs/remotes/origin/main
  run
  check 'a missing origin/main fails' [ "$status" -ne 0 ]
  check 'the failure names origin/main' has 'ERROR: no origin/main'
done

[ "$fail" -eq 0 ] && echo 'review target tests passed'
exit "$fail"
