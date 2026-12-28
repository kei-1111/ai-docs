---
name: triage-pr-reviews
description: "Run by a pull request's agent when the coordinator asks for its review comments to be handled (「PR #123 のレビューコメントに対応して」). Fetches every comment, verifies each claim against the code, classifies it as fix / won't fix / separate issue, and applies the fixes. Not for reviewing code yourself, reviewing local working-tree changes, or replying to Issue comments."
---

# PR Review Triage

## Overview

Fetch every review comment on a PR, verify each one, sort it into "fix" / "won't fix" / "separate issue", and fix what needs fixing.

## Workflow

### 1. Identify the target PR

The PR number / URL argument, otherwise the PR attached to the current branch:

```bash
gh pr view [<number>] --json number,title,url,state,headRefName,baseRefName
```

No PR found is a `BLOCKED` (`ship-issue` — Working with the coordinator).

### 2. Fetch review comments

Fetch every comment source and thread-resolution state per `references/github-review-comments.md`
(canonical for the endpoints and commands). GraphQL enriches the REST inline-comment records
rather than adding a source: match a GraphQL comment `id` to the REST `node_id`, count the
comment once, and apply the containing thread's `isResolved` to it. Group comments that hit the
same file or repeat the same point.

### 3. Verify, then classify

Every comment is a hypothesis until verified — LLM bot reviewers (Copilot, claude[bot],
gemini-code-assist[bot], and any account ending in `[bot]`) frequently raise plausible but
incorrect concerns:

- Read the cited code, docs, or API; line numbers and quoted snippets can be stale or misread.
- Cross-check claims about external behavior (GitHub API, library semantics, language features) against current upstream documentation.
- Check whether the suggestion conflicts with the applicable `.claude/rules/*.md` or an established pattern in the repository — a "fix" that undoes a sanctioned decision is a rejection.
- Distinguish "actually wrong" from "could be phrased more precisely" — the latter is a stylistic preference, not a defect.

| Bucket | Criteria |
|--------|----------|
| **Fix** | The cited problem exists after verification: bug, code-quality issue, rule violation, typo |
| **Won't fix** | Verification did not confirm the problem / out of scope / an existing pattern or already-chosen alternative takes precedence |
| **Separate issue** | Verified, but a different concern from this PR's — size alone never moves a fix here |

### 4. Apply the fixes

Implement every clear-cut "fix" (a verified bug, rule violation, or typo) through the
implementation lane (`.claude/rules/working-agreement.md` — Roles), validate per `.claude/rules/project-validation.md`, commit per logical
unit, and push. A "fix" whose resolution involves a judgment call — a design choice, or a scope the comment
leaves open — goes to the coordinator as a `QUESTION` with the options, then follows the same path.
Reply to a review thread only when the coordinator asks for it.

### 5. Report

The `DONE` to the coordinator holds the count breakdown, each "fix" with what changed and where and
its commit, each "won't fix" with its verification result, and each "separate issue" candidate with
a proposed English title (`<type>: <description>`) for the coordinator to file.

## Notes

- Resolved threads are included by default so the coordinator can re-confirm them; drop them only when the coordinator says so ("skip resolved").

## Arguments

| Argument | Example | Behavior |
|----------|---------|----------|
| PR number | `432` | Target that PR |
| PR URL | `https://github.com/<owner>/<repo>/pull/432` | Extract the number from the URL |
| (none) | — | Use the PR attached to the current branch |
| Free-form instruction | "skip resolved", "bots only", "only file X" | Apply as a filter on fetch / classification |
