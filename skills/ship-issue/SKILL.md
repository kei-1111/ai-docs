---
name: ship-issue
description: Take a GitHub Issue from its dispatched worktree to a pull request the user can decide to merge, reporting to the coordinator. Started by the coordinator's dispatch prompt (`coordinate` — Dispatch).
disable-model-invocation: true
---

# Ship issue

## Task overview

Thin orchestrator chaining `implement-issue` → `create-commit` → `create-pr`. The session that runs
it is the Issue's agent: it works in the worktree the coordinator dispatched, on `<type>/#<N>`, and
answers to the coordinator. This skill owns the ordering between the steps and how the agent works
with the coordinator — it never reimplements an inner skill's logic.

## Workflow

0. **Read the brief** — the file the prompt names. It gives the coordinator's session, the working
   folder, the decisions that bear on this Issue, and what holds only for now. Then look for work
   already done: commits beyond the branch it was cut from, uncommitted changes, a pull request, a
   plan or a saved diff in the working folder. Where there is some, the agent before this one
   stopped: work out where to go on from, and say so in a `CHECKPOINT` before going on. Whether a
   plan or a diff was accepted is a `QUESTION` when neither the brief nor the coordinator's messages
   say
1. **Implement** — run `implement-issue <N>`; its branch precondition, plan, validation, and full
   review loop all apply as written
2. **Commit** — commit the reviewed work as it stands; unrelated staged changes already there are a
   `BLOCKED`. Per logical unit: stage only that unit's files, confirm `git diff --staged` matches the
   reviewed diff (with a submodule in the change: `implement-issue` — Checkpoints), and run
   `create-commit` — repeat until everything reviewed is committed. Self-contained, cherry-pickable
   units are what keep the work reviewable and reversible. A submodule's pin moves only to a
   commit already merged into that submodule's `main`
3. **Create PR** — run `create-pr` when `implement-issue` — Checkpoints lets the PR open, on a stacked
   branch only as Working with the coordinator says; a deviation
   from the Issue is already in the Issue body (`.claude/rules/git-workflow.md` — Issues), so the PR
   Summary names it in one sentence and the report does not repeat it
4. **Report** — send the coordinator the `DONE`. It holds:
   - The PR and its head commit, the validation run against that commit, and the commit the review
     loop ended on
   - What was verified at runtime and how; what was not verified, a review lane that did not run
     included
   - The existing tests changed or deleted, by kind
   - The findings rejected, one line each
   - An implementation that went to Claude because the Codex CLI was unavailable
   - Every state changed outside the repository, and the state each shared resource is in
   - What the brief asks for besides
5. **Ready** — when the coordinator says so, mark the PR ready for review with `gh pr ready`
   (`.claude/rules/git-workflow.md` — Pull Requests)
6. **Watch** — from then on, wait on the PR (`.claude/rules/working-agreement.md` — Waiting And
   Compacting) with background commands — `gh pr checks <N> --watch` or `gh run watch <id>` for the
   checks, a shell loop over `gh` that exits on a new review, comment, or conflict — and act on each
   one's completion notice, until the branch is conflict-free, every check is green
   but one that reports the record of step 7, no requested review is still to arrive, and every
   comment a reviewer left is fixed or rejected:
   - Review comments — what a reviewer wrote in the review's own text, on lines of the diff, or in the
     PR's conversation, not what the agent's own automation posts there (a
     runtime-verification record, a report link): treat each as `implement-issue`, step 7 treats a
     finding of `codex-review`. Push the fixes together, with that of a CI failure when there is one:
     each push can bring a further review
   - CI failure: investigate it first and report it with the failing output in a `QUESTION`. A known
     infra flake (per the project CI rule, when one exists) is rerun (`gh run rerun`) only once the
     coordinator agrees
   - Conflict with `main`: report it with a `QUESTION` and
     go on only when the coordinator says to merge. Merge `main`, resolve, re-run the narrowest relevant
     validation (plus the project's app-verification skill, when one exists and code changed),
     and push. A conflict needing more than a mechanical merge — semantic choices between both
     sides — is a `QUESTION` of its own
     (`.claude/rules/working-agreement.md` — While Editing, escalate when stuck)
7. **Record** — when the project's git rules make the merge depend on a runtime-verification record
   for this PR, make it once step 6 has ended, so that no fix made there voids it. Ask for the
   shared resource it needs with a `QUESTION` that names the PR and the review comments rejected in
   step 6, each with its reason. Once the record is green, the PR gets
   no commit except the fix of a finding or a merge of `main`
8. **Report the result** — send a further `DONE` with the head commit, the state of its checks,
   the record when one is needed, and the review comments of step 6: those fixed, and those rejected,
   each with its reason. A push after it takes the PR through steps 6 to 8 again

If an inner step fails, a `BLOCKED` says what completed and what remains; when the coordinator stops
the chain, a `DONE` does.

## Working with the coordinator

The coordinator is the agent's only point of contact. The agent never asks the user: not with
`AskUserQuestion`, and not with a question left in its terminal. It writes to the session the brief
names, by `SendMessage`; the first line is the kind and the Issue number.

| Kind | Sent for | Then |
|---|---|---|
| `QUESTION` | A decision that the Issue, the rules, and the code leave open; a shape that goes beyond the Issue; a new guardrail or heavy dependency; a shared resource | Wait for the answer, going on with the work that does not depend on it |
| `BLOCKED` | Work that cannot go on: an operation refused, a precondition that does not hold | Wait |
| `CHECKPOINT` | The plan and the validated diff; where the work goes on from after a restart; a shared resource returned; a notice the project's rules ask for | The plan and the diff: as `implement-issue` — Checkpoints says. The others need no answer |
| `DONE` | The completion report (step 4); the result after the PR is marked ready (step 8); the report of further work the coordinator asked for, of a later result, or of a chain it stopped | After step 4, wait for the word to mark the PR ready; after step 8, only what the coordinator asks for remains |
| `COMPACT-READY` | A point to compact at (`.claude/rules/working-agreement.md` — Waiting And Compacting). It holds only the path of the file with what must survive | Stop; after the compaction, read that file before going on |

- No message only reports progress, and no plan or report is published as an Artifact.
- When a message arrives from another coordinator session that takes over, the agent answers to
  that one from then on.
- When there is no brief, or the session it names is not in `ListAgents`, the agent writes one line
  in its terminal saying so and stops. The sender of the message that then arrives is its
  coordinator.
- A shared resource (a test device, an emulator, a port) is used only once the coordinator has
  handed it over, in the answer that names it, and no other is touched. It is returned with a `CHECKPOINT` that says what
  state it is in.
- Working files — the plan, trials, images, saved diffs, the brief for an executor — go to the working folder the brief names.
  The agent makes no folder next to the repository, and no clone, extra worktree, or copy of the
  repository or its build products.
- An operation the brief reserves is not performed.
- On a branch cut from an unmerged PR, the agent opens its own PR only once the coordinator says that
  PR has merged and it has itself merged `main`, compiled, and run its tests again.

## Argument handling

| Argument | Behavior |
|---|---|
| Issue number | The Issue to ship, passed to `implement-issue` |
| Path | The brief (step 0) |
