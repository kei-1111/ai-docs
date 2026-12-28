---
name: gemini-review
description: Have Gemini (the Antigravity CLI, agy) review code changes (the current branch, committed or not, or a PR) as an independent bug-hunting reviewer. Run by an Issue's agent in its review step, or when the coordinator asks for a Gemini review ("Geminiにレビューしてもらって") — a single opinion from Gemini alone; for every model's reconciled review use cross-review.
allowed-tools: Bash(scripts/gemini_review.sh:*), Bash(./scripts/gemini_review.sh:*), Bash(git:*), Bash(gh:*), Read(*)
---

# Review by Gemini

## Task overview

Run `scripts/gemini_review.sh` to get an independent review of the current changes from Gemini,
verify every finding against the actual code, and report the verified result to whoever asked. This
skill never edits code — Gemini's review is advisory input.

## Workflow

### 1. Determine the review target

Same resolution as `codex-review` step 1. A PR is reviewed only from a clean checkout of its
head (`gh pr checkout <n>`): Gemini reads the changed files from the workspace.

### 2. Run the review harness

```bash
scripts/gemini_review.sh [-p <PR-number>] [-f "<focus>"] [-d <readable-dir>]...
```

The script owns composition and invocation: it writes the target's diff and the rule list from
`scripts/list_matching_rules.sh` to a context directory, then runs `agy` headless in plan mode —
Gemini reads files but cannot write or run commands, so everything it needs from git is in that
directory. Empty output is a failure, never "no findings". `--dry-run` prints the prompt without
calling Gemini. Add caller context the script cannot know via `-f`. Gemini reads only the
workspace, the context directory, and each `-d` directory — any other path is denied — so a
source directory outside the workspace (extracted library sources, a scratch copy) is passed
with `-d`, never named only inside the `-f` text. Always run it in the background: a run takes
minutes and can outlast a foreground command's time limit.

### 3. Verify before relaying

Same as `codex-review` step 3. Gemini favors recall — expect more findings than the other lanes,
and more that do not survive verification.

### 4. Report

Same receiver and structure as `codex-review` step 4, with **自身の見解** covering what Gemini missed.

## Argument handling

| Argument | Behavior |
|----------|----------|
| PR number / URL | Review that PR (checked out first) |
| Free-form focus (e.g. "パフォーマンス観点で") | Add as a review focus in the prompt |
| Source directory outside the workspace | Pass with `-d` |
| (none) | Review everything the current branch holds beyond origin/main, committed or not |
