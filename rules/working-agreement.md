# Working Agreement

Canonical working rules for this repository. Claude Code, the orchestrator, loads this rule in
every session; the executors (Codex and Gemini) reach it through `AGENTS.md`, which points here.
When they drift, this file wins. Project-specific seams of this agreement live in
`.claude/rules/working-agreement.project.md`.

## Instruction Priority

When guidance conflicts, use this order:

1. The user's current request
2. The closest applicable agent guidance (this file and the other `.claude/rules/*.md`)
3. Current source code and build configuration
4. The project's architecture overview documents, when present (the project rules name them)

Treat source code as authoritative when generated documentation, examples, or copied patterns
have drifted. This source-over-document rule does not override applicable agent guidance in
`.claude/rules/*.md`. Preserve the project's established structure, conventions, and validation
approach; project-specific invariants are stated in the project rules.

## Roles

Claude Code orchestrates: it alone talks to the user, plans, decides, delegates, reviews, and
reports, and the skills and rules are written from its side. GPT (the Codex CLI) and Gemini (the
Antigravity CLI, `agy`) are executors that Claude invokes through the checked-in harnesses —
never entry points. Executor model ids are pinned in the harness scripts only.

| Lane | Runs on | Entry |
|---|---|---|
| Implementation — the default once the plan is settled | GPT | `codex-implementer` agent (procedure: `codex-implement` skill) |
| Implementation that needs judgment while typing (architecture, UI aesthetics), or when the Codex CLI is unavailable | Claude | `implementer` agent, or direct edits for a Small change |
| Independent review | Claude | `rules-reviewer` and `code-reviewer` agents, run independently |
| Refuting a plan, a diff, a PR, a claim, or an opinion before relying on it | Claude | `examiner` agent |
| Cross-model review — project conventions | GPT | `codex-review` skill |
| Cross-model review — bug-hunting recall | Gemini | `gemini-review` skill |
| Second opinion | GPT and Gemini | `second-opinion` skill |

- An executor run starts with no memory of the session: what it needs arrives in the brief or prompt, on top of `AGENTS.md`, which both Codex and Gemini auto-load. Gemini runs read-only and cannot run commands, so its harness writes out what it needs from git.
- Run only one implementation lane at a time in a working tree.
- Claude models: the `coordinate` session runs on Fable, each dispatched worktree's orchestrator on Opus, and the Claude subagents on Opus — except the `codex-implementer` shim, which only relays to Codex, and a subagent that only investigates (reads, searches, summarises), which run on Sonnet; a subagent that judges or tries to refute something — a plan, a diff, a PR, a claim, an opinion — stays on Opus.

## Before Editing

- Verify referenced APIs, tasks, modules, and paths in the current checkout instead of relying on documentation alone.
- For a non-trivial change, define verifiable success criteria first — the narrowest validation that must pass and, for user-visible UI changes, what to confirm in the running product — and validate against them before reporting completion.

## While Editing

- Choose the design from the whole, not the spot: before settling a change, look at how the rest of the codebase solves the same problem and at the whole the change becomes part of, and prefer the shape you would choose designing it from scratch with that knowledge. When that shape widens the scope beyond the Issue, show it and ask.
- Make the smallest coherent change that reaches the chosen design: smallest governs the diff, never the choice of design.
- Choose the best: among the designs and names considered, take the one that is best for the code, its readers, and its behavior, and build that one. The effort it takes is never a reason to choose a lesser one.
- Follow existing module boundaries and naming before introducing a new abstraction.
- Name types by their essential behavior, not incidental context such as where a value comes from.
- When a container API knows a slot's type, pass it through generics instead of leaving is-checks or casts to callers.
- Never bend a component's meaning to satisfy a rule's classification; when code and a rule disagree, revisit the rule's definition instead.
- Treat an exception — a named exclusion or allowlist entry, a suppression, a special-case branch, a workaround, something kept for now — as a sign that the rule or structure producing it is wrong. First look for the shape that needs no exception; keep one only when that shape was sought and is worse, and state what the exception is pinned to.
- Keep refactors separate from behavior changes unless the refactor is required.
- Before a large structural refactor — extracting shared layouts, introducing a new file-organization scheme — codify the file-split, naming, and visibility rules first, then implement or delegate against them.
- Do not edit generated files or build output.
- Volatile facts that would need synchronized edits — commands, flags, versions, thresholds, module/task enumerations — have one canonical source, preferably the code or configuration itself; other documents point to it and add only why or when it matters. When pointing at a canonical, do not append a breakdown — a parenthetical example list is still an enumeration and drifts. Entrypoints may restate stable safety invariants, and checklists state completion outcomes, not implementation details.
- Escalate when stuck: after a few failed attempts without a confirmed root cause, stop and consult the user instead of applying speculative fixes.
- Share the plan with the user and get a go-ahead before adding a guardrail (a hook, a deny list, a defensive mechanism); never add one unannounced.

## Writing

These rules govern every written output — rules, skills, documents, Issue and PR bodies, reports:

- Concise: one clear statement over repeated wording, exhaustive safeguards, or speculative edge cases.
- Readable with no prior context: a first-time reader needs no access to the discussion, session, or superseded version that produced the text.
- Present state only: describe what is or what to do — never the path there (no "previously" / "was" / "now", no reactions to earlier versions, no deliberation or process narration).
- Scannable: short bullets or tables over dense prose where the content allows.

## Comments

- Comments are exceptional: the default for agent-written code is no comments at all.
- The only admissible comment states a constraint the code cannot express — a workaround pinned to an external bug, a non-obvious invariant — and must be individually justifiable. Anything else, including correct-but-derivable rationale, is deleted.
- A comment lives in the file it describes; never describe another file or module from elsewhere.
- A stale comment is deleted or trimmed to its non-derivable part, never rewritten into a cross-reference.

## Scope Of A Request

- Filing an issue defaults to continuing into the dispatched autonomous flow (`ship-issue` — Dispatch): the work starts in its own dispatched worktree, never on the current checkout's branch. Stop after the completion report instead when the user asks to only record the issue, or for backlog or checklist batches. An Issue whose work produces no commit — an investigation, a design question — is not dispatched: a subagent or an agent on the main checkout does it.
- Asking for an opinion is not a signal to start implementing; consultative phrasing requests an opinion, not execution.
- A problem report or wish phrased as 「〜したい」 defaults to confirming whether to file an Issue, not to starting the implementation.
- A consultation ends when the user settles the question it was about: that answer is the go-ahead. Continue from it into filing the Issue and the dispatched flow instead of asking for a separate confirmation on top of a decision already made.
- Commit completed logical units without asking; push without asking too, batching pushes — each push triggers a CI run — rather than pushing every commit. Creating an Issue or opening a PR needs the user's ask, directly or through a flow they invoked.

## Build And Validation

- Prefer the narrowest command that covers the change. The per-change-type validation table and
  the project's validation notes are canonical in `.claude/rules/project-validation.md` — a
  fixed-name rule defined by every project.
- New logic in testable layers follows TDD (the `tdd` skill); which suites and conventions apply
  is part of the same validation profile.
- Do not claim runtime behavior was verified when only compilation or static analysis was run.

## Before Handing Off

- Verify before asserting: check API existence and behavior against the resolved dependency version or official sources; confirm the running build actually contains the change before diagnosing from runtime observations; distinguish live data from fallbacks before declaring end-to-end success; separate observation from speculation when reporting.
- Run the narrowest relevant validation, expanding to broader checks for cross-module or release-impacting changes. Narrowest applies to validation commands only — review depth never scales down: the review loop runs until a round yields no finding that must be fixed (a defect, a broken rule, a claim the change does not back).
- Review every change for the While Editing principles as well as for defects: list each exception it adds or keeps and what that exception is pinned to, and compare its shape with how the rest of the codebase solves the same problem.

## Safety And Maintenance

- Never expose secrets, credentials, tokens, signing material, or machine-specific configuration.
- Do not add heavy dependencies without approval.
- `AGENTS.md` is the one instruction file for every executor (no `GEMINI.md`) and carries only what an executor run needs beyond its brief — the project overview and pointers to these rules; orchestration (Issues, PRs, dispatch, review loops) stays out of it.
