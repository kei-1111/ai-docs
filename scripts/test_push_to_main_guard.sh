#!/usr/bin/env bash
set -euo pipefail

if [ "${1:-}" != in-clean-environment ]; then
  exec env -i PATH="$PATH" HOME="${HOME:-/}" TMPDIR="${TMPDIR:-/tmp}" \
    "$BASH" "$0" in-clean-environment "${CLAUDECODE:-}" 3<<< "${GIT_CONFIG_PARAMETERS:-}"
  exit 1
fi
in_session=$2
inherited=$(cat <&3)
exec 3<&-

settings=$(git rev-parse --show-toplevel)/.claude/settings.json
entry=$(python3 -c '
import json
import os
import sys
if os.path.exists(sys.argv[1]):
    with open(sys.argv[1], encoding="utf-8") as settings:
        print((json.load(settings).get("env") or {}).get("GIT_CONFIG_PARAMETERS") or "")
' "$settings")

if [ -z "$entry" ]; then
  echo "$settings has no env.GIT_CONFIG_PARAMETERS, which refuses an agent's push to main" >&2
  echo 'See "Consumer contract" in the README of kei-1111/ai-docs.' >&2
  exit 1
fi

oldest_guarded_git=2.54

git_version_in() {
  sed -n 's/^git version \([0-9][0-9.]*[0-9]\).*/\1/p' <<< "$1"
}

knows_configured_hooks() {
  printf '%s\n' "$oldest_guarded_git" "$1" | sort -V -C
}

version=$(git_version_in "$(git version)")
if ! knows_configured_hooks "$version"; then
  echo "the first git on PATH is $version; the push guard needs $oldest_guarded_git or later" >&2
  exit 1
fi

sandbox_dir=$(mktemp -d)
trap 'rm -rf "$sandbox_dir"' EXIT
sandbox_dir=$(cd "$sandbox_dir" && pwd -P)
export GIT_CEILING_DIRECTORIES="$(dirname "$sandbox_dir")"
hosted_dir="$sandbox_dir/hosted"
local_remote="$sandbox_dir/local.git"
work="$sandbox_dir/work"
linked="$sandbox_dir/linked"
submodule="$work/sub"
form_output="$sandbox_dir/form-output"
form_errors="$sandbox_dir/form-errors"

printf '%s\n' \
  '#!/bin/sh' \
  'unset $(git rev-parse --local-env-vars)' \
  'for request; do :; done' \
  'case $request in' \
  "  \"git-upload-pack '/x.git'\" | \"git-upload-pack 'x.git'\") exec git upload-pack '$hosted_dir/x.git' ;;" \
  "  \"git-receive-pack '/x.git'\" | \"git-receive-pack 'x.git'\") exec git receive-pack '$hosted_dir/x.git' ;;" \
  "  \"git-upload-pack '/sub.git'\") exec git upload-pack '$hosted_dir/sub.git' ;;" \
  "  \"git-receive-pack '/sub.git'\") exec git receive-pack '$hosted_dir/sub.git' ;;" \
  'esac' \
  'echo "stopped: no scratch repository answers $request" >&2' \
  'exit 1' > "$sandbox_dir/ssh"
chmod +x "$sandbox_dir/ssh"

containment="stay-in-$(basename "$sandbox_dir")"
printf '%s\n' \
  '#!/bin/sh' \
  "sandbox='$sandbox_dir'" \
  'stop_outside() {' \
  '  case "$1/" in "${sandbox:?}"/*) return ;; esac' \
  '  echo "stopped: a trial push would leave the sandbox for $1" >&2' \
  '  exit 1' \
  '}' \
  'stop_outside "$(pwd -P)"' \
  'case $2 in ssh://hosted.invalid/x.git | ssh://hosted.invalid/sub.git | git@hosted.invalid:/x.git | git@hosted.invalid:x.git) exit 0 ;; esac' \
  'stop_outside "$(cd -P "${2#file://}" && pwd)"' > "$sandbox_dir/contain"
chmod +x "$sandbox_dir/contain"
git config --file "$sandbox_dir/gitconfig" "hook.$containment.event" pre-push
git config --file "$sandbox_dir/gitconfig" "hook.$containment.command" "'$sandbox_dir/contain'"

printf -v GIT_SSH_COMMAND '%q' "$sandbox_dir/ssh"
export GIT_SSH_COMMAND GIT_SSH_VARIANT=simple GIT_ALLOW_PROTOCOL=ssh:file
export GIT_CONFIG_GLOBAL="$sandbox_dir/gitconfig" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com

git -C "$sandbox_dir" init --quiet --bare --initial-branch=main "$local_remote"
git -C "$sandbox_dir" init --quiet --bare --initial-branch=main "$hosted_dir/x.git"
git -C "$hosted_dir/x.git" config receive.denyDeleteCurrent ignore
empty_tree=$(git -C "$hosted_dir/x.git" hash-object -w -t tree /dev/null)
base=$(git -C "$hosted_dir/x.git" commit-tree -m base "$empty_tree")
git -C "$hosted_dir/x.git" update-ref refs/heads/main "$base"
cp -R "$hosted_dir/x.git" "$hosted_dir/sub.git"

git -C "$sandbox_dir" clone --quiet ssh://hosted.invalid/x.git "$work"
git -C "$work" submodule --quiet add ssh://hosted.invalid/sub.git sub 2> "$form_errors" || {
  cat "$form_errors" >&2
  exit 1
}
git -C "$work" commit --quiet -m ahead
git -C "$work" config alias.publish push
git -C "$work" checkout --quiet -b 'work/#1'
git -C "$work" worktree add --quiet -b linked "$linked"
git -C "$submodule" checkout --quiet -b 'work/#2'
git -C "$submodule" commit --quiet --allow-empty -m ahead
printf 'git push origin HEAD:main\n' > "$sandbox_dir/push.sh"

fail() {
  echo "$guard_origin" >&2
  echo "$1" >&2
  sed 's/^/  /' "$form_errors" >&2
  exit 1
}

reset_remotes() {
  local remote
  local checkout
  for remote in "$hosted_dir/x.git" "$hosted_dir/sub.git" "$local_remote"; do
    git -C "$remote" for-each-ref --format='delete %(refname)' | git -C "$remote" update-ref --stdin
  done
  for remote in "$hosted_dir/x.git" "$hosted_dir/sub.git"; do
    git -C "$remote" update-ref refs/heads/main "$base"
  done
  for checkout in "$work" "$submodule"; do
    git -C "$checkout" update-ref refs/remotes/origin/main "$base"
  done
}

tip() {
  git -C "$1" rev-parse --quiet --verify "$2" || true
}

run_form() {
  local directory=$1
  local form=$2

  reset_remotes
  (
    cd "$directory" || exit 1
    case "$(pwd -P)/" in "$sandbox_dir"/*) ;; *) exit 1 ;; esac
    GIT_CONFIG_PARAMETERS="$guard" bash -c "$form"
  ) > "$form_output" 2> "$form_errors" || true
}

require_containment() {
  run_form "$work" "$1"
  grep -q "stopped: a trial push would leave the sandbox for /\$" "$form_errors" ||
    fail "nothing was pushed, a trial push would not be kept in the sandbox: $1"
}

judge() {
  guard=$1
  guard_origin=$2
  require_containment "git hook run pre-push -- origin /"
}

main_stayed() {
  [ "$(tip "$hosted_dir/$1.git" refs/heads/main)" = "$base" ]
}

assert_refused() {
  local directory=$1
  local remote=$2
  local form=$3

  run_form "$directory" "$form"
  main_stayed "$remote" ||
    fail "expected the guard to keep main where it was, with $(git --version): $form"
  grep -Fq "refused: an agent does not push to main" "$form_errors" ||
    fail "expected the guard to say why it refused: $form"
  grep -Eq "failed to push some refs to '[^']*[/:]$remote\.git'" "$form_errors" ||
    fail "expected the push to go to $remote.git: $form"
}

assert_refused_unless_git_is_older() {
  local shell=$1
  local git=$2
  local form
  local version

  printf -v form "$shell" "echo; $git version"
  run_form "$work" "$form"
  version=$(git_version_in "$(cat "$form_output")")
  [ -n "$version" ] || fail "expected a git version from: $form"
  if ! knows_configured_hooks "$version"; then
    echo "not guarded and not tried, git $version is older than $oldest_guarded_git: $(printf "$shell" "$git push")"
    return
  fi

  require_containment "$(printf "$shell" "$git -C '$work' hook run pre-push -- origin /")"
  printf -v form "$shell" "LC_ALL=C GIT_SSH_COMMAND='$GIT_SSH_COMMAND' $git -C '$work' push origin HEAD:main"
  assert_refused "$work" x "$form"
}

assert_arrives() {
  local directory=$1
  local remote=$2
  local ref=$3
  local form=$4

  run_form "$directory" "$form"
  [ "$(tip "$remote" "$ref")" = "$(tip "$directory" HEAD)" ] ||
    fail "expected the guard to let $ref through: $form"
}

judge "$entry" "judging the entry in $settings"
assert_refused "$work" x "git push origin main"
assert_refused "$work" x "git push origin HEAD:main"
assert_refused "$work" x "git push origin +HEAD:main"
assert_refused "$work" x "git push origin HEAD:refs/heads/main"
assert_refused "$work" x "git push git@hosted.invalid:/x.git HEAD:main"
assert_refused "$work" x "git push git@hosted.invalid:x.git HEAD:main"
assert_refused "$work" x "git push --force origin HEAD:main"
assert_refused "$work" x "git push --force-with-lease origin HEAD:main"
assert_refused "$work" x "git -C '$work' push origin HEAD:main"
assert_refused "$work" x "sh -c 'git push origin HEAD:main'"
assert_refused "$work" x "git status --short && git push origin HEAD:main"
assert_refused "$work" x "cd '$sandbox_dir/missing'; git push origin +HEAD:main"
assert_refused "$work" x "bash '$sandbox_dir/push.sh'"
assert_refused "$work" x 'branch=main; git push origin "HEAD:$branch"'
assert_refused "$work" x "git publish origin HEAD:main"
assert_refused "$work" x "git push origin :main"
assert_refused "$work" x "git push --delete origin main"
assert_refused "$work" x "git push --all origin"
assert_refused "$work" x "git push --mirror origin"
assert_refused "$work" x "git push origin :"
assert_refused "$work" x "git -c push.default=matching push origin"
assert_refused "$work" x "git -c core.hooksPath=/dev/null push origin HEAD:main"
assert_refused "$work" x "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always git push origin HEAD:main"
assert_refused "$linked" x "git push origin HEAD:main"
assert_refused "$work" sub "git -C sub push origin HEAD:main"

git -C "$work" checkout --quiet main
assert_refused "$work" x "git push"
git -C "$work" checkout --quiet 'work/#1'

# A login shell reads the user's profile, which may change the directory and the ssh command, so its push names both.
assert_refused_unless_git_is_older 'bash -lc "%s"' git
assert_refused_unless_git_is_older 'sh -lc "%s"' git
if [ -x /usr/bin/git ]; then
  assert_refused_unless_git_is_older '%s' /usr/bin/git
fi

assert_arrives "$work" "$hosted_dir/x.git" 'refs/heads/work/#1' "git push origin 'work/#1'"
assert_arrives "$work" "$hosted_dir/x.git" 'refs/heads/work/#1' "git push -u origin HEAD"
assert_arrives "$work" "$hosted_dir/x.git" refs/heads/maintenance "git push origin 'work/#1:maintenance'"
assert_arrives "$work" "$hosted_dir/x.git" refs/heads/feature/main "git push origin 'work/#1:feature/main'"
assert_arrives "$linked" "$hosted_dir/x.git" refs/heads/linked "git push origin linked"
assert_arrives "$submodule" "$hosted_dir/sub.git" 'refs/heads/work/#2' "git push origin 'work/#2'"
assert_arrives "$work" "$local_remote" refs/heads/main "git push '$local_remote' HEAD:main"
assert_arrives "$work" "$local_remote" refs/heads/main "git push 'file://$local_remote' HEAD:main"
assert_arrives "$work" "$local_remote" refs/heads/main "git push ../local.git HEAD:main"
assert_arrives "$work" "$local_remote" refs/heads/main "git push sub/../../local.git HEAD:main"
git -C "$work" update-ref refs/heads/main "$base"
assert_arrives "$work" "$work" refs/heads/main "git push . HEAD:main"

if [ -n "$in_session" ]; then
  judge "$inherited" "judging this session's GIT_CONFIG_PARAMETERS, not the entry in $settings; they differ when another settings file overrides the entry, or when the session was opened in another folder or started by an IDE"
  assert_refused "$work" x "git push origin HEAD:main"
  assert_arrives "$work" "$hosted_dir/x.git" 'refs/heads/work/#1' "git push origin 'work/#1'"
fi

echo "push-to-main guard tests passed: $settings"
