---
name: learn-rule
description: Turn a correction or recurring agent mistake into a durable fix in the affected project repository — a test, linter, hook, wrapper, or short AGENTS.md rule — or into a global skill update when the mistake is agent-wide. Use when the user corrects you ("nie", "źle", "zawsze", "nigdy", "zapamiętaj"), when you notice you repeated a mistake or broke an existing rule, or when a reviewer finds a recurring pattern.
---

# Learn rule

Fix the system that allowed the mistake instead of keeping a lesson diary. Act in the repository where the mistake happened. Never create or maintain `inbox.md`, `accepted.md`, or another lessons log unless the user explicitly asks for an archive.

## Where the fix belongs

- **A mistake during project work:** update that project's repository. Put project facts, commands, constraints, and recurring corrections in its `AGENTS.md` (root or the closest subdirectory), tests, linters, hooks, scripts, types, or docs. Never put project-specific rules or project names in the global dotfiles.
- **A mistake in the agent's general behavior across projects:** update the smallest matching global skill or rule in dotfiles. Keep it short and direct; do not copy project specifics or incident history there.
- **A read-only task or a user instruction against edits:** report the concrete defect and the exact prevention you would add. Do not write a lesson file.

## Steps

1. **Name the failure.** State the exact symptom, where it occurred, and what observable outcome was wrong. Identify the command or check that should have caught it. Fix the immediate problem when the task authorizes edits.
2. **Ask what the environment was missing.** Was the right path unavailable or harder than the wrong one? Was a check missing or too slow? Was an instruction unclear, stale, or contradicted? Was a type, API, wrapper, or tool missing?
3. **Apply the strongest prevention that fits.** Fall down only when the higher layer cannot detect the failure:
   1. **Remove the trap** — make the wrong action impossible or make the correct path the default through a wrapper, script, generator, or API change.
   2. **Add a check in the project** — a test, type constraint, lint rule, hook, or verification script in the affected repository. Demonstrate that it fails on the bad case and passes on the fixed tree. Make its failure message state how to repair the problem. Do not add trivial or low-value checks; guard a real failure or consequence.
   3. **Add or sharpen a short rule in the project's `AGENTS.md`** — root or closest nested file, only when no check can detect the failure. State the trigger and required behavior plainly; keep it minimal and check for duplicates or contradictions. For a repeated failure, strengthen the existing rule or add the missing check instead of appending another sentence.
   4. **Update the global skill or `AGENTS.md` in dotfiles** — only for cross-project agent behavior; never for project-specific facts.
4. **Verify the prevention.** Run the new check against the old bad case (temporarily in a scratch area or copy) and against the current tree. Confirm the rule file still loads and no duplicate or conflicting instruction remains. Never weaken production code, loosen tests, or adjust timeouts just to get green. Do not claim certainty for a prose-only rule; report what you actually observed.
5. **Report.** Name the affected repository, the changed artifact, and the observed fail/pass result. Keep the final reply short. Do not commit or push unless the user asks.
