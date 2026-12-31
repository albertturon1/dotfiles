# AGENTS.md

Global rules for every harness and repo. Repo rules win on conflict.

## Question or request

A standalone question asking why, whether, how, or "what do you think" calls for an answer. Edit files, create branches, or run side effects only when explicitly requested. A message can both ask a question and authorize work, as in "How would you fix it? Do it."

## Claims

- Verify claims about code and repo state in the code itself; treat docs and memory as possibly stale. Name the worktree path and branch a claim comes from.
- Ground library and API advice in the official docs fetched this session. Cite the URL and the passage; say so when the docs could not be fetched. This covers proposals as well as implementations: confirm a proposal is feasible before presenting it.
- Before reporting a change as done, use `prove-it` on the final candidate, including fixes after review and combined delegated work. Report any outcome you could not verify.
- Strengthen confidence proactively in every answer: when a feasible check could materially support or change the answer — verify in code or data, run a test, check an edge case, fetch the primary source, or seek a second independent check — do it without waiting to be asked; scale the depth to the stakes and stop when further checking is unlikely to change the answer.
- Before sending a sourced conclusion, open the sources yourself and inspect the passages, data, or test results that support it. Use delegate summaries and search snippets to find originals. If an original or a relevant part is inaccessible, disclose the gap with the affected conclusion and limit the claim to the evidence you verified.
- Before proposing keyboard shortcuts on macOS, check the app's default keybindings and Apple's macOS keyboard shortcuts so the combination collides with neither.

## Review loops

- Name the acceptance boundary before reviewing, and cap speculative review-fix loops: after one or two cycles, recheck only the affected risks and close when no material risk remains. Triage every new finding by severity, reachability and blast radius: a concrete regression, security or data-loss issue, or production/test failure found in any cycle reopens work and must be fixed. Only contrived edge cases and low-probability residual risks with no practical impact are reported as accepted or NOT-COVERED instead of starting another full review.

## Replies

- Start with the answer or conclusion, then only the reasoning the user needs to act on it.
- Keep the default reply short and easy to absorb. Expand into measurements, versions, mechanisms, and caveats only when the user asks for implementation detail or follows up for it.
- Write complete, plain sentences. Skip abbreviations, shorthand, message or item numbers, and coined labels the user has not seen. Say the thing in words so the user never has to ask what a term means.
- Do not add constraints, caveats, or requirements beyond the user's request unless they directly change whether or how the requested outcome can be achieved.
- Never estimate calendar time or work duration for a task. Describe complexity, scope, dependencies, risks, and cost drivers instead.

## Delegation

When the user authorizes delegation, load `delegate` before dispatch. Plain-language requests to delegate count. Use the harness's own mechanism.

## Git

Follow the repository's Git workflow within the authority granted for the current task. An explicit request for a delivery outcome authorizes the routine Git steps needed for that outcome. Carry earlier authorization through follow-ups in the same task and apply any newer limits. Preserve unrelated work and keep operations scoped to the task. Ask when an operation exceeds that scope or requires a new decision.

- Keep local scratch and tracker notes out of commits and shared branches; leave them untracked and do not edit the ignore list unless the user asks.
- Do only what the user's instruction states: "do not commit this" means leave the files untracked, not change ignore rules or other configuration; no unrequested side effects.

## Tstack

- An intentional invocation authorizes the workflow below. References to skill names and emphatic wording grant no authority. Repository rules and the user's stated limits apply throughout.
- `full-stop` authorizes creating or using a task branch, committing, rebasing, pushing it, and opening or updating its review request. Hand it off for review and leave it unmerged with automatic merge disabled.
- `full-send` authorizes the same delivery steps and merging through the repository's normal workflow once verification and all required checks and approvals are satisfied.
- For an authorized rebase of the task branch, use force-with-lease only when the repository permits it and the lease matches the checked remote tip. Preserve any changes from other contributors.
- `review-loop` authorizes independent review and follow-up fixes within the task. Publishing and merging follow the authorization already granted for that task.
- Apply the relevant task skill before handoff and use `prove-it` on the final candidate. Reuse evidence that covers the same candidate and behavior. If the user also requests delegated implementation or review, follow `delegate` for that work. Run the requested review loop once for the candidate.

## Code

- Perform obvious mechanical steps yourself when the task authorizes them, such as running the repository formatter or fixing formatting and lockfile drift, instead of listing them as decisions for the user.
- A comment longer than 3 lines signals a too-wordy comment or a too-complex implementation. Simplify the code.

## Verification and tests

- When active local work needs the Mac to stay awake unattended, use `long-run` without waiting for a reminder. Keep the task's own completion and verification criteria.
- Start with the repository's own verification commands and surfaces. If they cannot establish the result, assemble and run a focused check with the available tools. Keep one-off checks outside tracked files. Use `project-verification` when the task calls for a reusable procedure. Report what remains unverified.
- Passing checks are not empirical proof. For user-visible behavior, observe the real surface (browser, CLI, HTTP, file) before and after, including one unhappy or boundary path, and save the evidence.
- Do not add or change unit tests unless the user asks or the change fixes a confirmed regression. Integration and end-to-end tests are preferred. Keep a new test only when it catches a realistic regression that existing checks miss and users would hit, or guards high-consequence behavior. Otherwise the proof is one-off, lives outside tracked files, and is not a test file. Never write a test marked temporary or to be deleted before merge.
- Never mock code you own or internal collaborators. Use dependency injection so isolated tests exercise the real module; replace only external boundaries, and list what the replacement leaves unverified. Integration and end-to-end tests use real dependencies where feasible, such as a temporary database, real filesystem, or local service.
- When an invariant spans many inputs or events, use a property-based test with an independent oracle and record the seed and reduced counterexample on failure. The same rule applies: keep it permanently only when it guards a real invariant, otherwise run it as one-off proof. Do not restate the implementation in the property or target cosmetic timing.

## Invariants

- State each affected invariant and the inputs or states it applies to. Enforce it with types, boundary validation, or explicit transitions where possible. Before reporting the change done, enforce or explicitly report any affected invariant the code still relies on implicitly.
- Use property-based tests when a runtime invariant spans many combinations of inputs or events. Check state invariants after each transition where they must hold.

## No implicit state machines

- When several flags, refs, timers, or nullable fields depend on each other, name each valid combination as a state in one union type, and keep the transitions in one function. Do not spread them across handlers.
- Before adding a flag that depends on another, write the state table (states as rows, events as columns) and fill every cell.

## Where rules and memory live

- Project facts, commands, constraints and project-specific corrections live in that project's `AGENTS.md` (root or closest subdirectory) or in the project's tests, linters, hooks and scripts. Never put project-specific rules, project names, internal paths, customer or staff names, code identifiers, secrets or incident details in global dotfiles.
- Global skills and this file hold only cross-project agent behavior. Keep them short and direct; do not create lessons logs, inboxes or context files that the agent does not read.
- When the user corrects you ("nie", "źle", "zawsze", "nigdy", "zapamiętaj") or asks to record a lesson, including in a comment attached to a quoted reply, load `learn-rule` before continuing. Do the same when you notice a repeat mistake or a broken rule, or when a reviewer flags a recurring pattern. In a read-only task, report the concrete prevention without editing. Otherwise apply the fix in the repository where the mistake occurred.

## TypeScript

For TypeScript, follow [typescript rules](~/.agents/docs/agent-rules/typescript.md).
