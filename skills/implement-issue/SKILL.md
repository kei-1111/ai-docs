---
name: implement-issue
description: Internal step of the ship-issue chain — implement a GitHub Issue on the current branch, from reading the issue to a validated working-tree change reviewed until no finding that must be fixed remains. Invoked from ship-issue, never directly.
user-invocable: false
---

# Implement issue

## Task overview

Take a GitHub Issue from number to a validated working-tree change on the current branch.
Committing and the PR are separate steps (`create-commit` / `create-pr`).

## Branch precondition

Work happens on the Issue's branch `<type>/#<issue-number>`, inside the Orca-managed worktree
created by `ship-issue`'s dispatch step.

## Workflow

1. **Fetch the issue** — `gh issue view <N>` for the title, body, and type
2. **Investigate impact** — locate the affected modules/files and every usage of what will change;
   read the nearest analogous implementation
3. **Read conventions** — the applicable `.claude/rules/*.md` (via `scripts/list_matching_rules.sh`) and the docs applicable to the touched areas, including the
   principle documents relevant to the change when the project defines them (`docs/PRODUCT.md`,
   `docs/DESIGN.md`, `docs/SECURITY.md`)
4. **Plan** — settle target files, approach, validation, and the change size (see below) before
   editing, then present the plan and continue straight from it, still asking where the Issue
   leaves something genuinely unsettled: a short prose summary for Small/Medium;
   for a Large change, an HTML page rendered from
   `references/plan-template.html` per that template's own header contract, published as an
   Artifact. With `coordinated`, a Medium or Large plan is a checkpoint (see below)
5. **Implement** — delegate execution to the implementation lane the plan calls for
   (`.claude/rules/working-agreement.md` — Roles) with the concrete plan, then review the diff
   yourself; a Small change may instead be edited directly without delegation. When the change
   adds or modifies logic in a testable layer, run this step through the `tdd` skill's
   red-green-refactor workflow instead of implementing first and testing after. The step ends with
   `update-docs` over the change, so the documents are validated and reviewed with it
6. **Validate** — run every applicable row from `.claude/rules/project-validation.md`. With
   `coordinated`, a Medium or Large validated diff is a checkpoint (see below)
7. **Review** — the same loop at every change size, ending when a round produces no finding
   that must be fixed: a defect, a broken rule, or a claim the change does not back. What the
   last round leaves below that line is fixed or declined with one line each, without another
   round — a reviewer asked to review always finds something, and fixing all of it does not
   converge.
   - Rounds: the independent review lane (`rules-reviewer` and `code-reviewer`) runs every
     round, kept independent, on the diff you hand them (with a submodule in the change:
     `coordinate`, step 5). The first round reads the whole diff; a later round reads what
     changed since the previous one and what those changes touch.
   - `codex-review` and `gemini-review` run once, on the head the Claude rounds converged on.
     A lane that fails (CLI missing, quota exhausted, empty output) is reported as missing,
     never read as "no findings", and never waited for: say so, go on, and fold its review in
     when it runs — in the PR when one is open. For a GPT-implemented change, Claude and Gemini
     are the cross-model checks; a Codex review of Codex-written code is a separate-session
     self-review — weigh it accordingly. A fix made for one of their findings is read by Claude
     — its diff, with what it touches — before the loop ends; they do not run again.
   - Per round: fix verified findings and any document a fix makes stale, then re-validate;
     record rejected ones with their verification result, and put judgment calls to the user.
   - A must-fix finding still present in the third round means the design is in question, not
     the wording: stop and consult — with `coordinated`, the coordinator — instead of looping
     further
8. **Report** — as text: open with a prose overview of what was changed and why, then changed
   files, validation results, review rounds with fixed/rejected findings, docs updated, and any
   deviation from the Issue with its reason. The HTML report belongs to the outermost `ship-issue`
   report (`references/report-template.html`) — this step never renders one

## Change size

Classify during Plan; when in doubt, pick the larger tier. The user's explicit override always wins.

| Size | Criteria |
|---|---|
| Small | The diff is explainable in one sentence — single file or equivalently narrow, no cross-module or wiring impact |
| Medium | Multi-file change contained in one module/feature, established patterns, low risk |
| Large | Cross-module, DI/navigation/build wiring, release-impacting, or the Issue leaves real ambiguity |

## Coordinator checkpoints

With `coordinated`, a coordinator session (`coordinate`) dispatched this worktree. Planning waits
for its brief, which names the session to report to and how. A Medium or Large change then sends
the coordinator two checkpoint messages:

| Checkpoint | Sent | Continues with |
|---|---|---|
| Plan — after step 4 | Approach, where each piece of state lives, files touched; for a Large change, the plan Artifact's link | Implement |
| Validated diff — after step 6 | What changed and why this shape, on which validation it stands, and the saved diff (its path and tree id: `coordinate`, step 5) | Review, without waiting — or straight to Report under `no-review` |

Implementation starts only on the coordinator's explicit acceptance of the plan — with the
start held, only on its word to start, and after merging `main` — and the PR is opened only on
that of the validated diff. A change request is carried out, re-validated where code changed, and
sent back through the same checkpoint. A Small change has no checkpoint.

## Notes

- Make the smallest coherent change; if the Issue bundles several concerns, propose splitting first
- If investigation contradicts the Issue's premise, report instead of improvising
- `references/plan-template.html` and `references/report-template.html` are one design family
  sharing the same CSS tokens (also used by `ship-issue` via a `references` symlink) — edit the
  two files together, never one alone

## Argument handling

| Argument | Behavior |
|---|---|
| Issue number / URL | Target that Issue |
| `small` / `medium` / `large` | Override the change-size classification |
| `no-review` | Skip the Review step regardless of size |
| `coordinated` | A coordinator session dispatched this worktree — see Coordinator checkpoints |
| (none) | Derive `#<N>` from the current branch name `<type>/#<N>` |
