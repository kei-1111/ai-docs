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
| Design, split, procedure — any judgment call an agent raises | Coordinator: decide and answer, with the reason |
| How the product looks or feels to its user; a shape that goes beyond the Issue's scope | User: ask, with options and a recommendation |
| Filing an Issue, merging a PR, anything that spends money or leaves the repository | User, unless they granted a standing approval for that kind of change |
| Adding a guardrail | User: ask, with options and a recommendation (`.claude/rules/working-agreement.md` — While Editing) |

A design question is settled against the user's stated principles — their standing instructions
and the project's principle documents — before it is asked; only what those leave open goes to
the user. A decision already made by the user is not asked again; a standing approval covers only the kind
of change it named.

An operation the permission system refuses is not tried in another form — another tool, a
script, a worktree agent, a subagent. The coordinator tells the user what is blocked and what it
was for.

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
  saved to a file, the snapshot of the validated diff and its tree id when there is one, and where to
  write the report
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
   Orca worktree, started from this session. The create command and the delivery check are
   canonical in `ship-issue` — Dispatch (step 0), with its `coordinated` prompt; run them from
   the main checkout and keep the worktree path and the agent's terminal handle from the
   create response. The Orca commands from then on:

   | Purpose | Command |
   |---|---|
   | See every worktree with its branch and linked Issue | `orca worktree list` |
   | Read the agent's terminal, when a message did not arrive | `orca terminal read --terminal <handle>` |
   | Write to it, when a message does not reach it | `orca terminal send --terminal <handle> --text "<message>" --enter` |
   | Wait for it to go idle | `orca terminal wait --terminal <handle> --for tui-idle --timeout-ms <ms>` |
   | Start a new agent in the worktree when its agent has exited | `orca agent launch --agent claude --model opus --worktree "path:<worktree-path>" --prompt "/ship-issue <N> coordinated" --json` |
   | Remove the worktree after the merge | `orca worktree rm --worktree "path:<worktree-path>" --delete-branch` |

   Everything an Issue needs after the dispatch — a fix, a rework, a further verification the
   coordinator asks for — goes to the agent in that Issue's worktree, where the user can watch
   it in the Orca app. The coordinator does not hand such work to a subagent of its own
   session: that runs out of the user's sight. What its subagents do is read, never change
   (Who reads what).

   The coordinator and the worktree agents talk by `SendMessage`; `ListAgents` shows an agent's
   session once it has started. The agent writes of its own accord, in the four kinds of message
   step 3 names, so the coordinator neither asks it for progress nor reads its terminal to follow
   it. The terminal is the fallback for a message that does not arrive; after writing there, read
   it back to confirm the text landed.

   An agent can stop without being able to say so: at a permission prompt, at a usage limit, after
   a crash, or because its first instruction never arrived. `ListAgents` shows whether each session
   is busy or idle. The coordinator looks at that list — a check of state, not a question about
   progress — when it reports to the user and when a shared resource or an answer has been awaited
   for long. Only where an agent is idle or gone from the list while it has work left and waits for
   nothing — no answer, no acceptance, no resource, no merge — does it read that agent's terminal.

   A relaunch returns a new terminal handle that replaces the old one; its prompt needs the same
   delivery check as the dispatch, and the new agent needs the brief.

   Before dispatching, check
   that the new Issue does not edit the same files as a worktree still in flight; when it
   does, order the two or tell both agents which one merges second (step 7).

   Start every Issue that can start; there is no cap on the number of agents. An Issue whose
   prerequisite PR is still open proceeds up to its plan checkpoint, or further while the user
   cannot merge (While the user is away). Hold one back only for a scarce shared resource (a device), the machine's load, or another worktree editing the same
   files.
3. **Brief the agent** — right after the dispatch, send the worktree agent what the Issue does
   not carry; a `coordinated` agent holds its planning until this arrives. What holds for every
   agent is kept in one file that each brief points to; the brief itself adds what is particular
   to the Issue. Together they say:
   - The coordinator is its only point of contact. The agent sends the coordinator's session a
     message by `SendMessage` whose first line is one of `QUESTION`, `BLOCKED`, `CHECKPOINT` or
     `DONE` and the Issue number; it sends none that only reports progress. It waits for the
     answer to a question, a block, and a plan checkpoint; when the change has a
     validated-diff checkpoint, it opens the PR only once that diff is accepted. It never asks the user (no `AskUserQuestion`) and never leaves
     a question in its terminal for the user to find
   - Two questions it answers in its plan, or in the completion report when the change has no
     checkpoint: which exceptions the change adds or keeps, what rule or structure produces
     each, and what the ones that stay are pinned to; and whether the shape is
     the best for the whole codebase, not only for the spot
     (`.claude/rules/working-agreement.md` — While Editing). A shape that goes beyond the Issue's
     scope comes back as a `QUESTION`, which the coordinator puts to the user
   - Shared resources (a test device, an emulator, a port): it uses one only once the coordinator
     has handed it over, asking with a `QUESTION`, and returns it with a `CHECKPOINT` that says
     what state it is in and needs no answer. While it waits for one it goes on with the work that
     does not need it
   - Operations it must not perform — whatever the user reserved for themselves, and anything
     this session was itself denied — and that an operation refused to the agent is reported as
     `BLOCKED`, never tried in another form
   - Where its working files go (Working files)
   - For an Issue stacked on an unmerged PR: the branch it was cut from, and that it opens its PR
     only once the coordinator says that branch has merged and it has itself merged `main`,
     compiled, and run its tests again
   - What the completion report contains besides the list in `ship-issue` — Report, when the Issue
     needs more
4. **Answer** — when an agent asks, check the claim against the code before deciding — a
   lookup yourself, anything that needs reading across files through an examiner; an
   agent's objection that cites the code outranks the coordinator's first read. Reply with the
   decision and its reason.
5. **Examine the plan and the validated diff** — a shape that changes late sends the review loop
   round again, so the design is judged at the two checkpoints a `coordinated` agent sends for a
   Medium or Large change (`implement-issue` — Coordinator checkpoints; a Small one has none):
   - The plan, before the agent implements it; the agent waits. The approach is judged against
     the requirement: where each piece of state lives, which way the dependencies point, whether
     an existing implementation already sets the pattern
   - The validated diff, as soon as it arrives; the agent goes on with its review and runtime
     verification meanwhile, and opens the PR once the diff is accepted. A different design is
     argued before this one is accepted. Is this the best implementation for the requirement —
     clear to read, even at the cost of more code? Smallest is not the criterion. Does it follow
     the project's existing implementations and layer conventions?

   An examiner does the reading at each checkpoint and brings back its case; the acceptance is
   the coordinator's. Answer each with an explicit acceptance, or a concrete instruction — what
   to change and why — after which the agent comes back through the same checkpoint. A plan
   that has to wait for a prerequisite PR is accepted with the start held: the answer names what
   it waits for, and the later word to start says whether the plan still holds as it is. Answer a
   plan promptly: the agent is idle until you do.

   The worktree keeps changing while the validated diff is examined, and step 6 compares against
   the diff that was accepted. So the agent saves the diff as a file before it sends the
   checkpoint, again each time it comes back, and names the path in the message; the examiner
   judges that file, not the worktree. The file is a snapshot of the whole working tree — new
   files included — through a throwaway index, so the worktree's own index stays untouched;
   `<base>` is `origin/main`, or the branch the Issue's branch was cut from while that is unmerged:

       GIT_INDEX_FILE=<scratch>/index git -C <worktree-path> add -A
       GIT_INDEX_FILE=<scratch>/index git -C <worktree-path> diff --cached --submodule=diff \
         "$(git -C <worktree-path> merge-base HEAD <base>)" > <scratch>/validated.diff
       GIT_INDEX_FILE=<scratch>/index git -C <worktree-path> write-tree

   Every diff of the change — this snapshot, the one the reviewers read, the staged one checked
   before a commit, the final one — is taken with `--submodule=diff`, which shows a submodule's
   changes in full only once they are committed there: commit them first through
   `create-commit`, on the branch of the submodule's own pull request, without pushing. What
   follows the review is in `ship-issue` — Commit.

   The message also carries the tree id the last command prints: with `git show <tree>:<path>` the
   examiner reads the code around the diff as it was. A path inside a submodule is read with
   `git -C <worktree-path>/<submodule> show <commit>:<path>`, its commit being the one
   `git ls-tree <tree> <submodule>` prints.

   The snapshot of the diff that was accepted is the one step 6 compares the final tip's diff
   against, each from its own merge-base.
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
   - A submodule's pull request merges before the report arrives, so it is refuted this way when the
     agent's `QUESTION` asks for its merge
   - A design question the review loop's findings open, or one step 5 missed, is still raised
     here — late is better than merged
   - Confirm the checks, the review loop, and the runtime verification the change type requires
     (`.claude/rules/project-validation.md`) all refer to the final tip; changes requested
     after a review converged need a fresh review of that tip. For a merge of `main` without a
     conflict, what step 7 asks for is enough

   Decide from what the examiner brings back (Who reads what). When the work falls short, send
   the agent a concrete instruction — what to change and why — and have it refuted again. A
   finding that is clear and within the Issue's scope is fixed in this PR; that a verification or
   a record has to be made again is no reason to leave it until after the merge. Only work
   that survives reaches the user, and the report says what the attempt covered and what it could
   not reach.
7. **Order the merges** — the coordinator decides the order in which open PRs merge and tells
   their agents:
   - A PR whose runtime-verification record is bound to its head commit goes first, since the
     record is expensive to make again. Once its record is green it gets no commit except the fix
     of a finding (step 6) or a merge of `main`
   - A whole-codebase rename goes after those, and its script redoes the rename on the new `main`
   - Two PRs can contradict each other without a textual conflict: one removes or hides what the
     other's new code uses. So after each merge every remaining PR merges `main`, then compiles
     and runs its tests again before its own merge is asked for. Whether its record still holds is
     the project's rule; where it does not, its agent makes the record again
8. **Report** — tell the user, per PR: the outcome, the design verdict and its reason, what
   was verified and what was not, and anything found on the side. Unless a standing approval
   covers the merge, ask for it by giving the command that merges the PR. Every other PR the
   report names has merged, merges under a standing approval, or is still in progress, and the
   report says which. Keep every question still waiting on the user in one numbered list, repeated at the end
   of each report until answered.

   Every message to the user is short: what changed since the last one, what the user has to decide or do, and
   what is blocked on them. An agent's message is not relayed — only what it changes for the
   user. No report when nothing changed for them: an acknowledgement, a step that went
   as announced.

   A question comes with the options and a recommendation, and with the image when there is one.
   Send a notification only when the user has to decide or do something, never for progress.

   A number an agent reports reaches the user only when it was counted from the record of the
   measurement. An error in an earlier report — an agent's number, or the coordinator's own
   explanation or estimate — is corrected in a report to the user as soon as it is known.
9. **Close out** — after a merge: confirm the Issue closed, have any shared resource the work
   changed restored, close the agent's session — the next Issue starts in a new one — remove the
   worktree with `orca worktree rm` once it holds no uncommitted or unpushed work, and update the
   session's notes. A side finding becomes an Issue only through step 1.

## Shared resources

A shared resource — a test device, an emulator, a port — has one holder at a time, named by the
coordinator at the moment it is free. It is never promised ahead ("use it once it is free"): two
agents would take it at once. The coordinator keeps the queue. Before a handover it checks who
holds the resource and that nothing runs on it; when it comes back, the next in the queue gets it
right away, so that it does not stand idle.

No subagent of the coordinator makes a clone, a copy, or an extra worktree of the repository; how
to read other commits and try a merge without one is canonical in the `examiner` agent file.

When the machine itself runs short:

- Disk full: stop the runs, tell the user, and give them the list of what can be deleted with the
  commands that delete it
- Memory short: fewer heavy runs at a time, in the order the coordinator sets

## Working files

Plans, examination reports, images, and trials go to a working location outside the repository,
one folder per Issue; no new folder is made next to the repository. Only a conclusion worth
keeping enters the repository — as an ADR, a document, a rule, or an Issue. When the working
location is one that can be cleared, tell the user so before they rely on a file in it.

## While the user is away

While the user cannot merge, the work goes on:

- An Issue that builds on an unmerged PR is dispatched with that PR's branch as its base
  (`--base-branch` of the create command) and goes on through implementation,
  validation, and examination. The base of its own PR is still `main`, so that PR is opened once
  the one below it has merged
- Questions are collected and put to the user in one report when they are back

## Continuity

The coordinator outlives its context window. Record in the session's persistent notes, as they
happen: each standing instruction from the user in their own words with its date, each
dispatched worktree with its Issue, PR, and tip, the merge order, each merge hold and each
held start with what lifts it, the holder and state of every shared resource, each question the
user has not answered, and each examination's verdict with what it was made on — the tip, or the plan or snapshot it read. A
user correction of how the coordinator works is recorded the moment it is given, before
continuing.

The exchanges with the agents fill the coordinator's context: each response gets slower, and old
decisions are pushed out. The coordinator cannot compact its own context, so it asks the user to:

- When: a batch of merges is in, every question the user has not answered is in the notes, no
  examination is running, and every agent that waits for an answer from the coordinator has it, or
  its question is one of those in the notes. Not before
- Before asking, it brings the notes above up to date
- With the request it gives the user the text to pass along with the compaction, saying what the
  summary has to keep
- Afterwards it reads the notes and the actual state of the worktrees and PRs again before going
  on. What the summary says about their state is not a fact until checked

## Argument handling

| Argument | Behavior |
|---|---|
| (none) | Take stock first — list the Orca worktrees, their linked Issues and open PRs, and the notes from earlier sessions — then report the state and the questions still open |
| Issue numbers | Limit the stock-take and the coordination to those Issues |
