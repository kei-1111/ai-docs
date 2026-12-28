---
name: codex-review
description: Have the OpenAI Codex CLI review code changes (working tree, branch diff, or a PR) as an independent second reviewer. Run by an Issue's agent in its review step, or when the coordinator asks for a Codex review ("Codexにレビューしてもらって") — a single opinion from Codex alone; for every model's reconciled review use cross-review.
allowed-tools: Bash(scripts/codex_review.sh:*), Bash(./scripts/codex_review.sh:*), Bash(scripts/codex_exec.sh:*), Bash(./scripts/codex_exec.sh:*), Bash(git:*), Bash(gh:*), Read(*)
---

# Review by Codex

## Task overview

Run `codex exec` in non-interactive mode to get an independent code review of the current changes, verify every finding against the actual code, and report the verified result to whoever asked. This skill never edits code — Codex's review is advisory input.

## Workflow

### 1. Determine the review target

- Argument is a PR number/URL → that PR (`gh pr view <n>`, `gh pr diff <n>`)
- No argument → uncommitted changes if any — `git status --porcelain` / `git diff --submodule=diff HEAD` plus untracked files (`git ls-files --others --exclude-standard`; their full contents are part of the target, not just the diff) — otherwise the current branch vs `main`: fetch first and diff against the remote-tracking ref (`git fetch origin main`, then `git diff --submodule=diff origin/main...HEAD`); the local `main` ref may be stale

State the chosen target explicitly in the final report.

### 2. Run the review harness

```bash
scripts/codex_review.sh [-p <PR-number>] [-f "<focus>"]
```

The script owns composition and invocation: it determines the target (given PR, else
uncommitted changes, else branch vs `origin/main`), enumerates the applicable rules with
`scripts/list_matching_rules.sh`, writes a self-contained prompt telling Codex to inspect the
diff itself and verify claims before reporting (with "no findings" explicitly allowed), and
runs it through `scripts/codex_exec.sh` (read-only, model pinned there) — reviews never get
workspace-write. Run it in the background: a run can outlast a foreground command's time
limit. `--dry-run` prints the composed prompt without calling Codex. Add caller
context that the script cannot know (e.g. what was adjudicated in earlier rounds) via `-f`.

### 3. Verify before relaying

Codex is an LLM reviewer — every finding is a hypothesis until verified:

- Read the cited code; line numbers and quoted snippets can be stale or misread
- Check whether a suggestion conflicts with `.claude/rules/*.md` or a pattern the project has deliberately established — a "fix" that undoes a sanctioned project decision is a rejection, not a finding
- A claim that does not survive verification is reported as rejected, with the verification result as the reason

### 4. Report

In the review step, the findings go into that step's round; asked for by the coordinator, the report
goes to the coordinator:

- **検証済みの指摘**: severity 順、`file:line` 付き
- **棄却した指摘**: 棄却理由(検証結果)付き
- **自身の見解**: Codex が見落とした点や同意/不同意
- **推奨アクション**: 修正する / しない / 別 Issue 化

## Argument handling

| Argument | Behavior |
|----------|----------|
| PR number / URL | Review that PR |
| Free-form focus (e.g. "パフォーマンス観点で") | Add as a review focus in the prompt |
| (none) | Review uncommitted changes, else current branch vs origin/main |
