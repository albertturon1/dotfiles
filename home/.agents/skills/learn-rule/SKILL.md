---
name: learn-rule
description: Capture a correction or recurring agent mistake, log it in the personal lessons inbox, and promote repeated or standing corrections into a durable check, skill update or rule in dotfiles. Use when the user corrects you ("nie", "źle", "zawsze", "nigdy", "zapamiętaj"), when you notice you repeated a mistake or broke an existing rule, or when a reviewer finds a repeated pattern.
---

# Learn rule

Turn corrections into durable prevention without bloating global rules. Personal rules live in the dotfiles; project-specific facts, examples and rules stay in that project's repository, never in global dotfiles. This skill is both model-invoked and manually callable with `$learn-rule`.

## Paths

- Open candidates: `~/dotfiles/home/.agents/lessons/inbox.md` (also visible as `~/.agents/lessons/inbox.md` through the stow link).
- Promoted rules: `~/dotfiles/home/.agents/lessons/accepted.md`.
- Personal review guides: `~/dotfiles/home/.agents/skills/architecture-review/references/`. Repository-specific judgment rules belong in that repository's own `AGENTS.md` or local guidance, never in dotfiles.
- Workflow and agent behavior: the relevant existing skill in `~/dotfiles/home/.agents/skills/`.
- Short global rule: `~/dotfiles/home/.agents/AGENTS.md` only when no existing skill or reference fits.

## Steps

1. **Capture.** When the trigger fires, load this skill before continuing. In a read-only task, mention the lesson in the report and leave the ledger untouched. Otherwise append one entry to `inbox.md`:

   ```markdown
   ## 2026-12-28 | short title
   - Mistake: what the agent did
   - Correction: what the user said or what the rule requires
   - Source: user correction | self-detected | review finding
   - Evidence: neutral summary; no raw chat quotes or profanity
   - Candidate: check (lint/test/hook/script) | rule (judgment) | workflow/skill
   - Scope: global | repository
   - Occurrences: 1
   ```

   Search `inbox.md` and `accepted.md` for the same pattern first. If it is already there, increment `Occurrences` instead of adding a duplicate. If the user is mid-task, record the entry, apply the correction to the current work, and continue.

   Keep entries project-agnostic. Record only the transferable mistake and correction; never copy project names, repository identifiers, internal paths or file names, internal URLs, customer or staff names, code identifiers, secrets or incident details into `inbox.md` or `accepted.md`. Put project-specific specifics in that repository's `AGENTS.md` or local notes instead.

   Write in neutral, professional language. Paraphrase corrections instead of quoting raw chat messages, and never copy profanity, insults or emotional wording into lessons files.

2. **Decide whether to promote.** Promote only when one of these holds:
   - the same pattern has now appeared at least twice in `inbox.md` or `accepted.md`;
   - the user states a standing rule: "always", "never", "zawsze", "nigdy", "zapamiętaj";
   - an existing accepted rule was violated after it was established.

   First occurrence without a standing rule: stop after step 1 and tell the user briefly that the candidate is logged. Do not edit rules yet.

3. **Choose the smallest durable destination.**
   - **Deterministic mistake** (fixed syntax, banned API, import boundary, missing command): record a proposed mechanical check and its location (lint rule, hook, test or script in the target repository). Add that check to the repository only when the current task authorizes edits or the user asks; otherwise write the exact suggestion in `accepted.md` and report it.
   - **Judgment or architecture rule:** add one or two lines to the matching file in `architecture-review/references/` (`universal.md`, `frontend-state-ui.md`, `backend-api-data.md`, `tests-verification.md`, `tooling-config-workflow.md`). Repository-specific judgment rules go to that repository's own `AGENTS.md` or local guidance, never to dotfiles.
   - **Workflow or agent behavior:** update the smallest relevant existing skill or reference. If the failure was premature completion, improve that workflow's completion criterion and record one representative prompt and the expected stopping condition.
   - **Global short rule:** append one sentence to `AGENTS.md` only when none of the above fits.

   Keep the rule short and imperative. Prefer editing an existing file over creating a new one. Check for duplicates and contradictions with existing rules; ask the user only when two rules genuinely conflict.

4. **Record the promotion.** Append the rule and its source to `accepted.md`, for example:

   ```markdown
   ## 2026-12-28 | short title
   - Rule: one-line prevention
   - Where: home/.agents/skills/... (section)
   - Source: inbox entry date | user correction | standing rule
   - Check: command, lint rule or review check that enforces it
   ```

   Remove the promoted candidate from `inbox.md` so it stays a queue of open items. Keep the entry free of project specifics as described in step 1.

5. **Verify.** Run `~/dotfiles/.githooks/check-local`. Do not commit or push unless the user asks.

6. **Report.** Tell the user what was logged or promoted and where. If it was only logged, say that it will be promoted on the next occurrence or on a standing rule.
