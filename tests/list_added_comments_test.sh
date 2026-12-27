#!/usr/bin/env bash
# Tests scripts/list_added_comments.sh on staged files in a throwaway repository.
set -u

root=$(cd "$(dirname "$0")/.." && pwd) || exit 1
work=$(mktemp -d "${TMPDIR:-/tmp}/list-added-comments-test.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT

git init -q "$work" && cd "$work" || exit 1

fail=0
scan() { git add -A && "$root/scripts/list_added_comments.sh"; }
check() { # check <description> <expected line> <present|absent> <output>
  if printf '%s\n' "$4" | grep -qxF -- "$2"; then got=present; else got=absent; fi
  if [ "$got" = "$3" ]; then printf 'ok   - %s\n' "$1"
  else printf 'FAIL - %s: %s should be %s in:\n%s\n' "$1" "$2" "$3" "$4"; fail=1; fi
}
reset() { git rm -rqf --cached . >/dev/null 2>&1; find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +; }

while IFS='|' read -r file comment code; do
  reset
  printf '%s\n%s\n' "$comment" "$code" > "$file"
  out=$(scan)
  check "$file: comment listed" "$comment" present "$out"
  check "$file: code not listed" "$code" absent "$out"
done <<'CASES'
A.kt|// note|val a = "https://example.com"
A.cs|/// <summary>note</summary>|var a = "https://example.com";
A.swift|// note|let a = 1
A.go|/* note */|a := 1
A.shader|// note|#pragma vertex vert
A.hlsl|// note|#include "a.hlsl"
A.uss|/* note */|color: red;
A.uxml|<!-- note -->|<ui:UXML />
a.tsx|// note|const a = 1
a.py|# note|a = 1
a.ps1|# note|$a = 1
a.sql|-- note|select 1
a.bat|REM note|echo 1
Makefile|# note|all: build
.gitignore|# note|*.log
日本語.cs|// メモ|int a = 1;
CASES

reset
echo '% note' > a.tex
echo '{}' > a.json
printf '\000\001' > a.bin
ln -s a.json link
out=$(scan)
check 'an unknown type is named' 'a.tex' present "$out"
check 'a type without comments is not named' 'a.json' absent "$out"
check 'a binary file is not named' 'a.bin' absent "$out"
check 'a symlink is not named' 'link' absent "$out"

reset
echo '// old' > A.cs
git add -A && git -c user.name=t -c user.email=t@example.com commit -qm base
echo 'int a;' >> A.cs
out=$(scan)
check 'an existing comment is not listed' '// old' absent "$out"
check 'nothing added is reported' 'no added comment lines detected' present "$out"

[ "$fail" -eq 0 ] && echo 'list_added_comments tests passed'
exit "$fail"
