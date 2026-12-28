---
name: architecture-review
description: "Architecture judgment review of an implemented change before a human accepts it. Use for the dedicated read-only architecture acceptance pass that checks standing architectural rules which lint, types and tests cannot prove: scope and necessity, single source of truth, data flow, state ownership, invariants, module boundaries, pattern consistency, tests and trustworthy evidence. Use when the user explicitly asks for an architecture review or acceptance judgment of an implementation. Use code-review for requirements or spec compliance and for a general branch, pull request, commit series or local-change review; do not use this skill as a general code review."
---

# Architecture review

This is the judgment review that runs before the human. Lint, types and tests answer whether the code is mechanically valid. This review asks whether the change is in the right place, follows the project's written rules, preserves its invariants, and has trustworthy evidence. It is read-only unless the user asks for fixes. It uses repository files, Git and read-only shell commands, never tools specific to one harness.

This is the manual architecture-judgment pass for work that already has an implementation and mechanical checks. The user requests it explicitly or assigns it to a fresh reviewer; it is not a hook, CI job or automatic gate, and it reports findings instead of fixing code.

## Role and order

- **Implementer (economical model):** implements one scoped task, runs the checks, returns the diff and evidence. It does not review its own work here.
- **Reviewer (strong model, fresh context, read-only):** runs this skill on the candidate before the human sees it. It reports findings and does not edit code or repository state.
- **Human:** decides accept, reject or send work back. Confirmed findings become a new brief for the implementer. The reviewer rechecks only the affected findings and their impact.

Hand the reviewer the brief, baseline and candidate, not the implementer's conversation. If you implemented the change or lack fresh context, say that the review is not independent.

The procedure below addresses the reviewer.

## Read before judging

1. **Scope.** Resolve the base and target from the user's request, or inspect local changes including relevant untracked files. Read the complete diff, every changed file in context, and the callers, callees, tests, schemas, routes and config the change touches. For local changes, record the observation point (capture time or diff hash) and recheck if the candidate changes during review. If the base cannot be inferred or the scoped changes are empty, stop with the reason or ask; do not guess. State anything you could not inspect.
2. **Rules.** The files in this skill's references directory are the standing personal rules; they live in the dotfiles and apply in every repository, with or without repository documentation. Repository-specific rules are read from that repository's own local guidance, never stored in dotfiles. Never create, require or commit per-project docs, ADRs or coding standards for a review; a finding may propose adding a short rule to an existing project document or existing tool. Repository docs are optional context only when they already exist: the nearest `AGENTS.md` (root and changed directories), `docs/agents/*`, architecture decisions (`docs/decisions/*`, ADRs, decision records), `CODING_STANDARDS.md`, `CONTRIBUTING.md`, `README`, domain docs. Local rules win on conflict; record each relevant rule with its source path and what enforces it today (type, lint, hook, test, CI, nothing). When no local rule exists, use the global guide and the surrounding code patterns, say so, and name any missing rule instead of silently inventing policy.
3. **Existing enforcement.** Read lint and format config, compiler/build settings, hooks, CI and test config. Do not report issues that the tooling already catches, unless tooling misses the actual case (for example, a rule exists but excludes the changed directory).

## Procedure

1. **Frame the change.** What requirement, plan or decision does it serve? What are the non-goals? Which invariants, states and data flows are affected?
2. **Trace the real flow.** Follow the path from entry point or UI through validation and authorization, domain logic, persistence or external services, back to response and UI state. Check boundaries and imports, single source of truth, duplication, error and fallback paths, async and concurrency, offline and partial states, and what resets when identity changes.
3. **Load the matching layer guides.** Always use [universal](references/universal.md). Add [frontend, UI and state](references/frontend-state-ui.md) for UI or client state, [backend, API and data](references/backend-api-data.md) for server, CLI, workers, jobs, pipelines, persistence, auth or security, [tests and verification](references/tests-verification.md) when tests or test infrastructure change or whenever judging the implementer's evidence and verification claims, and [tooling, config and workflow](references/tooling-config-workflow.md) for dependencies, config, hooks, CI, Git/worktree or database workflow changes.
4. **Turn observations into findings.** Each finding needs a location, rule, evidence, impact and proposal. Prefer a concrete failure event order, input, command or code fact over taste. Cite the local project rule, or state that no local rule exists and apply the named global rule, or cite an observed code pattern; do not present an inferred preference as a written project rule.
5. **Separate mechanical from judgment.** Use [mechanical vs judgment](references/mechanical-vs-judgment.md). A deterministic rule with low ambiguity belongs in lint, a hook, a test or CI; a rule that needs intent, ownership or design context stays with the reviewer and the human. When the same correction repeats, propose the mechanical catch and where it should live.
6. **Report.** Order findings by severity. Stop at the report unless the user explicitly asks for fixes.

## Findings

Start with the scope, candidate identity (commit range, base and target, or local observation point), files and line counts, what you read, what you ran, and a verdict: **block**, **changes requested**, or **accept with notes**. Use **block** when any finding is Blocking, **changes requested** when none is Blocking but at least one is Important, and **accept with notes** when there are only Suggestions or no findings.

For each finding:

```
[Blocking | Important | Suggestion] AR-1 — short title
Where: path/to/file:line (related locations if needed)
Rule: U4 (state ownership) / project rule path:line / no local rule; U4 applied / observed pattern path:line
Kind: judgment | mechanical candidate | both
Evidence: observed (command/step) or read in code; event order or snippet
Impact: what breaks, or which future change this makes unsafe
Proposal: concrete direction, not a rewrite unless asked
Check: test, command or browser scenario that would prove it
```

Then add:

- **Move to mechanical checks:** rule, suggested lint/hook/test/CI home, and why it is deterministic.
- **Not verified:** claims you could not check and the shortest safe way to check them.

An empty finding list is valid when you say what you checked. Do not pad with style preferences. Do not report the same root cause twice. Do not turn pre-existing debt into a blocking finding unless the diff depends on it or makes it worse.

## Boundaries

- **Read-only:** do not edit tracked or untracked sources, configs, tests, docs, the Git index, commits or branches; do not commit, push, rebase, merge, migrate or modify shared or production data; do not run write-mode formatters or destructive commands. Read-only inspection is allowed. Isolated checks that do not change the repository or shared state are allowed when needed, such as tests or a build in a temporary directory or a disposable local database; state exactly what you ran and what temporary state it created. If a check would mutate the repository or shared state, report it as not run or ask first. Never perform red-green code mutation, rebase or merge as a reviewer action; require the author's evidence or name the exact check to run.
- If the user explicitly asks for fixes after the report, implement only the accepted findings in scope, rerun their checks, and report what changed; do not silently fold fixes into a review.
- This review does not replace `code-review` (requirements or spec compliance, standards and concrete diff risks), `design-lenses` (invariant and state-machine questioning), `codebase-design` (module boundaries and caller knowledge), `code-maintainability` (refactoring), `prove-it` (empirical proof) or `prune-tests` (test deletion and coverage decisions). Rules here may restate their questions as reminders for the acceptance judgment, not as replacements for those procedures; load the dedicated skill where that work is needed.
- Keep the report in the user's language. State which findings are blocking, which are judgments and which are mechanical candidates. A finding that should be caught mechanically is still reported once; future occurrences should be caught by the proposed lint, hook, test or CI.

Example request: `Use architecture-review on this diff against main. Read-only; report findings before I accept.`
