---
name: prove-it
description: Verify a change or research claim with evidence that could have contradicted it. Use before reporting a change done, and for proof of behavior, performance, research findings, or failure handling.
---

# Prove it

The lead owns the evidence for the final candidate, including delegated work and fixes after review. Use evidence suited to the claim:

| Claim | Evidence to save |
| --- | --- |
| Bug fixed | The same scenario on the original and fixed versions, with the observed failure and success. Save the relevant outputs, screenshots, traces, or recordings. If the original failure could not be reproduced, report that gap. |
| New behavior works | A run through the normal entry point showing the requested outcome and a relevant boundary or failure case. |
| Performance improved | Baseline and final measurements with the same workload and conditions. Save the command, raw results, and how the comparison was made. |
| Research conclusion is supported | Sources and relevant passages for decisive claims. Save reproducible observations or experiment results when they apply. Distinguish evidence, inference, and uncertainty. |

For research without an implementation, check the material claims against the cited evidence and report limitations. For changes, run the steps below in order.

1. **Behavior.** Write each user-visible outcome as one checkable sentence. Done when a stranger could check each sentence.
2. **Surface.** First look for the target repository's own verification commands and surfaces and use them; do not invent repo-specific files. Check its manifests, AGENTS instructions and docs for every verification command, including E2E/browser suites and separate builds such as offline or production. If a browser/E2E suite exists and the change touches user-visible flows or shared behavior, final acceptance runs the repository's full E2E command across configured browsers, plus any separate offline/production suite. Targeted specs are for the inner loop, not final proof. If the existing checks cannot establish the result, assemble a focused check from the repo’s tools and normal entry points. Keep one-off scaffolding outside tracked files. Load [project-verification](../project-verification/SKILL.md) when building a reusable recipe is in scope. Name where a user observes the outcome (browser page, CLI output, API response, file, agent config) and observe it there. State what the environment cannot reproduce (device hardware, safe-area insets) and name the real route to prove it. Done when every outcome has a surface or a stated gap.
3. **Proof type.** Use the cheapest proof that can fail: an existing check, a repro script, a real-surface flow (browser or `agent-browser`, CLI, HTTP), or a property-based test for an invariant over many inputs. Integration and end-to-end tests are preferred over unit tests; when E2E exists, run it before falling back to ad-hoc browser scripts, and reserve `agent-browser` for exploratory or visual checks not covered by E2E. Do not add a unit test unless the user asks or the change fixes a confirmed regression. A test is kept permanently only when it catches a realistic regression that existing checks miss and users would hit, or guards high-consequence behavior; otherwise the proof is one-off, lives outside tracked files, and is not a test file. Never write a test marked temporary or to be deleted before merge. The same rule applies to property-based tests: keep one permanently only when it guards a real invariant, otherwise run it as one-off proof.
4. **Isolation.** Run against throwaway or local state. Shared or production data stays untouched.
5. **Control.** For each distinct regression a check claims to catch, run the unchanged check on the pre-fix code or a minimal deliberate mutation in an isolated copy. Confirm that the assertion for the named behavior fails. Setup, substitute, and unrelated failures are invalid controls. Restore the implementation and rerun the same check. If a valid mutation survives, strengthen the check or drop it if existing coverage already catches the regression. For an intentional behavior change, verify the new contract against the old and new implementations and check nearby behavior that should be preserved. For a refactor, both implementations should satisfy the preserved contract. Use a deliberate mutation to verify a new permanent check’s sensitivity when the pre-fix state is unavailable or cannot serve as a valid control. For interception or fault tooling, first observe the injected failure at the boundary it controls.
6. **Unhappy paths.** Exercise a relevant failure or boundary case on the real surface. Select additional reachable cases by impact and the changed behavior. For example, test timeouts or offline handling when network behavior changes and denied access when permissions change. Report uncovered material cases and why they remain uncovered.
7. **Evidence.** Save artifacts and list their absolute paths. Report `PASS`, `FAIL`, or `NOT-COVERED` per outcome. For a regression, record the scenario, command, failed assertion, and passing result. For generated failures, record the seed, reduced counterexample, and replay settings. For a real-surface flow, keep the trace, screenshots, or command transcript. Open at least one artifact yourself before reporting.

When authorization includes delegating verification, a verifier can run steps 2–7. Load `delegate` with role `verify`.

Tools, commands, and worked examples: [EXAMPLES.md](EXAMPLES.md).
