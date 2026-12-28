---
name: ship-issue
description: Take a GitHub Issue all the way to an opened pull request — implement, update docs, commit, and create the PR in one flow. The default entry point for handling an Issue (「対応して」, 「PRまで対応して」, 「最後まで対応して」, ship this Issue).
---

# Ship issue

## Task overview

Thin orchestrator chaining `implement-issue` → `create-commit` → `create-pr` and
folding each inner skill's report into one final report. This skill owns only the ordering between
steps — it never reimplements an inner skill's logic. The chain runs through to the opened PR
without stopping for sign-off, because the PR is where the finished work is read. Pause only for a
decision no default can settle — a judgment call the review loop surfaces — and put that question
to the user directly. Started with `coordinated`, the chain belongs to a coordinator session
(`coordinate`): that question, any block, and the final report go to the coordinator instead, the
way its brief says, and the chain waits where `implement-issue` — Coordinator checkpoints says.

## Workflow

0. **Dispatch** — an Issue whose work produces no commit is not dispatched and this chain
   does not run for it (`.claude/rules/working-agreement.md` — Scope Of A Request). Otherwise:
   inside the Issue's dispatched worktree — on `<type>/#<N>`, or its
   Orca-sanitized form (`<type>-<N>`) renamed first with `git branch -m '<type>/#<N>'` —
   run the chain here; the sanitized name must never survive into commits or the PR.
   Anywhere else, hand the Issue to its own Orca-managed worktree instead of implementing
   in place — `orca worktree create --repo path:<repo-root> --name '<type>/#<N>' --issue <N>
   --no-parent --agent claude --model opus --prompt "/ship-issue <N>" --json` (from a coordinator
   session the prompt is `/ship-issue <N> coordinated`, on the re-send below too, so the agent
   knows from its first turn whom it answers to). Capture the worktree
   `path` (`result.worktree.path`) and the agent's terminal handle
   (`result.launch.outcome.handle`) from the create response itself — do not re-derive them
   afterwards via `worktree list` / `terminal list`. The CLI has no branch flag and creates
   the branch under the sanitized name, so immediately rename it to the canonical form:
   `git -C <worktree-path> branch -m '<type>/#<N>'`. Then confirm delivery:
   the initial `--prompt` can be lost when it lands before the TUI is ready, so wait with
   `orca terminal wait --terminal <handle> --for tui-idle --timeout-ms 60000`;
   a timeout while the agent is already busy on the task is the normal case — re-send via
   `orca terminal send --terminal <handle> --text "<the same prompt>" --enter`
   only when the agent sits at an idle input without the task. Report the
   created worktree and agent handle, and end — the dispatched agent runs this same skill
   inside the worktree, and progress is monitored in the Orca app.

1. **Implement** — run `implement-issue` with every argument given (Argument handling); its
   branch precondition, plan, validation, and full review loop all apply as written
2. **Commit** — commit the reviewed work as it stands; stop and ask only when unrelated staged
   changes already exist. Per logical unit: stage only that unit's files,
   confirm `git diff --staged` matches the reviewed diff (with a submodule in the change:
   `coordinate`, step 5), and run `create-commit` — repeat until everything reviewed is
   committed. With no sign-off pause in the chain, self-contained, cherry-pickable units are
   what keep the work reviewable and reversible. With a submodule in the change, its reviewed
   branch goes first, once the validated diff is accepted where that checkpoint applies: push it,
   open its pull request in its own repository, and ask whoever the chain answers to for the merge
   (with `coordinated`, a `QUESTION` that names the pull request). Once it is merged, point the
   submodule at the merged commit and commit that here
3. **Create PR** — run `create-pr`; a deviation from the Issue is already in the Issue body
   (`.claude/rules/git-workflow.md` — Issues), so the PR Summary names it in one sentence and
   the report does not repeat it
4. **Record** — when the project's git rules make the merge depend on a runtime-verification record
   for this PR, make it before the report. With `coordinated`, ask for the shared resource it
   needs with a `QUESTION` that names the opened PR, and send the completion message once the
   record is made
5. **Report** — one consolidated report, in three parts. Started with `coordinated`, only the
   text part exists and it is the completion message to the coordinator: the head commit, the
   validation run against it, what was verified at runtime and how, what was not verified, the
   existing tests changed or deleted, by kind, the findings rejected, one line each, every state
   changed outside the repository, and what the brief asks for besides; deviations from the Issue
   are already in the Issue body, and no HTML report is rendered or attached:
   - Text: open with a prose overview of what was changed and why, then changed files,
     validation results, review rounds with fixed/rejected findings, docs updated,
     commits created, and the PR URL
   - HTML: render from `references/report-template.html` (shared with `implement-issue`; its
     fixed sections carry only what opening the PR does not give), filled per the template's
     own header contract. Before sharing it, hand the rendered file — and nothing else — to
     one subagent carrying none of this session's context, told to read only that file and
     report what it could not follow, which claims it had to take on faith, and which
     statements contradict each other when combined. Fix what it names, then publish it as an
     Artifact. The template's rules are what the writer aims at; someone
     with no memory of writing the page is the only check on whether they were hit, and the
     only reader who can catch two rule-abiding sentences that cannot both be true
   - Attach: a one-line `gh pr comment` on the PR from step 3 with exactly this text:
     `Execution report for this batch (session artifact, private by default — share from the
     page menu if needed): <report URL>` — only when no published URL exists, carry the
     report's overview instead — so the execution context lives with the PR, not only in the
     session

6. **Watch** — track the PR in the background with scheduled wakeups from the moment it is open
   until every check is green and the branch is conflict-free. The step-5 report waits for the
   record of step 4 when one is needed, never for CI; after it, keep reporting follow-up results
   as they land. This watch covers CI and conflicts only; PR review comments always enter through `triage-pr-reviews`:
   - CI failure: check it first. A known infra flake (per the project CI rule, when one
     exists) is rerun; a code-caused failure is investigated and reported with the failing output
   - Conflict with `main`: with `coordinated`, report it to the coordinator with a `QUESTION` and
     go on only when it says to merge. Merge `main`, resolve, re-run the narrowest relevant
     validation (plus the project's app-verification skill, when one exists and code changed),
     and push. A conflict needing more than a mechanical merge — semantic choices between both
     sides — is a question to whoever the chain answers to
     (`.claude/rules/working-agreement.md` — While Editing, escalate when stuck)

If an inner step fails or the user stops the chain, report what completed and what remains.

## Argument handling

| Argument | Behavior |
|---|---|
| Issue number / URL | Passed through to `implement-issue` |
| `small` / `medium` / `large` / `no-review` | Passed through to `implement-issue` (size override / skip its review step) |
| `coordinated` | Passed through to `implement-issue`; a coordinator session dispatched this worktree |
| (none) | `implement-issue` derives `#<N>` from the current branch name `<type>/#<N>` |
