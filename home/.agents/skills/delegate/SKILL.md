---
name: delegate
description: Scope, dispatch, and check work assigned to subagents. Use when the user asks to delegate, including "deleguj" or "zleć", requests another model's review, or asks for delegated implementation and independent verification.
---

# Delegate

## Select the role

Load this skill before authorized delegation. For a plain question such as "czy to działa?", answer from available evidence and state any gap. For "sprawdź, czy to działa", the lead verifies it. "Zleć sprawdzenie" authorizes a verifier. An ordinary implementation request leaves the work with the lead.

| Authorized task | What to dispatch and receive | Guidance to load |
| --- | --- | --- |
| Delegate a change | One implementer per work item. Receive a candidate and evidence. The lead checks routine changes. | [Prove it](../prove-it/SKILL.md) for acceptance |
| Delegate a change with review | An implementer, then a separate read-only reviewer. Receive the final candidate, evidence, and verdict. | The requested review workflow, or the [default review loop](references/review-and-verify.md#review-loop) |
| Delegate a change, then delegate verification | An implementer, then a separate read-only verifier on the implemented candidate. Receive the final candidate, observed results, and any coverage gaps. | [Verify independently](references/review-and-verify.md#verify-independently) |
| Delegate a code review | A read-only reviewer. Receive findings about the candidate, with locations and evidence. | [Code review](../code-review/SKILL.md) |
| Delegate verification | A read-only verifier. Receive observed results for the specified candidate and any coverage gaps. | [Verify independently](references/review-and-verify.md#verify-independently) |
| Delegate research | A researcher. Receive a sourced answer and material uncertainties. | [Evidence by role](references/evidence.md) |
| Delegate a proposal or judgment | A proposer or judge within the calling workflow. Receive a proposal or a reasoned judgment. | Calling workflow, such as [model council](../model-council/SKILL.md) |
| Delegate competing prototypes or implementations | Independent implementers. Receive the candidates and a comparison against common scenarios or checks. | Calling workflow, such as [best of N](../best-of-n/SKILL.md) |

Use the matching row when the intent is clear. Honor any role and workflow already supplied by the user or a calling skill. If no row fits, infer the narrowest authorized role from the desired outcome and define what it should return. Use a reversible assumption for minor ambiguity. Ask only when the choice materially changes the outcome or requires new authorization.

For regular delegated implementation, also seek independent review when authorized and the finished change presents a material risk to data, migrations, permissions, concurrency, or a critical user flow. If required review cannot run, report that gap before calling the result complete.

## Run and accept the task

1. **Scope.** Define the outcome, boundaries, and a checkable completion criterion. Resolve missing facts from the repo or brief first. State consequential assumptions. When asking, give one focused question with a recommendation and continue independent work. For work split across agents, follow [multi-agent implementation](references/parallel-work.md) before dispatch.
2. **Choose a model.** Honor explicit model, provider, effort, and cost choices. Otherwise read [model preferences](../../models.md) and choose only a model listed there, exactly as named; do not substitute a similar model or infer a version that is not listed. If no listed model fits, ask the user before dispatching. Resolve the supported options for the active account and harness, and get authorization before replacing an explicitly requested model or using a new paid account. Before dispatch, confirm the chosen provider has usable quota and is available; if it is exhausted or unavailable, switch to another listed model that fits and report the change rather than waiting. Report the model and effort when observable. Prefer a stronger model for planning and review and an economical model for narrowly scoped implementation; compare cost per accepted change rather than token price.
3. **Capture the starting point.** For edits, record the base commit and working-tree status, including untracked files. Save pre-existing contents in overlapping paths. For review or verification, identify the exact candidate. When the harness creates a checkout during dispatch, give the worker the expected base and starting inputs to verify and record before task edits. Save evidence in a unique directory outside the repository. Record branch, worktree, stash, or tag state when the task can affect those resources.
4. **Send a self-contained brief.** Include the goal, absolute checkout path, scope, task and repository rules, relevant decisions and acceptance checks, and expected evidence. If the user names the files to review, give the reviewer that allowlist and report findings on those files. Specify whether the child may edit. Reviewers and verifiers work read-only in the repository. Git mutations follow the user's authorization. Use a fresh context and follow [dispatch instructions for the active harness](references/harness.md). Use [Evidence by role](references/evidence.md) when the outcome needs a defined evidence format. For worked briefs, see [Examples](EXAMPLES.md). When one request dispatches several background agents, wait until all requested results arrive before replying to the user; do not send per-agent interim updates or partial tables unless the user asks for progress.
5. **Accept the result.** Compare the implementation against the recorded baseline, including staged, unstaged, and new files. For separate review, use the explicitly requested workflow or the [default review loop](references/review-and-verify.md#review-loop). Run [independent verification](references/review-and-verify.md#verify-independently) when requested. When both are required, follow the [review and verification order](references/review-and-verify.md#when-both-review-and-verification-are-required). The lead checks the final candidate with [prove-it](../prove-it/SKILL.md) and distinguishes direct observations from worker reports. Return the final candidate and evidence, or the remaining blocker and what was checked.
