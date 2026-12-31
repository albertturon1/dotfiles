# Tests and verification rules

Use when the diff adds or changes tests, test infrastructure, fixtures, seeds for tests, CI checks, or whenever judging the implementer's proof and verification claims. General rules U1–U10 apply; this file adds review criteria and points back to U4, U9 and U10 instead of restating them. For proof mechanics such as red-to-green runs, isolation setup, property-test wiring and mutation control, use `prove-it`; this file defines what acceptance evidence must show and what the reviewer must check.

## T1. Requirement as the oracle — judgment

Tests come from the requirement, decision or user scenario, not from the current implementation. Each acceptance criterion has at least one check; cover empty, error, unauthorized, offline, boundary and duplicate cases that the requirement names. If a requirement changed, update the test with the requirement, not merely to match new output. One happy-path test is not coverage of a feature.

Check:
- Which requirement does each test prove? Which requirement has no test at all?
- Would the test fail if the behavior were wrong in a user-visible way (wrong total, wrong field, wrong permission, extra item)?
- Are edge cases and unhappy paths present, not only the demo path?

Mechanical candidates: requirement-to-test matrix, coverage on changed behavior. Choosing meaningful cases is judgment.

## T2. Real surface and test with teeth — judgment

Acceptance evidence must exercise the user-visible surface: browser flow, HTTP request, CLI run, file output or database state. Unit tests serve pure logic and invariants where they make sense; integration and end-to-end tests use the real module and real dependencies where feasible, replacing only external boundaries. For a new guard, the author supplies red-to-green evidence as defined in `prove-it`; the reviewer checks that artifact rather than mutating code. Prefer the smallest check that would actually fail on the bug.

Check:
- Does the author's evidence include a failing-before result at the right assertion and a passing-after result?
- Does it exercise the module the user hits, or only a helper that mirrors it?
- Does the evidence cover the exact scenario reported (the real button, real route, real input, real locale)?
- Are both sides of the expectation stated: before/after or pass/fail with evidence?

Mechanical candidates: CI must run the relevant end-to-end and integration suites; mutation-check artifact produced in an isolated environment. Scenario selection and oracle quality are judgment.

## T3. Isolation, determinism and cleanup — judgment, largely mechanical

Acceptance tests should isolate their database, port, temp directory, account state or worktree and clean up after failure, leaving shared state untouched. They should not depend on execution order, wall-clock time, network availability or another test's leftovers. Fixtures should come from the schema or seed and be creatable from empty state. Use condition-based waits instead of fixed sleeps; see `prove-it` for execution mechanics.

Check:
- Can two tests or two worktrees collide on the same database, port or fixture?
- Does a failing test leave rows, files, servers or processes behind?
- Does the test pass after the database already contains real data? Does it work from a fresh environment?
- Are waits condition-based rather than sleep-based?

Mechanical candidates: unique temporary database and port per run, teardown assertions, CI check for stray processes or dirty `git status`. Isolation design is judgment.

## T4. No hacks that make tests pass — mechanical candidate + judgment

Tests must not disable the behavior under test to get green. Examples from web projects include turning off SSR, skipping hydration, using internal globals (`window.__...`), casting response types to make an assertion compile, using `networkidle` as a proxy for readiness, or adding sleeps until a race disappears; apply the same principle to stack-specific escape hatches. Do not assert implementation internals or add tests that only lock in a workaround. Do not exclude changed test directories from typechecking. Test-only helpers belong in the repository's test support layer and are typed and cleaned up.

Do not make tests pass by loosening the test contract or falsifying timing: never raise timeouts, add retries, relax assertions, or change test rules or thresholds to get green or make a measurement look better. Those changes hide real races and regressions. Fix the root cause or adopt a demonstrably faster architecture; if neither is possible within the task, ask for or delegate a better approach instead.

Check:
- Does the test depend on private globals, framework internals, `as` casts, type ignores or test-only production code?
- Does the diff change production code only to satisfy a test? Why?
- Which files actually reach the compiler, and does the change exclude any changed test directory from typecheck?
- Is a skip, `.only` or todo left behind?

Mechanical candidates: lint bans for `networkidle`, fixed sleeps, internal globals, `as unknown as`, `@ts-ignore`, `.only` and `.skip`; CI typecheck of test directories; end-to-end project config check. Intent of a test remains judgment.

## T5. Invariants and property tests — judgment, testable mechanically

For invariants from U4 and U10 that span many inputs or event sequences, acceptance evidence should include generated valid action sequences with an invariant check after every transition, an independent oracle, and the recorded seed and reduced counterexample on failure, as described in `prove-it`. Keep a permanent property test only when it guards a real invariant; otherwise use one-off evidence where the project allows.

Check:
- Does the evidence list the invariant and the inputs or states it applies to, rather than one example per input?
- Does the oracle compute from the requirement independently?
- Are invalid transitions rejected and valid ones preserved after every step?
- Is the failing seed and counterexample saved?

Mechanical candidates: property-test framework wiring, shrinking, seed captured in CI artifact. Choosing the property and oracle is judgment.

## T6. Test scope and maintenance — judgment

Add tests for new behavior and confirmed regressions; do not add tests that merely restate implementation details or test frameworks. Remove tests only when their requirement is gone, not because they are inconvenient. Slow end-to-end suites belong where the project's policy says (pre-merge or CI, not necessarily pre-commit). Unit tests do not replace end-to-end coverage of a user-visible flow. Keep test names about behavior, not ticket numbers or “test case”.

Check:
- Does the change update tests affected by the new behavior and explain removed expectations?
- Are there tests for an internal helper that would pass even if the feature broke?
- Does the project's verification policy require browser or end-to-end checks for this surface? Is that evidence present?
- Did the change leave screenshots, logs or fixtures in tracked files?

Mechanical candidates: test naming lint, changed-files test requirement, cleanup check, tracked artifact check. Scope judgment stays with the reviewer.

## T7. Evidence reporting — review-side rule

Follow U9. In test reports specifically, state the exact command, exit code, artifact path and what it proves. Passing lint, types or unit tests is not proof of user-visible behavior. A worker's summary is not evidence; open the artifact or rerun the check in isolation where the read-only boundary allows it. State NOT-COVERED and why when a surface cannot be tested locally.

## T8. Proof failure control — judgment

Before accepting a proof, require evidence that the check can fail: the author's isolated mutation or red run at the right assertion, followed by the restored passing result, recorded as described in `prove-it`. The reviewer does not mutate code to test this; if the artifact is absent, report the gap and the check the author must run. A test that passes against both the broken and fixed code proves nothing.
