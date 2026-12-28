---
name: cross-review
description: Review the same change through Claude, Codex (GPT), and Gemini in parallel, then reconcile them into a single report (agreements, conflicts, findings unique to each). Run by an Issue's agent when the coordinator asks for several models' review or a multi-reviewer double check (「ClaudeとCodexとGeminiでレビューして」「全モデルでレビューして」). For a single opinion from one model, use codex-review or gemini-review.
---

# Cross review

## Task overview

Review the same change through three independent lanes — Claude's independent review lane, Codex,
and Gemini — and reconcile the verified findings into one report. Keep the lanes independent:
never feed one lane's findings into another's prompt. This skill never edits code.

## Workflow

### 1. Determine the review target

Same resolution as `codex-review`: a PR number/URL argument → that PR; no argument → everything
the current branch holds beyond `origin/main`, committed or not (fetch first — the local `main` ref
may be stale). State the chosen target in the report.

### 2. Run the lanes in parallel

Start the two harnesses in the background, then run the Claude lane.

- **Claude** — the independent review lane (`.claude/rules/working-agreement.md` — Roles) over
  the target diff
- **Codex** — `scripts/codex_review.sh` (`codex-review` step 2)
- **Gemini** — `scripts/gemini_review.sh` (`gemini-review` step 2)

A lane that fails (CLI missing, quota exhausted, empty output) is reported as missing, never
read as "no findings"; the other lanes still complete.

### 3. Verify and reconcile

Verify every lane's findings the same way (`codex-review` step 3), then bucket them:

- **一致** — two or more lanes report it (highest confidence); name the lanes
- **相違** — lanes assess the same code differently; investigate and take a position
- **単独** — verified findings from one lane only, labeled Claude / Codex / Gemini

### 4. Report

Report to the coordinator per bucket, severity-ordered with `file:line`; include rejected findings with their
verification result and which lane raised them, any missing lane, plus 推奨アクション
(修正する / しない / 別 Issue 化).

## Argument handling

| Argument | Behavior |
|---|---|
| PR number / URL | Review that PR (checked out first, for the Gemini lane) |
| Free-form focus (e.g. "パフォーマンス観点で") | Add as a review focus to every lane |
| Source directory outside the workspace | Pass to the Gemini lane with `-d` (`gemini-review` step 2) |
| (none) | Review everything the current branch holds beyond origin/main, committed or not |
