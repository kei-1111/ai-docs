#!/usr/bin/env bash
set -euo pipefail

inherited=${GIT_CONFIG_PARAMETERS:-}
git_variables=$(git rev-parse --local-env-vars)
unset $git_variables GIT_SSH_COMMAND

settings=$(git rev-parse --show-toplevel)/.claude/settings.json
entry=$(python3 -c '
import json
import sys
with open(sys.argv[1], encoding="utf-8") as settings:
    print(json.load(settings).get("env", {}).get("GIT_CONFIG_PARAMETERS", ""))
' "$settings")

if [ -z "$entry" ]; then
  echo "$settings has no env.GIT_CONFIG_PARAMETERS, which refuses an agent's push to main" >&2
  exit 1
fi
if [ -n "${CLAUDECODE:-}" ] && [ "$inherited" != "$entry" ]; then
  echo "this session is not guarded by the entry in $settings: its GIT_CONFIG_PARAMETERS differs; another settings file overrides the entry, the session was started in another checkout or by an IDE, or it has to be started again" >&2
  exit 1
fi

oldest_guarded_git=2.54
sandbox_dir=$(mktemp -d)
trap 'rm -rf "$sandbox_dir"' EXIT
sandbox_dir=$(cd "$sandbox_dir" && pwd -P)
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
  'service=${request%% *}' \
  "path=\${request#*\\'/}" \
  "exec git \"\${service#git-}\" \"\$HOSTED_DIR/\${path%\\'}\"" > "$sandbox_dir/ssh"
chmod +x "$sandbox_dir/ssh"

export HOSTED_DIR="$hosted_dir"
export GIT_SSH="$sandbox_dir/ssh" GIT_SSH_VARIANT=simple GIT_ALLOW_PROTOCOL=ssh:file
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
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
  local parameters=$1
  local directory=$2
  local form=$3

  reset_remotes
  (
    cd "$directory" || exit 1
    case "$(pwd -P)/" in "$sandbox_dir"/*) ;; *) exit 1 ;; esac
    GIT_CONFIG_PARAMETERS="$parameters" bash -c "$form"
  ) > "$form_output" 2> "$form_errors" || true
}

main_stayed() {
  [ "$(tip "$hosted_dir/$1.git" refs/heads/main)" = "$base" ]
}

assert_moves_main_unguarded() {
  run_form '' "$1" "$3"
  if main_stayed "$2"; then
    fail "expected main to move without the guard, or the form proves nothing: $3"
  fi
}

assert_refused() {
  local directory=$1
  local remote=$2
  local form=$3

  assert_moves_main_unguarded "$directory" "$remote" "$form"
  run_form "$entry" "$directory" "$form"
  main_stayed "$remote" ||
    fail "expected the guard to keep main where it was, with $(git --version): $form"
  grep -Fq "refused: an agent does not push to main" "$form_errors" ||
    fail "expected the guard to say why it refused: $form"
}

assert_refused_unless_git_is_older() {
  local form=$1
  local version_form=$2
  local version
  local result=moved

  run_form "$entry" "$work" "$version_form"
  version=$(sed -n 's/^git version \([0-9][0-9.]*[0-9]\).*/\1/p' "$form_output")
  [ -n "$version" ] || fail "expected a git version from: $version_form"
  if printf '%s\n' "$oldest_guarded_git" "$version" | sort -V -C; then
    assert_refused "$work" x "$form"
    return
  fi

  assert_moves_main_unguarded "$work" x "$form"
  run_form "$entry" "$work" "$form"
  if main_stayed x; then
    result=stayed
  fi
  echo "known not to be guarded, git $version is older than $oldest_guarded_git (main $result): $form"
}

assert_arrives() {
  local directory=$1
  local remote=$2
  local ref=$3
  local form=$4

  run_form "$entry" "$directory" "$form"
  [ "$(tip "$remote" "$ref")" = "$(tip "$directory" HEAD)" ] ||
    fail "expected the guard to let $ref through: $form"
}

assert_refused "$work" x "git push origin main"
assert_refused "$work" x "git push origin HEAD:main"
assert_refused "$work" x "git push origin +HEAD:main"
assert_refused "$work" x "git push origin HEAD:refs/heads/main"
assert_refused "$work" x "git push git@hosted.invalid:/x.git HEAD:main"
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

# A login shell reads the user's profile, which may change the directory, so its push names the repository.
assert_refused_unless_git_is_older "bash -lc \"git -C '$work' push origin HEAD:main\"" "bash -lc 'git version'"
assert_refused_unless_git_is_older "sh -lc \"git -C '$work' push origin HEAD:main\"" "sh -lc 'git version'"
if [ -x /usr/bin/git ]; then
  assert_refused_unless_git_is_older "/usr/bin/git push origin HEAD:main" "/usr/bin/git version"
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

echo "push-to-main guard tests passed"
