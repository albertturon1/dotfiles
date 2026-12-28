---
name: prune-tests
description: Review and prune a test suite so every remaining test guards intended behavior. Use when asked to audit, prune, delete, simplify, de-duplicate, or clean up tests, especially when tests are redundant, slow, brittle, coupled to implementation, or when deciding whether deleted tests should stay deleted.
---

# Prune tests

Remove tests that guard nothing worth guarding, and keep every test that catches a real regression. Optimize for trustworthy coverage per maintenance cost, not for a smaller test count.

## Decision standard

For every candidate test, answer both questions before touching it:

1. **What production change makes this test fail?** Name the behavior or invariant that would regress.
2. **If this test is deleted, what concrete failure gets through undetected?** Name the input, state, or side effect that no remaining test covers.

Keep the test when it protects intended behavior and no remaining test catches the same regression with equal or greater strength. Rewrite, merge, or delete it only when the answers show it protects nothing unique.

A test can guard more than user-visible behavior. Data integrity, authorization, privacy, transactions, migrations, offline storage, cache boundaries, and test-infrastructure safety are intended behavior too.

## Classify what the test protects

- **Product behavior:** inputs and outputs, UI flows, validation, errors, edge cases.
- **System invariant:** permissions, security, consistency, transactions, rollback, data isolation.
- **Cross-layer contract:** API to service to database, server to client hydration, seed/reset behavior, offline persistence.
- **Developer infrastructure:** worktree or database isolation, schema/seed fingerprints, destructive helpers, build and reset safety.
- **Implementation detail:** private state, internal call order, helper return values with no caller-visible consequence.
- **Nothing or the past:** assertions about types, the browser platform, a mock echoing itself, or removed code staying gone.

Tests in the first four groups are usually worth keeping. Tests in the last two groups are pruning candidates.

## Rules

- **A duplicate needs the same oracle, inputs, failure mode, and strength.** Tests at different levels are not automatically duplicates: a component or E2E test rarely covers every edge case of a fast unit test. Delete the weaker copy only when a surviving test covers everything the removed test would catch.
- **TypeScript is not runtime protection.** Types do not verify seeded data, non-empty collections, parsed JSON, permission outcomes, cache contents, or side effects. Do not delete a runtime invariant test because a type exists.
- **Test behavior, not the test double or the helper.** Delete tests that assert what a mock was told to return, call a mocked unit under test, or pin the shape of a private helper whose public behavior is already covered. Keep tests that prove a real boundary contract with a dependency replaced at that boundary.
- **Thin infrastructure tests still count as behavior when their failure has real consequences.** A test proving that E2E resets only its own database and preserves other databases is not "nothing". Prefer a test that exercises the real side effect over one that merely compares a generated config value with the function that generated it.
- **Prefer rewrite or merge over delete when valuable coverage exists.** Move assertions to an observable contract, combine duplicate cases only if every case, ordering, and failure mode survives, and keep fast focused tests when component/E2E coverage would be slower or weaker.
- **Protected categories require a replacement or explicit human decision before deletion:** security, authorization, permissions, transactions, data migrations, schema/seed/reset safety, offline/cache behavior, concurrency, and destructive tooling. Do not delete these merely because they are cross-cutting or indirect.
- **Do not remove production code in the same pass** unless it is demonstrably used only by the deleted test, has no other callers, and deleting it is in scope and approved. Otherwise leave the production code untouched and report it.
- **Expected values must not repeat the implementation.** Compute them from a specification, fixture, or hand-written literal, not from the same function or helper under test.

## Workflow

1. **Establish scope and baseline.** Read repository rules, test setup, and production code. Note uncommitted changes; do not reset, stash, stage, or commit unless asked. Group tests by the behavior or invariant they protect.
2. **Evaluate every candidate.** Classify the protected contract, check what survives elsewhere, and identify the concrete regression each deletion would expose.
3. **Decide.** Keep, rewrite, merge, or delete. Record the reason and any replacement test in a table:

   | Test | Protected contract | Decision | Regression if deleted / why safe | Replacement or retained coverage |
   |---|---|---|---|---|

4. **Edit conservatively.** Preserve existing unrelated changes. Keep production code unchanged unless removing a proven test-only seam was explicitly requested. Do not delete tests merely to reach a count.
5. **Verify.** Run the repository's feedback command, targeted tests, and the relevant integration/E2E suite. If a suite cannot run, say which and why. Confirm every removed test left either no real coverage loss or a stronger named replacement.

## Done when

- Every remaining test fails on a real behavior or invariant regression and fails for no other reason.
- Every deletion has a named reason why the regression it would have caught is either not meaningful or still covered elsewhere.
- Protected categories retain coverage or have an explicit, documented replacement decision.
- No duplicate test guards the same behavior with the same strength, and no test asserts implementation detail, types, the platform, or removed code.
- Production code is untouched unless its test-only status was proven and approved.
