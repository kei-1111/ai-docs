---
name: second-opinion
description: Ask GPT (the Codex CLI) and Gemini (the Antigravity CLI) in parallel for a second opinion on the current discussion — implementation approach, written code, or design decision — and compare their views with Claude's. Used by the coordinator, for a decision of its own or when the user asks for a second opinion, "look at this from another angle", another agent's or model's take (「別エージェントにも聞いてほしい」「GPTとGeminiの意見も聞いて」), or names one model (「Codexの意見も聞いてみて」「Geminiに聞いて」) — then ask that model only. An Issue's agent that is unsure of a design sends a `QUESTION` instead.
allowed-tools: Bash(scripts/codex_exec.sh:*), Bash(./scripts/codex_exec.sh:*), Bash(scripts/gemini_exec.sh:*), Bash(./scripts/gemini_exec.sh:*), Read(*), Write
---

# Second opinion

## Task overview

Forward the current question to GPT and Gemini in non-interactive, read-only mode, then put
their views next to Claude's own so the coordinator can decide. This skill never edits code —
both responses are advisory input. When the user names one model, ask only that one.

## Workflow

### 1. Compose one prompt

Both CLIs open a fresh session that does not see this conversation, so write one
self-contained prompt file, shared by both models:

- **Background**: what is being designed / built / discussed
- **Concrete subject**: the implementation idea, the file/diff under review, or the open question
- **What kind of input is wanted**: e.g. "are there pitfalls?", "would another approach be cleaner?"
- **Constraints**: relevant project rules (`.claude/rules/*`) when material to the question —
  both models auto-load `AGENTS.md`, nothing else

Name files by path; both models read the workspace themselves, so do not paste large file
contents. Gemini cannot run commands: anything it needs from git (a diff, a log) goes into a
file — in a temp directory passed as an extra readable directory — not a command to run.
Gemini reads only the workspace and the extra readable directories: any other path it needs
(extracted library sources, a scratch copy) is passed as an extra readable directory, never
named only in the prompt.

### 2. Ask both in parallel

Run both in the background at once; both runners are read-only and pin their model:

```bash
scripts/codex_exec.sh <prompt-file>
scripts/gemini_exec.sh <prompt-file> [<extra-readable-dir>...]
```

A model that fails (CLI missing, quota exhausted, empty output) is reported as unavailable,
never silently dropped; the other's answer still stands.

### 3. Verify and compare

- **Verify before relaying.** Cross-check every concrete assertion (API behavior, file contents,
  line numbers) before presenting it as fact.
- Distill each view — key recommendations, risks raised, alternatives suggested.
- Compare the three: where GPT and Gemini agree, where they differ, and what Claude sees that
  both missed.

### 4. Conclude

- **GPT の見解**: 3–5 bullets
- **Gemini の見解**: 3–5 bullets
- **Claude の見解**: 3–5 bullets, naming agreements and disagreements with each
- **推奨アクション**: apply / discuss further / ignore

## Notes

- **Boundary**: this skill relays a free-form question; for a structured review of code changes
  use `codex-review`, `gemini-review`, or `cross-review`.

## Arguments

| Argument | Example | Behavior |
|----------|---------|----------|
| Free-form question | `Is this MVI design OK?` | Compose background context, then ask both models |
| Free-form with file references | `Look at SomeScreen.kt and suggest improvements` | Both models read the named files themselves |
| A named model | `Geminiに聞いて` | Ask that model only |
