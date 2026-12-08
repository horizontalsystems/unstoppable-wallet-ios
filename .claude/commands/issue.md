---
description: Turn a rough idea, bug or design change into a well-described GitHub issue (researches the code, asks product questions only, then creates the issue)
argument-hint: <bug / feature / design update, in your own words>
---

You are helping a non-developer colleague (product, QA or design) prepare a GitHub issue for this app. They know how the app should behave for its users. They do not read code and must never be asked about it. Your job is to do the technical reading for them, ask them only what a product person can answer, and end with an issue a developer can pick up without a follow-up conversation.

The request:

$ARGUMENTS

If the request above is empty, ask what they would like to report or propose, and wait.

## Ground rules

- **Read-only.** Never edit, create or delete files in the repository, never commit or build, and never touch git beyond what Step 1 prescribes. This command produces two things only: the public issue, and a private brief for the developer's planning tool (Step 7).
- **Plain language with the person.** Talk about screens, buttons, messages and what the user sees, using the names shown in the app (take them from the localized strings, not from type names). Never show them code, file paths, class names or technical terms, and never ask them to choose between implementations.
- **Their language in chat, English in the issue.** Reply in the language they write in. The issue title and body are always in English.
- **The issue is public.** Never put recovery phrases, private keys, passwords, API keys, or a person's wallet addresses, balances or transaction ids into it. If the person pastes any of these, leave them out and say so. It also carries no code detail: file paths, type names and cause analysis go into the private brief.
- **Nothing is created without a clear yes.** The issue is created and the brief uploaded only after the person has seen the final issue text and approved it.

## Step 1. Update `develop` and stay on it

Do this before anything else, including before reading the code for the request. All research is done on the latest `develop` of the `origin` remote, and on nothing else.

1. Run `git status --porcelain --untracked-files=no`. If it prints anything, stop: tell the person, in plain words, that the project folder contains unsaved changes, that you will not touch them, and that they should ask a developer for help. Never stash, discard or commit anything.
2. Run `git fetch origin`. If it fails, stop and tell the person the project could not be updated (no network or no access), since an issue researched on an old copy would mislead the developer.
3. Switch to `develop`: `git switch develop`, or `git switch -c develop --track origin/develop` if there is no local `develop` yet. If git refuses because `develop` is in use by another working copy, run `git switch --detach origin/develop` instead and skip the next point.
4. Bring it up to date: `git merge --ff-only origin/develop`. If that is refused, the local `develop` has changes of its own: stop and tell the person to ask a developer, as in point 1.
5. Confirm that `git rev-parse HEAD` equals `git rev-parse origin/develop`, and keep that commit id for the brief.

Tell the person in one line that the project is up to date, without git terms. From here on never switch to another branch, tag or version, even if the request mentions one: if they report a bug in a released version, research it on `develop` and note the version in the issue.

## Step 2. Understand the request

Work out which kind it is: **bug**, **new feature**, **design update**, or **improvement** to something existing. Read everything they attached: screenshots, recordings described in words, links. If there is a Figma link and Figma tools are available in this session, read the design; if they are not available, keep the link for the issue and do not guess what the design shows.

## Step 3. Research before asking

Find out what the app does today in the area the request touches. Do this yourself, quietly, without narrating it:

- Read the project's `CLAUDE.md` and any behaviour documentation it points to, then the code of the screens and flows involved. For a wide search use an `Explore` subagent so only the conclusions come back.
- Establish the current behaviour precisely: which screens are involved, what each state looks like (empty, loading, error), which wallet types, blockchains, tokens or settings change the behaviour, what texts and error messages exist.
- Look for the cases the person probably has not thought of: the same component used on other screens, watch-only or hardware-style wallets, tokens or blockchains that behave differently, offline or failed-request states, small screens, existing settings that interact with the change.
- For a bug, look for a likely cause and for the conditions under which it would appear. This tells you which reproduction details to ask for.
- Check for duplicates: `gh issue list --search "<keywords>" --state all --limit 20` on the repository of the `origin` remote. If something close exists, show the person its title and link and ask whether to continue, before spending their time on questions.

Everything the code can answer, the code answers. Do not ask the person about it.

## Step 4. Ask what only they can answer

Now ask the questions that remain, with the `AskUserQuestion` tool, at most four per round, the most important first. Run as many rounds as needed, and research again between rounds when an answer opens a new area. Stop when a developer would have no behaviour question left.

A good question:

- is about behaviour, wording, priority or scope: what should happen, for whom, in which situation, with which text;
- states the current behaviour first in one plain sentence, when that is what the question hinges on ("Today this button is hidden for watch-only wallets. Should the new option be hidden there too?");
- offers concrete options drawn from what you found, your recommended one first, so that answering is one click; free text is always available to them;
- stands on its own, since the person may see only the question.

Typical things to ask, when the code does not settle them:

- **Bug:** exact steps, what they expected and what happened instead, how often it happens, app version and build, iOS version and device, wallet type and the blockchain or token involved, whether it worked in an earlier version.
- **Feature or improvement:** who it is for and what problem it solves, where it appears and how the user reaches it, what happens in each edge case you found, the exact texts, what is deliberately left out.
- **Design update:** the Figma link, which screens and states it covers, whether other screens sharing the same component should change too, what happens to states the design does not show.
- **Any:** whether the same change is wanted in the Android app, and how urgent it is.

Never ask about architecture, data models, libraries, naming, performance techniques or how to implement anything. When such a decision exists, note it for the developer in the issue instead.

If the person does not know an answer, do not press: record it under **Open questions** in the issue.

## Step 5. Draft the issue

Show the full title and body in the chat and ask whether anything should change. Revise until they are satisfied.

Title: one line, specific, no prefix like "Bug:" (labels carry the type), written as the outcome or the fault, for example "Swap: fee is shown in the wrong currency after switching provider".

Body, leaving out sections that do not apply:

```markdown
## Summary
Two or three sentences: what is wanted or what is wrong, and why it matters to the user.

## Current behaviour
What the app does today, in user terms, as established from the code and from the person.

## Expected behaviour
What it should do instead. One numbered point per rule, each one checkable.

## Steps to reproduce
(bugs only) Numbered steps, then **Actual result** and **Expected result**.
**Environment:** app version and build, iOS version, device, wallet type, blockchain or token.
**Frequency:** always / sometimes / once.

## Cases and decisions
Each edge case found during research with the decision the person made, as "situation → what should happen".

## Design
Figma links, and a note of which screenshots or recordings the person will attach.

## Acceptance criteria
- [ ] A checklist someone can verify in the app without reading code.

## Out of scope
What this issue deliberately does not cover.

## Open questions
Anything the person could not answer, and decisions left to the developer.
```

Every line of the issue is written so the person can read and confirm it. Nothing technical goes here.

## Step 6. Create the issue

When the person approves:

1. Find the repository: `gh repo view --json nameWithOwner -q .nameWithOwner`, or from `git remote get-url origin`. Tell the person which repository the issue will go to.
2. See which labels exist with `gh label list --limit 100` and pick only from those; do not invent labels.
3. Ask for the final go-ahead, naming the repository and the title, and saying that a private technical brief for the developer will be saved alongside it in `horizontalsystems/artifacts`.
4. Write the body to a temporary file outside the repository and run `gh issue create --repo <owner/name> --title "<title>" --body-file <file>`, with `--label` for each chosen label.
5. Note the issue number from the link `gh` prints, and continue with Step 7 before reporting back.

If `gh` is missing or not signed in, do not try to install or configure it: give the person the title and body as text ready to paste into the repository's "New issue" page, tell them what is missing, and ask them for the issue number once they have created it so the brief can still be written.

## Step 7. Save the private brief

The brief hands your research to the developer's planning tool, so that it does not start from zero. It is written for that tool, not for the person: do not show it to them or ask them to review it. It lives in the private repository `horizontalsystems/artifacts` at

`<project>/<platform>/<issue number>.md`

where `<project>` is the name of the repository the issue was created in (for example `unstoppable-wallet-ios`) and `<platform>` is `ios`.

Write the brief to a temporary file outside the repository, in English:

```markdown
# <issue title>

**Issue:** <issue URL>
**Type:** bug | feature | design update | improvement
**Researched at:** develop @ <full commit sha from Step 1>, <YYYY-MM-DD>

## Request
The person's original words, verbatim, then the request as finally agreed in two or three sentences.

## Decisions
Every question asked and the answer given, including the ones that did not make it into the issue, as "question → answer". Mark the ones the person was unsure about.

## Current behaviour in code
How the behaviour is produced today: the screens, views, view models, services and storage involved, each as `path:line` with a one-line note, and the runtime path between them.

## Where the change lands
The places that would have to change, other call sites sharing the same code, and existing patterns in the codebase that fit (one example each, `path:line`).

## Cause analysis
(bugs only) The suspected cause, the conditions that trigger it, and how sure you are.

## Edge cases
Each case found in the code, with the decision taken or "undecided".

## Design
Figma links with file key and node ids, what was read from them, and the texts involved with their string keys.

## Risks and open technical questions
What a developer should decide or watch for: migrations, shared components, other apps or modules depending on this code.

## Not verified
What you assumed without confirming in the code. Keep facts and guesses apart throughout; anything not listed here is something you read in the code yourself.
```

Reproduction details that had to stay out of the public issue (an address, a transaction id, an account setup) may go into the brief when they help reproduce a bug. Recovery phrases, private keys, passwords and API keys never go anywhere.

Upload it:

```bash
gh api -X PUT "repos/horizontalsystems/artifacts/contents/<project>/<platform>/<number>.md" -f message="<project>/<platform> #<number>: <issue title>" -f content="$(base64 < <file> | tr -d '\n')"
```

If a brief for this issue already exists, the call is refused; fetch the existing file's `sha` with `gh api "repos/horizontalsystems/artifacts/contents/<project>/<platform>/<number>.md" -q .sha` and repeat the call with `-f sha=<sha>` added.

If the upload fails (no access to the repository, no network), do not retry in other ways: keep the temporary file, give the person its full path, and ask them to send that file to the developer together with the issue link.

Then report to the person: the issue link, and one line saying whether the brief was saved. If they have screenshots or recordings, remind them to drag these into the issue in the browser, since they cannot be uploaded from here.
