---
description: Build a detailed implementation plan via the team-lead architect agent (no code changes, plan-only)
argument-hint: <feature / task / bug description>
---

Invoke the `team-lead` subagent to plan the following task. The team-lead will:

1. Research the codebase using `project-explorer` subagents (Sonnet) in parallel
2. Write a detailed plan to `.claude/plans/<slug>.md`
3. Return a short summary and any open questions

The team-lead does NOT modify source code — it only produces the plan file. Plans keep unit tests to critical logic only, and describe UI checks as manual steps for the user rather than simulator runs for agents.

Task description:

$ARGUMENTS

## When the task names a GitHub issue

If the description contains an issue reference (`#1234`, a bare issue number, or an issue URL), load it before invoking the team-lead:

1. Read the issue: `gh issue view <number> --repo <owner/name> --json number,title,body,labels,url,comments`. For a bare number the repository is the one of the `origin` remote. `gh` lives in `/opt/homebrew/bin` if it is not on the PATH.
2. Fetch the private brief the `/issue` command may have saved for it, at `<project>/<platform>/<number>.md` in `horizontalsystems/artifacts`, where `<project>` is the issue's repository name and `<platform>` is `ios` here:
   `mkdir -p .claude/temp/briefs && gh api "repos/horizontalsystems/artifacts/contents/<project>/ios/<number>.md" -H "Accept: application/vnd.github.raw" > .claude/temp/briefs/<number>.md`
   If the command fails with a 404, no brief exists: the file then holds only the error text, so delete it and go on without one.
3. Pass the team-lead the issue's title, body and URL as the task description, plus the path of the brief file if there is one, plus anything else I wrote next to the issue reference.

Tell me in one line whether a brief was found.

After the team-lead returns, show me the plan summary and the path to the plan file. Do not proceed to implementation — that's a separate `/implement` step.