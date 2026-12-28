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
- Rule: When a repository ships browser or end-to-end tests, final acceptance runs the repository's full E2E command across configured browsers plus any separate offline or production-mode suite; targeted specs, unit tests, and feedback checks alone are not final proof.
- Where: home/.agents/skills/prove-it/SKILL.md (steps 2-3)
- Source: user correction, 2026-12-28
- Check: prove-it step 2 acceptance gate; reviewer checks that the artifact names the full E2E command and each configured suite, or marks unrun suites NOT-COVERED with a reason.

## 2026-12-28 | Use only models listed in models.md, exactly as listed
- Rule: Before delegating or choosing a worker or judge model, read models.md and use only a model listed there with its exact listed version and name. If a model is not on the list, stop and ask the user instead of substituting a nearby model. Do not maintain a separate exclusion list; the allowed list is the whole policy.
- Where: home/.agents/skills/delegate/SKILL.md (step 2) and home/.agents/skills/model-council/SKILL.md (step 1); home/.agents/models.md
- Source: user correction, 2026-12-28; exact versions matter and the rule must apply across harnesses
- Check: Review check: every delegated target and council member model appears verbatim in models.md; a version absent from the list is not inferred from a broader model family.
