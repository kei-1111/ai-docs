#!/usr/bin/env bash
# Lists comment lines ADDED by the staged diff, with language-aware patterns,
# for the create-commit comment-policy pass. Pure listing — the keep/delete
# judgment stays with the caller. Files of a type it has no pattern for are
# named, so that they are read by hand.
set -u

cd "$(git rev-parse --show-toplevel)" || exit 1

slash='(^|[^:])//|/\*|^[[:space:]]*\*'
hash='(^|[[:space:]])#'

found=0
unscanned=''
while IFS= read -r -d '' file; do
  case "$(git ls-files -s -- ":(literal)$file")" in 100*) ;; *) continue ;; esac
  numstat=$(git diff --staged --numstat -- ":(literal)$file")
  case "$numstat" in -*) continue ;; esac

  name=$(basename "$file" | tr '[:upper:]' '[:lower:]')
  case "$name" in
    *.kt|*.kts|*.java|*.scala|*.groovy|*.gradle) pattern=$slash ;;
    *.js|*.jsx|*.mjs|*.cjs|*.ts|*.tsx|*.mts|*.cts|*.jsonc|*.json5) pattern=$slash ;;
    *.cs|*.c|*.h|*.cc|*.cpp|*.cxx|*.hpp|*.m|*.mm|*.swift|*.go|*.rs|*.dart|*.proto) pattern=$slash ;;
    *.shader|*.hlsl|*.cginc|*.compute|*.glsl|*.vert|*.frag|*.agsl|*.metal|*.wgsl) pattern=$slash ;;
    *.scss|*.sass|*.less) pattern=$slash ;;
    *.css|*.uss) pattern='/\*|^[[:space:]]*\*' ;;
    *.php|*.tf|*.hcl) pattern="$slash|$hash" ;;
    *.sh|*.bash|*.zsh|*.fish|*.py|*.rb|*.pl|*.r|*.ps1|*.psm1) pattern="$hash|<#" ;;
    *.yml|*.yaml|*.toml|*.properties|*.conf|*.cfg|*.env|*.pro|*.cmake|*.mk) pattern=$hash ;;
    makefile|dockerfile|*.dockerfile|gemfile|podfile|fastfile|codeowners|cmakelists.txt) pattern=$hash ;;
    .gitignore|.gitattributes|.gitmodules|.dockerignore|.editorconfig) pattern="$hash|^[[:space:]]*;" ;;
    *.ini) pattern="$hash|^[[:space:]]*;" ;;
    *.html|*.htm|*.md|*.xml|*.svg|*.xaml|*.uxml|*.plist|*.csproj|*.props|*.targets) pattern='<!--' ;;
    *.vue|*.svelte|*.astro|*.mdx) pattern="$slash|<!--" ;;
    *.sql|*.lua|*.hs) pattern='(^|[[:space:]])--' ;;
    *.bat|*.cmd) pattern='^[[:space:]]*(::|@?[Rr][Ee][Mm]([[:space:]]|$))' ;;
    *.json|*.txt|*.csv|*.tsv|*.lock|license) continue ;;
    *.meta|*.unity|*.prefab|*.asset|*.mat|*.anim|*.controller|*.asmdef|*.asmref) continue ;;
    *) unscanned="$unscanned$file
"; continue ;;
  esac
  matches=$(git diff --staged --no-ext-diff --no-color -U0 -- ":(literal)$file" | sed -n '/^@@/,$p' | grep -E '^\+' | sed 's/^+//' | grep -E "$pattern" | grep -Ev '^#!')
  if [ -n "$matches" ]; then
    found=1
    printf '== %s\n' "$file"
    printf '%s\n' "$matches"
  fi
done < <(git diff --staged --name-only -z --diff-filter=ACMR)

[ "$found" -eq 0 ] && echo "no added comment lines detected"
if [ -n "$unscanned" ]; then
  echo '== not scanned (no pattern for the file type) — read these by hand'
  printf '%s' "$unscanned"
fi
exit 0
