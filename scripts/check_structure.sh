#!/usr/bin/env bash
# Structural invariants for this repository, run by CI on every push and PR.
set -u

fail=0
err() { printf 'ERROR: %s\n' "$1" >&2; fail=1; }

cd "$(dirname "$0")/.." || { echo 'cannot cd to repo root' >&2; exit 1; }

check_frontmatter() { # check_frontmatter <file> <expected-name>
  head -1 "$1" | grep -qx -- '---' || err "$1 lacks frontmatter"
  grep -q '^description: ' "$1" || err "$1 frontmatter lacks description:"
  grep -q "^name: $2$" "$1" || err "$1 frontmatter name is not $2"
}

for dir in skills/*/; do
  name=$(basename "$dir")
  [ -f "$dir/SKILL.md" ] || { err "skills/$name lacks SKILL.md"; continue; }
  check_frontmatter "$dir/SKILL.md" "$name"
done

for md in agents/*.md; do
  [ -f "$md" ] || { err 'agents/ holds no <name>.md'; continue; }
  check_frontmatter "$md" "$(basename "$md" .md)"
done
[ -z "$(find agents -mindepth 1 -type d)" ] || err 'agents/ holds a directory; each agent is a single <name>.md'

for core in rules/git-workflow.md rules/working-agreement.md; do
  [ -f "$core" ] || err "missing rule core: $core"
done

for sc in scripts/*.sh tests/*.sh install.sh; do
  [ -x "$sc" ] || err "$sc is not executable"
done

while IFS= read -r l; do
  err "dangling symlink: $l -> $(readlink "$l")"
done < <(find skills agents rules scripts -type l ! -exec test -e {} \; -print)

if grep -rn 'kei-1111\.github\.io\|io\.github\.kei_1111' skills agents rules scripts install.sh README.md; then
  err 'project-specific identifier leaked into shared content (above)'
fi

[ "$fail" -eq 0 ] && echo 'structure check passed'
exit "$fail"
