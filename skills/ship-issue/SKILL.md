---
name: ship-issue
description: Take a GitHub Issue from its dispatched worktree to an opened pull request and a completion report to the coordinator. Started by the coordinator's dispatch prompt (`coordinate` — Dispatch).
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
   units are what keep the work reviewable and reversible. With a submodule in the change, its
   reviewed branch goes first, once the validated diff is accepted: push it, open its pull request in
   its own repository, and ask for the merge with a `QUESTION` that names the pull request. Once it is
   merged, point the submodule at the merge commit — validating again when that commit's tree is not
   the reviewed one — and commit that here
3. **Create PR** — run `create-pr` when `implement-issue` — Checkpoints lets the PR open, on a stacked
   branch only as Working with the coordinator says; a deviation
   from the Issue is already in the Issue body (`.claude/rules/git-workflow.md` — Issues), so the PR
   Summary names it in one sentence and the report does not repeat it
4. **Record** — when the project's git rules make the merge depend on a runtime-verification record
   for this PR, make it before the report. Ask for the shared resource it needs with a `QUESTION`
   that names the opened PR. Once the record is green, the PR gets no commit except the fix of a
   finding or a merge of `main`
5. **Report** — send the coordinator the `DONE`. It holds:
   - The PR and its head commit, the validation run against that commit, and the commit the review
     loop ended on
   - What was verified at runtime and how; what was not verified, a review lane that did not run
     included
   - The existing tests changed or deleted, by kind
   - The findings rejected, one line each
   - An implementation that went to Claude because the Codex CLI was unavailable
   - Every state changed outside the repository, and the state each shared resource is in
   - What the brief asks for besides
6. **Watch** — track the PR in the background with scheduled wakeups from the moment it is open
   until every check is green and the branch is conflict-free. The report waits for the
   record of step 4 when one is needed, never for CI; after it, a follow-up result that needs the
   coordinator is sent as it lands, as a further `DONE`. This watch covers CI and conflicts only; PR review comments
   enter through `triage-pr-reviews`, when the coordinator asks for it:
   - CI failure: check it first. A known infra flake (per the project CI rule, when one
     exists) is rerun; a code-caused failure is investigated and reported with the failing output in a
     `QUESTION`
   - Conflict with `main`: report it with a `QUESTION` and
     go on only when the coordinator says to merge. Merge `main`, resolve, re-run the narrowest relevant
     validation (plus the project's app-verification skill, when one exists and code changed),
     and push. A conflict needing more than a mechanical merge — semantic choices between both
     sides — is a `QUESTION` of its own
     (`.claude/rules/working-agreement.md` — While Editing, escalate when stuck)

If an inner step fails, a `BLOCKED` says what completed and what remains; when the coordinator stops
the chain, a `DONE` does.

## Working with the coordinator

The coordinator is the agent's only point of contact. The agent never asks the user: not with
`AskUserQuestion`, and not with a question left in its terminal. It writes to the session the brief
names, by `SendMessage`; the first line is the kind and the Issue number.

| Kind | Sent for | Then |
|---|---|---|
| `QUESTION` | A decision that the Issue, the rules, and the code leave open; a shape that goes beyond the Issue; a new guardrail or heavy dependency; a shared resource; the merge of a submodule's pull request | Wait for the answer, going on with the work that does not depend on it |
| `BLOCKED` | Work that cannot go on: an operation refused, a precondition that does not hold | Wait |
| `CHECKPOINT` | The plan and the validated diff; where the work goes on from after a restart; a shared resource returned; a notice the project's rules ask for | The plan and the diff: as `implement-issue` — Checkpoints says. The others need no answer |
| `DONE` | The completion report (step 5); the report of further work the coordinator asked for, of a later result, or of a chain it stopped | Only step 6 and what the coordinator asks for remain |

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
