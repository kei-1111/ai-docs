---
name: create-pr
description: Create a pull request via the GitHub CLI (gh) from the current branch's committed changes.
---

# Create pull request

## Task overview

Inspect the changes on the current branch, create a pull request using the GitHub CLI (gh), and
leave the self-review comments the diff calls for.

## Convention

Follow `.claude/rules/git-workflow.md` — Pull Requests (read it first):

- PR title: the corresponding Issue title verbatim (Conventional Commits format, in English)
- Branch name: derive the Issue number from `<type>/#<issue-number>` (type mapping canonical in `.claude/rules/git-workflow.md` — Branches)
- Base branch: `main`

## Workflow

1. **Compose the PR title and body**
   - Extract the Issue number from the branch name (format: `<type>/#<issue-number>`)
   - Run `gh issue view` to fetch Issue information and reuse the Issue title as the PR title
   - Build the body from `.github/PULL_REQUEST_TEMPLATE.md` (canonical): reproduce its
     headings and follow its inline comments for which optional sections apply
   - Verification shows up solely as the template's checklist states, with what could not be
     validated named under it
   - For a user-visible UI change, capture Before and After images of the affected screens by
     driving the running product (on a device, once the coordinator has handed it over), reference the image files where the template places them, and
     pass each to the repeatable `--attach` flag (`gh pr create --attach <image>`) — gh uploads
     the files and rewrites the references in place

2. **Create the pull request**
   - Run `git push -u origin <branch-name>` if needed
   - Create the PR as a draft with `gh pr create --draft`
   - Print the URL of the created PR

3. **Self-review the diff**
   - Read the diff once as its reviewer and leave a comment on each line that meets the
     self-review test in `.claude/rules/git-workflow.md` — Pull Requests, stating the constraint
     or the reason, not how it was arrived at
   - Submit them as one review so the PR gets one notification:
     `gh api repos/{owner}/{repo}/pulls/<number>/reviews --input <json>` with
     `"event": "COMMENT"` and one `comments` entry (`path`, `line`, `side: "RIGHT"`, `body`)
     per line

## Notes

- Write the body and any GitHub comments in English

## Argument handling

When an argument is provided:

- Use the argument as supplemental context for the PR body

When no argument is provided:

- Generate the body by analyzing the commit messages
