---
name: delegate
description: Scope and dispatch authorized delegation, select the model for the task, and check the result. Use when the user asks to delegate, including "deleguj" or "zleć", or requests a subagent or another model's review.
---

# Delegate

Worked cases: [EXAMPLES.md](EXAMPLES.md).

## Steps

1. **Worth it.** Delegate when all three hold:
   - **Self-contained.** A stranger could execute the brief without asking a question. Decisions are closed and written down.
   - **Checkable.** `implement` and `verify` end in an observation (command output, test, screenshot, diff). `review` ends in findings with confidence levels. `research` ends in claims with cited sources.
   - **Gain.** Work runs in the background while the conversation continues, or a cheaper model takes mechanical work whose frame is already set.

   Do it yourself when the task is small, a design decision is still open, or nothing can check the result. When the user said "deleguj" and one condition fails, name it and ask. Done when all three hold, or you named the failing one.

2. **Role.** Choose one: `implement` for edits, `verify` for existing checks, `review` for independent assessment of a plan or patch, or `research` for a bounded code or external question. Give each delegate one task and stop when it collects the requested evidence. Settle architecture and acceptance criteria before implementation. Use a direct check or tool when it completes a mechanical task by itself.
3. **Model and provider.**
   - Follow an explicit model, provider, or effort choice. If that combination is unavailable, report the limitation and use an alternative only if the user allowed it.
   - Otherwise match the specific work to [model preferences](../../models.md). Check which models and effort settings the current harness can actually dispatch through enabled providers and accounts permitted for this session. A model shown for the main agent is only eligible if it can run as a child.
   - Match a candidate's model name and version to a documented catalog entry. Resolve its provider and model ID at dispatch time. The same model can be served by multiple providers. Prefer the route the user selected for this session when it carries that model. When multiple routes are permitted, honor stated billing and latency preferences. Availability alone does not authorize an account change or new paid API usage.
   - Skip an unavailable preference and try another eligible choice. If the preferred models are absent, select an available equivalent appropriate to the task from the permitted catalog and report the substitution. Prefer a low-cost model for exact edits and sufficient reasoning for review. Compare cost and time through acceptance, including fixes and rechecks. Respect the user's cost limit and approval requirements.
   - Use only effort settings the harness exposes and report the actual model and effort when they are observable. If the harness can only inherit a model, use that route when it meets the task and the user's constraints. If there is no suitable authorized choice, state what the harness can do and what blocks the requested delegation.
4. **Git behavior.** The user's prompt decides. Default: the delegate makes no commit, merge, push, or branch switch.
5. **Baseline.** Before dispatch, in the delegate's working directory, record `git status --porcelain --untracked-files=all`, `git branch --list`, `git worktree list`, `git tag --list`, `git stash list`, the current commit (`<base>`), and the time. Create a unique artifact directory outside the repository. If the task overlaps existing edits, save the starting content of those files there so acceptance can distinguish the task's changes.
6. **Brief.** Write it with these fields:
   - Goal, allowed scope, and stop condition. Start with a fresh context when the harness supports it. Pass the relevant plan, rules, and necessary file references without forwarding the conversation or unrelated artifacts.
   - Working directory (absolute path; the delegate stays there).
   - Read first: repo `AGENTS.md`, the applicable references, and the relevant sections of the existing plan or spec. A small task can carry its decisions in the brief. For a planning-to-execution handoff, use a plan that records the goal, acceptance criteria, architecture decisions and reasons, permitted discretion, verification, exact code baseline, and open questions. Validate the plan against current code before dispatch.
   - Role constraints: `verify`, `review`, and `research` make no change inside the repository; `implement` edits only inside the working directory.
   - Git behavior (step 4), and `<base>`.
   - Artifact directory (step 5): everything the delegate saves goes there.
   - Applicable design constraints and invariants. For state changes, include the agreed states, events, and where transitions are owned.
   - Done when: evidence appropriate to each outcome. Per role:
     - `implement`: report where relevant constraints are enforced. For a regression or changed contract, use the failure control in `prove-it` and report the exact assertion and passing result. For a refactor, verify the preserved contract.
     - `verify`: an observation of the current state, with every uncovered outcome marked `NOT-COVERED` and a reason.
     - `review`: each finding carries one confidence level. `confirmed` has a saved reproduction (script or command, output file) made in the artifact directory; `unverified` is read from code and says how to check it; `style` is a judgement call with no proof owed.
     - `research`: each claim cites a URL and the passage.
   - Report briefly. Include branch, working directory, PASS/FAIL/NOT-COVERED per outcome, findings with locations, and replay commands or absolute evidence paths. Keep full output and supporting files in the artifact directory. If a process was started, report its port and whether it stopped. Record usage when the harness exposes it and the user is comparing costs.
7. **Dispatch** through the harness's supported mechanism. In T3 Code call `orchestrator_capabilities` once per thread before the first `delegate_task`. Use the selected provider instance, exact catalog ID, and supported options for that call. In Cursor, Codex, Claude Code, or ChatGPT, use the child-model selection controls actually exposed in the session.
8. **Post-check** before accepting the report.
   - Record the same baseline again and compare. Every difference goes to the user, except paths the goal names.
   - Review the full task diff against the dispatch baseline. Include staged and unstaged changes and read new files explicitly. Compare overlapping edits against the saved starting content.
   - Each artifact path exists and is newer than the dispatch time. Each process the report names has stopped.
   - For mechanical work, inspect the scoped diff and the targeted check. For material state, concurrency, or data-loss risk, use [review-delegated-change](../review-delegated-change/SKILL.md). When a separate review is authorized, give one fresh reviewer the task diff, applicable rules, and acceptance criteria.
   - Decide whether to accept the result. For a decisive high-risk claim or conflicting evidence, reproduce the relevant check yourself. A violated design constraint blocks acceptance even when tests pass.
   - Close narrow review fixes with the relevant diff and targeted check. If a fix required a new decision about behavior or left a material review finding open, send the affected fragment and the decision back for review when authorized.
   - Update the plan or working record with the code baseline, accepted decisions, checks observed, and open findings. Use that record to resume after a context reset or compaction.
   - State in your own report which outcomes you observed and which you took from the delegate.
