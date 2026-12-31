# Accepted rules

Durable rules promoted from `inbox.md` by `learn-rule`, with their source and how they are enforced.

<!-- Append entries at the bottom. Keep every entry project-agnostic: no project names, internal paths, file names, URLs, customer names, code identifiers, secrets or incident details.
## YYYY-MM-DD | short title
- Rule: ...
- Where: path/to/reference.md (section)
- Source: inbox entry date | user correction | standing rule
- Check: command, lint rule or review check that enforces it
-->

## 2026-12-28 | Check default app and macOS shortcuts before proposing a shortcut
- Rule: Before proposing keyboard shortcuts on macOS, check the app's default keybindings and Apple's macOS keyboard shortcuts so the combination collides with neither.
- Where: home/.agents/AGENTS.md (Claims)
- Source: user correction, 2026-12-28
- Check: Compare candidate chords against the app's default keybindings source and Apple Support article 102650.

## 2026-12-28 | Keep repository docs to decisions, not restated code
- Rule: Keep repository docs to decisions, constraints, non-obvious rationale and commands. Do not restate types, paths, symbol names, error mappings or implementation steps that code, lint and tests already express; link the decision record instead and shorten or delete docs that duplicate enforced behavior. Do not create a new markdown or decision file by habit; it needs a genuinely non-discoverable decision and should fit existing structure, otherwise put the short decision in an existing PRD/doc or leave it to code, tests and review.
- Where: home/.agents/skills/architecture-review/references/tooling-config-workflow.md (W3)
- Source: user correction, 2026-12-28 (repeated after an earlier correction)
- Check: Review check in W3: flag docs that restate symbols/paths/error mappings or implementation steps discoverable in code, types, lint or tests, and require the gap a new markdown/decision file fills.

## 2026-12-28 | Run available E2E suites before declaring work done
- Rule: For changes to user-visible flows or shared behavior, follow the applicable repository end-to-end verification in the final acceptance pass. See the linked procedure for the required suites and scope.
- Where: home/.agents/skills/prove-it/SKILL.md (steps 2-3)
- Source: user correction, 2026-12-28
- Check: prove-it step 2 acceptance gate; reviewer checks that the artifact names the full E2E command and each configured suite, or marks unrun suites NOT-COVERED with a reason.

## 2026-12-28 | Use exact model selections
- Rule: Honor the user's exact chosen model when the active harness supports it. When no model is specified, use the exact defaults or fallbacks in the preferences and applicable workflow. Ask before substituting a model outside that authorized selection.
- Where: home/.agents/skills/delegate/SKILL.md (step 2) and home/.agents/skills/model-council/SKILL.md (step 1); home/.agents/models.md
- Source: user correction, 2026-12-28; exact versions matter and the rule must apply across harnesses
- Check: Confirm the dispatched model matches the user's request or a permitted default or fallback, using the active model catalog.

## 2026-12-31 | Match verification to the claim and candidate
- Rule: Use a baseline when it helps establish the result, and collect evidence suited to the claim on the final candidate.
- Where: home/.agents/skills/prove-it/SKILL.md
- Source: Two corrections about proof timing and choosing evidence for the task.
- Check: Confirm the final report names the tested candidate and shows evidence suited to the outcome.

## 2026-12-31 | Preserve primary and fallback model choices
- Rule: When correcting one model preference, retain any other model's assigned role unless the user changes it too.
- Where: home/.agents/models.md and home/.agents/skills/review-loop/SKILL.md
- Source: Repeated user corrections separating primary and fallback choices.
- Check: Compare the order in the workflow and model preferences before dispatch.

## 2026-12-31 | Keep review findings within the requested files
- Rule: When the user names files to review, give the reviewer an explicit file allowlist and report findings within it.
- Where: home/.agents/skills/delegate/SKILL.md
- Source: Two user corrections about reviewing adjacent or imported material.
- Check: Compare the review brief and reported findings against the requested file list.
