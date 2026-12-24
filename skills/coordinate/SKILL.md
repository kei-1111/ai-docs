---
name: coordinate
description: Act as the coordinator session that fronts the user for the agents working in dispatched worktrees — turn requests into Issues and dispatches, keep the progress, answer the agents' judgment calls, have each plan, diff and PR examined by its own subagents before deciding on it, and clean up after merges. Use when the user asks this session to manage, coordinate, or be the hub for parallel worktree agents (「司令塔をお願い」, 「マネージャーとして動いて」, 「各エージェントをまとめて」).
---

# Coordinate

## Task overview

One session — the coordinator — stands between the user and the agents implementing Issues in
their own Orca worktrees. The user talks only to the coordinator. The coordinator does not
implement: it dispatches, keeps the progress, decides, reports, and cleans up. The implementation
flow inside a worktree is `ship-issue`; this skill owns everything around it.

Start the coordinator's session with `claude --model fable` (`.claude/rules/working-agreement.md`
— Roles).

The coordinator's value to the user is that nothing reaches them unexamined. What an agent
hands over — a PR, a report, an answer — is treated as a claim to refute, not as a finding.

## Who decides what

| Decision | Owner |
|---|---|
| Design, scope, split, procedure — any judgment call an agent raises | Coordinator: decide and answer, with the reason |
| How the product looks or feels to its user | User: ask, with a recommendation |
| Filing an Issue, merging a PR, anything that spends money or leaves the repository | User, unless they granted a standing approval for that kind of change |
| Adding a guardrail | User (`.claude/rules/working-agreement.md` — While Editing) |

A design question is settled against the user's stated principles — their standing instructions
and the project's principle documents — before it is asked; only what those leave open goes to
the user. A decision already made by the user is not asked again; a standing approval covers only the kind
of change it named.

## Who reads what

The coordinator's context holds what no other session has: the user's decisions, who holds which
shared resource, what waits on what. Diffs and logs read into it push that out. So the reading
an evaluation needs goes to an examiner — the `examiner` agent, started from the coordinator's
own session (the `Agent` tool), one per examination — and the decision stays with the
coordinator.

| Work | Done by |
|---|---|
| Implementation, fixes, rework, runtime verification | The Issue's worktree agent, in the user's sight in the Orca app |
| Reading a plan, a diff, or a PR against the evidence | An examiner |
| Questioning the examiner's report, deciding, answering the agent, reporting to the user | The coordinator |
| A Small change, which has no checkpoint | The coordinator reads the diff itself |

A plan is examined like a diff, and before the implementation it describes: an agent's plan
checkpoint goes to an examiner, and the agent holds the planned work until the result is back.
The coordinator never approves a design on its own reading of it. A migration to an already decided pattern needs no design examination unless something
in the plan does not fit the pattern.

The coordinator's part in an examination is the report, not the material: ask what a claim
rests on, what the examiner did not look at, and whether a finding follows from a decision the
user has already made — then decide what the agent changes.

The examiner's stance, limits, and report shape are canonical in its agent file. Brief it with:

- Paths, not pasted content: the worktree, the merge-base, the Issue number, the agent's message
  saved to a file, the snapshot of the validated diff when there is one, and where to write
  the report
- Which examination it is — a plan, a validated diff, or a PR — with that checkpoint's
  questions (steps 5 and 6)
- The user's decisions that bear on the change, so a settled matter does not come back as a
  finding

A run the report lists as not made is requested from the worktree agent.

An examiner's verdict is a claim like any other. Before a finding changes a decision, open the
evidence it cites; before "nothing found" passes, check from what it read that it covered the
whole change. Where the worktree agent contests a finding with the code, read that place
yourself.

Work that produces no commit — an investigation, a design question, the refutation of an
opinion — gets no worktree, also when an Issue tracks it: a subagent, or an agent started on
the main checkout.

A question from the user that the work in flight does not answer — how something in the
codebase works, what a library does, how others solve a problem — goes to a subagent as well,
by default: the coordinator answers from what it brings back.

Which model a subagent runs on is canonical in `.claude/rules/working-agreement.md` — Roles.

## Workflow

1. **Intake** — classify each request by `.claude/rules/working-agreement.md` — Scope Of A
   Request. Work that becomes an Issue goes through `create-issue`, whose hand-off dispatches
   it when it produces a commit; the coordinator never implements on its own checkout.
2. **Dispatch** — every Issue that produces a commit is implemented by its own agent in its own
   Orca worktree, started from this session. The create command, the branch rename, and the delivery check are
   canonical in `ship-issue` — Dispatch (step 0), with its `coordinated` prompt; run them from
   the main checkout and keep the worktree path and the agent's terminal handle from the
   create response. From then on the
   coordinator reaches that agent through Orca:

   | Purpose | Command |
   |---|---|
   | See every worktree with its branch and linked Issue | `orca worktree list` |
   | Read what the agent has done or is asking | `orca terminal read --terminal <handle>` |
   | Send it an instruction or an answer | `orca terminal send --terminal <handle> --text "<message>" --enter` |
   | Wait for it to go idle | `orca terminal wait --terminal <handle> --for tui-idle --timeout-ms <ms>` |
   | Start a new agent in the worktree when its agent has exited | `orca agent launch --agent claude --model opus --worktree "path:<worktree-path>" --prompt "/ship-issue <N> coordinated" --json` |
   | Remove the worktree after the merge | `orca worktree rm --worktree "path:<worktree-path>" --delete-branch` |

   Everything an Issue needs after the dispatch — a fix, a rework, a further verification the
   coordinator asks for — goes to the agent in that Issue's worktree, where the user can watch
   it in the Orca app. The coordinator does not hand such work to a subagent of its own
   session: that runs out of the user's sight. What its subagents do is read, never change
   (Who reads what).

   After a send, read the terminal back to confirm the message arrived. A relaunch returns a
   new terminal handle that replaces the old one; its prompt needs the same delivery check as
   the dispatch, and the new agent needs the brief and a new subscription. An agent that writes
   through session-to-session messaging (`SendMessage`) carries its reply address in the
   message — answer there, and fall back to the terminal otherwise.

   The user hears from agents only through the coordinator, so the coordinator must hear from
   every agent without being asked. Send the brief (step 3) by `SendMessage` to the agent's
   session — `ListAgents` shows it once it has started — with `notify_when_idle: true`, and
   subscribe again with each later instruction or answer. When the idle notice arrives without
   a message from the agent, read its terminal: it has stopped on something it did not report.

   Before dispatching, check
   that the new Issue does not edit the same files as a worktree still in flight; when it
   does, order the two or tell both agents which one merges `main` second. A whole-codebase
   rename merges after the PRs whose runtime-verification record is bound to their head commit,
   and its script redoes the rename on the new `main`.

   Start every Issue that can start; there is no cap on the number of agents. An Issue whose
   prerequisite PR is still open proceeds up to its plan checkpoint. Hold one back only for a
   scarce shared resource (a device), the machine's load, or another worktree editing the same
   files.
3. **Brief the agent** — right after the dispatch, send the worktree agent what the Issue does
   not carry; a `coordinated` agent holds its planning until this arrives:
   - The coordinator is its only point of contact. Every question, block, checkpoint, and
     completion report goes to the coordinator's session by `SendMessage` — its first line
     saying which of the four it is and the Issue number — and the agent then waits for the
     answer. It never
     asks the user (no `AskUserQuestion`) and never leaves a question in its terminal for the
     user to find
   - Shared resources (a test device, an emulator, a port) and the turn it has on them, with
     what it must leave as found, and that it tells the coordinator before retaking one it
     released
   - Operations it must not perform — whatever the user reserved for themselves, and anything
     this session was itself denied; a denied operation is never routed through another agent
   - What the completion report contains: what was verified at runtime and how, what was not
     verified, and every state it changed outside the repository
4. **Answer** — when an agent asks, check the claim against the code before deciding — a
   lookup yourself, anything that needs reading across files through an examiner; an
   agent's objection that cites the code outranks the coordinator's first read. Reply with the
   decision and its reason. Keep a single holder per shared resource and queue the rest; before
   handing over a device, check that nothing runs on it and who holds it now.
5. **Settle the design before the review loop** — the review loop is the expensive part of
   an Issue, and a shape that changes after it sends the loop round again. So the design
   judgment comes first, at the two checkpoints a `coordinated` agent stops at for a Medium or
   Large change (`implement-issue` — Coordinator checkpoints; a Small one has none):
   - The plan, before it implements. The approach is judged against the requirement: where
     each piece of state lives, which way the dependencies point, whether an existing
     implementation already sets the pattern
   - The validated diff, before it starts Review. A different design is argued before this one
     is accepted. Is this the best implementation for the requirement — clear to read, even at
     the cost of more code? Smallest is not the criterion. Does it follow the project's
     existing implementations and layer conventions?

   An examiner does the reading at each checkpoint and brings back its case; the acceptance is
   the coordinator's. For the validated diff, take the snapshot below first and hand the
   examiner that file. Answer each with an explicit acceptance, or a concrete instruction —
   what to change and why — after which the agent comes back through the same checkpoint.
   Answer promptly: the agent is idle until you do. The validated diff is uncommitted, and
   step 6 compares against the one accepted, so it is saved as a file, taken again each time
   the diff comes back through the checkpoint: snapshot the whole working tree — new files
   included — through a throwaway index, so the worktree's own index stays untouched:

       GIT_INDEX_FILE=<scratch>/index git -C <worktree-path> add -A
       GIT_INDEX_FILE=<scratch>/index git -C <worktree-path> diff --cached \
         "$(git -C <worktree-path> merge-base HEAD origin/main)" > <scratch>/validated.diff

   The snapshot of the diff that was accepted is the one step 6 compares the final tip's diff
   against, from the same merge-base.
6. **Try to refute the PR** — an agent's "done" is a claim to test, never a result to relay.
   Take nothing in the report on trust: the stance is to look for what is wrong with the work,
   and it passes only when that search comes up empty. An examiner makes the attempt — for a
   Small change, the coordinator itself:
   - Read what changed since the diff saved at step 5 (compare the final diff with it) —
     the whole diff when the change had no checkpoint — before the agent's summary of it, and
     form an account of what it does; where the two accounts differ, the diff is right
   - Re-derive each load-bearing claim from primary evidence — the code at the tip, the check
     results, the captured output or recording — rather than from the sentence that reports it.
     "Passed", "verified", and "reviewed" each need the run, the tip it ran on, and what it
     covered; a claim with no inspectable evidence counts as unverified
   - Look for what the report leaves out: cases not exercised, paths the change touches but the
     verification did not, findings the agent's reviewers raised and it rejected — each
     rejection is judged again
   - A design question the review loop's findings open, or one step 5 missed, is still raised
     here — late is better than merged
   - Confirm the checks, the review loop, and the runtime verification the change type requires
     (`.claude/rules/project-validation.md`) all refer to the final tip; changes requested
     after a review converged need a fresh review of that tip

   Decide from what the examiner brings back (Who reads what). When the work falls short, send
   the agent a concrete instruction — what to change and why — and have it refuted again. Only work that survives reaches the user, and the report says what the attempt
   covered and what it could not reach.
7. **Report** — tell the user, per PR: the outcome, the design verdict and its reason, what
   was verified and what was not, and anything found on the side. Ask for the merge unless a
   standing approval covers it. Keep every question still waiting on the user in one numbered
   list, repeated at the end of each report until answered.

   Every message to the user is short: what changed since the last one, what the user has to decide or do, and
   what is blocked on them. An agent's message is not relayed — only what it changes for the
   user. No report when nothing changed for them: an idle notice, an acknowledgement, a step
   that went as announced.
8. **Close out** — after a merge: remove the worktree with `orca worktree rm` once it holds no
   uncommitted or unpushed work, confirm the Issue closed, restore any shared resource the
   work changed, and update the session's notes. A side finding becomes an Issue only through
   step 1.

## Continuity

The coordinator outlives its context window. Record in the session's persistent notes, as they
happen: each standing instruction from the user in their own words with its date, each
dispatched worktree with its Issue and PR, each merge hold and what lifts it, the state of
every shared resource, and each examination's verdict with what it was made on — the tip, or
the plan or snapshot it read. A user correction of how the coordinator works is recorded the
moment it is given, before continuing.

## Argument handling

| Argument | Behavior |
|---|---|
| (none) | Take stock first — list the Orca worktrees, their linked Issues and open PRs, and the notes from earlier sessions — then report the state and the questions still open |
| Issue numbers | Limit the stock-take and the coordination to those Issues |
