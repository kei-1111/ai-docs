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

Work happens on the Issue's branch `<type>/#<issue-number>`, inside the worktree the coordinator
dispatched (`coordinate` — Dispatch).

## Workflow

1. **Fetch the issue** — `gh issue view <N>` for the title, body, and type
2. **Investigate impact** — locate the affected modules/files and every usage of what will change;
   read the nearest analogous implementation. A subagent that investigates is told to read only: it
   starts no build, no test, and no script that runs one
3. **Read conventions** — the applicable `.claude/rules/*.md` (via `scripts/list_matching_rules.sh`) and the docs applicable to the touched areas, including the
   principle documents relevant to the change when the project defines them (`docs/PRODUCT.md`,
   `docs/DESIGN.md`, `docs/SECURITY.md`)
4. **Plan** — settle target files, approach, and validation before
   editing, write the plan to the working folder, and send it as a checkpoint (see below). What the
   Issue leaves genuinely unsettled is a `QUESTION`. The plan answers two questions
   (`.claude/rules/working-agreement.md` — While Editing):
   - Which exceptions does the change add or keep, what rule or structure produces each, and what
     are the ones that stay pinned to?
   - Is the shape the best for the whole codebase, not only for the spot?
5. **Implement** — delegate execution to the implementation lane the plan calls for
   (`.claude/rules/working-agreement.md` — Roles) with the concrete plan, then review the diff
   yourself; a Small change (see below) may instead be edited directly without delegation. A
   validation command handed to a lane is given in the form this session would run it in, with
   whatever the brief says to run it through: a lane does not see the brief. When the change
   adds or modifies logic in a testable layer, run this step through the `tdd` skill's
   red-green-refactor workflow instead of implementing first and testing after. The step ends with
   `update-docs` over the change, so the documents are validated and reviewed with it
6. **Validate** — run every applicable row from `.claude/rules/project-validation.md`. The
   validated diff is a checkpoint (see below)
7. **Review** — the same loop for every change, ending when a round produces no finding
   that must be fixed: a defect, a broken rule, or a claim the change does not back. What the
   last round leaves below that line is fixed or declined with one line each, without another
   round — a reviewer asked to review always finds something, and fixing all of it does not
   converge.
   - Rounds: the independent review lane (`rules-reviewer` and `code-reviewer`) runs every
     round, kept independent, on the diff you hand them (with a submodule in the change:
     Checkpoints). The first round reads the whole diff; a later round reads what
     changed since the previous one and what those changes touch.
   - `codex-review` and `gemini-review` run once, on the head the Claude rounds converged on. A
     lane the brief switches off is not run, and the PR names it as not run.
     A lane that fails (CLI missing, quota exhausted, empty output) is reported as missing,
     never read as "no findings", and never waited for: say so, go on, and fold its review in
     when it runs — in the PR when one is open. For a GPT-implemented change, Claude and Gemini
     are the cross-model checks; a Codex review of Codex-written code is a separate-session
     self-review — weigh it accordingly. A fix made for one of their findings is read by Claude
     — its diff, with what it touches — before the loop ends; they do not run again.
   - Per round: fix verified findings and any document a fix makes stale, then re-validate;
     record rejected ones with their verification result, and send judgment calls as a `QUESTION`.
     A finding that is clear and within the Issue's scope is fixed in this PR.
   - A must-fix finding still present in the third round means the design is in question, not
     the wording: stop and send a `QUESTION` instead of looping further

## Small changes

A change is **Small** when its diff is explainable in one sentence, with no cross-module or wiring
impact; when in doubt, it is not. The agent may edit it directly; every other step and checkpoint is
the same.

## Checkpoints

Two `CHECKPOINT` messages go to the coordinator (`ship-issue` — Working with the coordinator):

| Checkpoint | Carries | Then |
|---|---|---|
| Plan — after step 4 | The plan's path; in the message, whether the change is Small, the approach, where each piece of state lives, and the files touched | Wait: implementation starts only on the coordinator's explicit acceptance. When that holds the start, it starts on the later word to start, after merging `main` |
| Validated diff — after step 6 | What changed and why this shape, on which validation it stands, and the saved diff: its path and tree id | Go on with the review; the PR is opened only on the coordinator's explicit acceptance |

A change request is carried out, re-validated where code changed, and sent back through the same
checkpoint.

The worktree keeps changing while the validated diff is examined, so the diff is saved as a file
before the checkpoint is sent, again each time it comes back. The file is a snapshot of the whole
working tree — new files included — through a throwaway index, so the worktree's own index stays
untouched; `<base>` is `origin/main`, or the branch the Issue's branch was cut from while that is
unmerged:

    GIT_INDEX_FILE=<folder>/index git -C <worktree-path> add -A
    GIT_INDEX_FILE=<folder>/index git -C <worktree-path> diff --cached --submodule=diff \
      "$(git -C <worktree-path> merge-base HEAD <base>)" > <folder>/validated.diff
    GIT_INDEX_FILE=<folder>/index git -C <worktree-path> write-tree

The last command prints the tree id.

Every diff of the change — this snapshot, the one the reviewers read, the staged one checked
before a commit, the final one — is taken with `--submodule=diff`, which shows a submodule's
changes in full only once they are committed there: commit them first through `create-commit`, on
the branch of the submodule's own pull request, without pushing. What follows the review is in
`ship-issue` — Commit.

## Notes

- Make the smallest coherent change; when the Issue bundles several concerns, propose the split
  with a `QUESTION` first
- If investigation contradicts the Issue's premise, send a `QUESTION` instead of improvising

## Argument handling

| Argument | Behavior |
|---|---|
| Issue number | The Issue to implement |
