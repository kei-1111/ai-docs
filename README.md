# ai-docs

Shared AI-agent tooling for kei-1111's repositories: workflow skills, subagents, rule cores, and
helper scripts. "Shared" here means **cross-repository** — one canonical source consumed by
every project via git submodule (a consuming repository may also use the word shared for in-repo
module sharing; the two are unrelated).

## Roles

Work goes through a coordinator: a Claude Code session that talks to the user, files Issues,
dispatches one Claude Code agent per Issue into its own worktree, decides, and reports. The agent
plans, has the change implemented and reviewed, and answers to the coordinator. GPT (the Codex CLI)
and Gemini (the Antigravity CLI, `agy`) are executors that Claude Code invokes through the harness
scripts — GPT implements, reviews, and gives second opinions; Gemini reviews and gives second
opinions, read-only. The roles and the lane table are canonical in `rules/working-agreement.md` —
Roles.

| Surface | Read by |
|---|---|
| `skills/coordinate/`, `skills/create-issue/`, `skills/second-opinion/` | The coordinator |
| The other `skills/` | An Issue's agent |
| `agents/` | The subagents, started by either |
| `rules/` | Every Claude Code session; the executors through `AGENTS.md`'s pointers and the briefs |
| `scripts/codex_*.sh`, `scripts/gemini_*.sh` | The session that invokes the executor |
| The consumer's `AGENTS.md` | Codex and Gemini, auto-loaded when a harness invokes them |
| The consumer's `.codex/skills/` | Codex |
| The diff and rule list a `gemini_*` harness writes out | Gemini, in read-only plan mode |

## Layout

```
skills/<name>/SKILL.md    workflow skills (Agent Skills format)
agents/<name>.md          Claude Code subagents (native subagent files)
rules/*.md                project-agnostic rule cores (working-agreement, git-workflow)
scripts/*.sh              helpers for skills and agents, and the push guard check consumers run
.claude/settings.json     this repository's own settings, with the canonical push guard entry
tests/*.sh                script tests, run by CI (not linked into consumers)
install.sh                lays the consumer-side symlinks (--claude / --codex)
```

## Consuming from a project

```bash
git submodule add https://github.com/kei-1111/ai-docs.git ai-docs/shared
ai-docs/shared/install.sh --claude --codex
git add -A && git commit
```

Cloning a consumer then needs `git clone --recurse-submodules` (or `git submodule update --init`).

`install.sh --claude` creates per-skill symlinks (`.claude/skills/<name>`), per-agent symlinks
(`.claude/agents/<name>.md`), rule-core symlinks (`.claude/rules/git-workflow.md`,
`.claude/rules/working-agreement.md`), and script symlinks (`scripts/*.sh`). `--codex` links
`.codex/skills/<name>` only for the skills Codex follows while executing a brief. Project-specific
assets live outside the submodule, canonically at `ai-docs/project/` in the consumer, with their
own symlinks alongside the shared ones.

## Consumer contract

Shared content references project-specific facts only through these seams, which every
consuming repository provides:

- `.claude/rules/project-validation.md` — the per-change-type validation table and validation
  notes, with how runs share a machine and what holds on a test device where either applies (fixed
  name, always defined)
- `ai-docs/project/doc-surfaces.md` — the document-surface inventory read by `update-docs`
  (fixed name, always defined; kept outside `.claude/rules/` so it is not loaded into every
  session)
- `AGENTS.md` — the one instruction file for every executor (Codex and Gemini both auto-load
  it; no `GEMINI.md`), carrying what an executor run needs beyond its brief: the project
  overview and pointers to `.claude/rules/*.md`; orchestration (Issues, PRs, dispatch, review
  loops) stays out of it
- Principle documents (fixed names, optional, defined by each project): `docs/PRODUCT.md` —
  what the product is and its product principles; `docs/DESIGN.md` — design principles;
  `docs/SECURITY.md` — threat model. When present, `implement-issue` reads the ones relevant
  to a change before planning, and `examiner`, `rules-reviewer` and `code-reviewer` judge
  against them
- Project rule overlays (`*.project.md`) for seams of the rule cores — commit scopes,
  test-suite mapping, hooks, project invariants
- [Push guard](#push-guard) — the consumer copies `env.GIT_CONFIG_PARAMETERS` from this
  repository's `.claude/settings.json` into its own `.claude/settings.json` and calls
  `scripts/test_push_to_main_guard.sh` in its own check. With the call but no entry, the
  check fails and names the file. Without the call, nothing reports a missing entry because
  the shared layer cannot see its consumers.
- Conditional references ("when the project defines one") — e.g. a TDD rule
  (`.claude/rules/tdd.md`), architecture documents, or a project `verify-app`-style skill

A shared document must not name any other project-specific file, module, or convention.

## Push guard

- Every git command in a Claude Code session, including one typed with `!`, gets a configured
  `pre-push` hook. It refuses a push that updates or deletes `main` on a hosted repository.
  A remote that is a path on this disk passes so tests can push to scratch repositories.
- Each repository needs its own copy because Claude Code reads committed settings per
  repository and nothing here writes them.
- A consumer may append to the refusal message, for example to point to its own decision
  record. Keep the beginning, which the check looks for.
- Each change to the entry here comes with a push form in the check that the old entry
  fails. Consumers that call the check learn of the change when they move their pin.
- Run in a Claude Code session, the check also judges the value that session holds, which
  another repository's entry or another settings file may have set. It does not see git
  configuration elsewhere that disables the hook.
- The hook needs git 2.54 or later. An older git silently ignores it. The check fails if
  the first `git` on `PATH` is older. It only lists an older git found by a login shell or
  at `/usr/bin/git`.
- The check's trial pushes stay in a temporary folder: a hook of its own stops a push whose
  folder or resolved destination lies outside, and where git does not run that hook, because
  of the value judged or a login shell's profile, the check fails without running the push.
  It does not confine the value it judges, which holds a command that git runs.
- The entry applies only to a session opened at the repository root, once the folder is
  trusted. It does not reach a session opened in a subfolder. A session opened in a
  submodule needs the entry in the submodule's own repository.
- Saving a new or changed entry updates a running session. A removed entry stays in effect
  until the session restarts.
- Turning hooks off (`--no-verify`, or git configuration that disables the hook), a cleared
  environment, and anything that pushes outside `git push` get past the hook. So does
  `git push --mirror` from a repository without a local `main`, which deletes the remote's.
  The boundary is a GitHub ruleset on `main` that accepts changes only through a pull
  request. Each repository sets its own.
- `GIT_CONFIG_PARAMETERS` uses git's internal format. If a git version changes it, the
  session's git commands fail with "bogus format". Remove the entry and restart the session.

## Autonomous dispatch

These documents presume the [Orca ADE](https://www.onorca.dev/) CLI on every host. `coordinate`
dispatches each Issue that produces a commit into its own Orca-managed worktree and launches the
agent there, so the user can watch it in the Orca app.

## Editing and updating

The canonical copy lives here — never edit the files through a consumer's symlinks. A change here has
no Issue in any repository, and so no Issue's agent: the coordinator starts a subagent that implements
it in a working clone of this repository and opens the pull request, then reads the diff itself and
merges it into `main`. The branch is `<type>/<short-description>`, and the title is the Conventional
Commits line of the change.

Each move of a consumer's pin is an Issue of that consumer, the only kind of Issue a change here
leads to. The Issue says which commit the pin moves to and what the consumer adapts to it, never the
content of the change here as a specification. Its agent moves the pin as `ship-issue` — Commit says.
When the update adds or removes skills, agents, rules, or scripts, also re-run
`ai-docs/shared/install.sh --claude [--codex]`: it lays the new links and removes the ones into the
shared directory that no longer apply. Consumers pin a commit, so an upstream change never applies
silently.

Prerequisites: the `codex` CLI installed and authenticated, for the `codex-*` skills, the
`codex-implementer` agent, and `second-opinion`; the Antigravity CLI `agy` on `PATH` and signed
in once with `agy login`, for `gemini-review` and `second-opinion`. A missing CLI fails fast via
an explicit preflight check; a missing or expired authentication surfaces as a normal runtime
error instead.

`scripts/check_structure.sh` (run by CI on every push and PR) verifies the structural
invariants — skill and agent frontmatter, resolvable internal symlinks, and executable
scripts.
`tests/gemini_harness_test.sh`, also run by CI, drives the Gemini harness against a stub `agy`.
`tests/list_added_comments_test.sh`, also run by CI, checks the added-comment scan per language.
`tests/review_target_test.sh`, also run by CI, checks what the Codex and Gemini review harnesses take as
their target.
`scripts/test_push_to_main_guard.sh`, also run by CI, checks this repository's push guard.
