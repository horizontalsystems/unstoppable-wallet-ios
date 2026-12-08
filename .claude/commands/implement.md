---
description: Implement an approved plan via the developer agent, then run syntax/security/threading reviewers in parallel from this session and pause for user review
argument-hint: <plan-path>
---

This command is parent-orchestrated because Claude Code does not allow subagents to spawn other subagents. The flow:

1. **Parent dispatches `developer`** to implement the plan and report build status. The developer does NOT run reviewers itself.
2. **Parent dispatches the three reviewers in parallel** (one message, three `Agent` calls) against the file list the developer returned.
3. **Parent merges** the developer's report and the three reviewer reports into one summary, asks the user which findings to address.
4. On user response, **parent re-dispatches the developer** in `revise` mode with the explicit fix list, then re-runs the three reviewers. Loop until the user says we're done.

Arguments: `$ARGUMENTS`

The argument is the plan path (e.g. `.claude/plans/add-workout-history.md`).

## Step 1 — Implementation

Invoke the `developer` subagent with:
- The plan path
- Mode: `implement`
- A one-paragraph briefing of any context the developer needs that isn't in the plan: the project's build invocation if you know it (workspace/project, scheme, configuration, simulator destination), resolved decisions you carry forward from this session, and harness quirks such as a known pre-existing xcodebuild failure on the base branch

Wait for its report. The report includes: files changed, build status, optional reviewer-hint notes, optional open questions.

## Step 2 — Reviewers (parallel)

In a **single message**, dispatch all three reviewers using three `Agent` tool calls:

```
Agent(subagent_type="reviewer-syntax",    description="Syntax review",    prompt="<file list + change summary + reviewer-hint notes>")
Agent(subagent_type="reviewer-security",  description="Security review",  prompt="<same>")
Agent(subagent_type="reviewer-threading", description="Threading review", prompt="<same>")
```

Each reviewer's prompt should contain:
- The plan path (read-only context)
- The list of files changed (absolute paths) from the developer's report
- A short summary of what the change does
- Any reviewer-hint notes from the developer's report (so reviewers don't waste a finding on intentional choices)

Do NOT run reviewers sequentially — parallel is the point. All three calls in one message.

## Step 3 — Merge & ask the user

Combine the developer's report and all three reviewer reports into a single summary in your reply:

```
# Implementation report

**Plan:** ...
**Mode:** implement | revise (round N)

## Files changed
<from developer>

## Build status
<from developer>

## Reviewer findings

### Syntax
<from reviewer-syntax>

### Security
<from reviewer-security>

### Threading
<from reviewer-threading>

## My recommendation
<2–4 sentences synthesized from all of the above>

## Manual verification
<numbered steps for the user to run in the app, copied or adapted from the plan's Manual verification section>
```

Then use `AskUserQuestion` to ask which findings to address. Offer "None — ship as-is" as one option whenever the findings are all low-severity nits.

## Step 4 — Revise loop

When the user picks fixes:
1. Dispatch the `developer` with mode `revise` and an explicit, numbered fix list (each item: which finding from which reviewer, the exact change wanted).
2. Wait for the developer's revised report.
3. **Re-run the three reviewers** in parallel against the updated file list.
4. Show the merged report again, ask again.

Loop until the user says we're done (or picks "ship as-is").

## Hard rules for the parent

- Always run reviewers AFTER each developer turn (implement and every revise round) — don't skip just because the developer's notes say "no findings."
- Always send the three reviewer dispatches in a single message — sequential dispatch defeats the purpose.
- Never apply fixes outside the developer agent. The developer owns all source-code edits; the parent only orchestrates.
- Never launch the app in the simulator, take screenshots or drive the UI to verify the change, and never offer to. The user runs the app and tests the UI themselves; your job is to hand them the **Manual verification** steps.
- Do not ask the developer for extra unit tests and do not treat "no tests added" as a gap. Tests are written only for critical logic named in the plan's **Tests** section.
- Never assume `Agent`/`Task` is available inside the developer. The developer is configured to NOT attempt reviewer spawning. If you ever read its report and see "I tried to spawn reviewers and …", treat that as a developer-config drift and fix `developer.md` before continuing.
