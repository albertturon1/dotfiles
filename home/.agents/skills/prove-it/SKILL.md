---
name: prove-it
description: Prove a change works by observing it work, with evidence that could have shown failure. Use before reporting a change done, and when the user asks for proof, empirical verification, irrefutable evidence, or an unhappy-path check.
---

# Prove it

Run the steps in order. Each ends on a criterion.

1. **Behavior.** Write each user-visible outcome as one checkable sentence. Done when a stranger could check each sentence.
2. **Surface.** Name where a user observes the outcome (browser page, CLI output, API response, file, agent config) and observe it there. State what the environment cannot reproduce (device hardware, safe-area insets) and name the real route to prove it. Done when every outcome has a surface or a stated gap.
3. **Isolation.** Run against throwaway or local state. Shared or production data stays untouched.
4. **Control.** For each distinct regression a check claims to catch, run the unchanged check on the pre-fix code or a minimal deliberate mutation in an isolated copy. Confirm that the assertion for the named behavior fails. Setup, mock, and unrelated failures are invalid controls. Restore the implementation and rerun the same check. If a valid mutation survives, strengthen the check or drop it if existing coverage already catches the regression. For an intentional behavior change, verify the new contract against the old and new implementations and check nearby behavior that should be preserved. For a refactor, both implementations should satisfy the preserved contract. Use a deliberate mutation to verify a new check's sensitivity. For interception or fault tooling, first observe the injected failure at the boundary it controls.
5. **Unhappy paths.** For each network call or input the change touches, exercise: error response, timeout or slow response, offline, empty, unauthorized, malformed. Mark each `PASS`, `FAIL`, or `NOT-COVERED` with the reason. Done when no path is unmarked.
6. **Evidence.** Save artifacts and list their absolute paths. Report `PASS`, `FAIL`, or `NOT-COVERED` per outcome. For a regression, record the scenario, command, failed assertion, and passing result. For generated failures, record the reduced counterexample and replay settings. Keep a focused regression test for the confirmed bug and the property test that found it. Open at least one artifact yourself before reporting.

When delegation is authorized, a verifier can run steps 2–6. Load `delegate` with role `verify`.

Tools, commands, and worked examples: [EXAMPLES.md](EXAMPLES.md).
