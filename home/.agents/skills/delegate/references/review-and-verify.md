# Review and verify delegated work

## Review a delegated patch

Compare the task brief and repository rules against the full patch from the dispatch baseline. Include changes in commits, staged and unstaged edits, and new files. Use the saved baseline for overlapping prior edits and state any scope you cannot attribute.

For state or data risks, trace writers, ownership of transitions, and how each affected invariant is enforced. For an implicit state machine, identify the coupled fields, an invalid combination, and the paths that can reach it. Trace acceptance criteria through the normal entry points. For regressions, inspect the failing assertion and passing result. For concurrent changes, check the event order that could break the invariant. Treat a design constraint violation as blocking even when tests pass.

When a separate review is authorized, give one fresh reviewer the brief, rules, baseline, and candidate. Findings include severity, location, the applicable requirement, and a concrete failing input, event order, or path. Mark missing evidence as unverified. The coordinator decides acceptance.

## Verify independently

Decide from the brief and confirm from the finished diff. Use independent verification for a plausible failure with material consequences, such as lost data, invalid state after retry or concurrent events, changed access, a risky migration, or a regression in a critical flow. Routine edits with a direct acceptance check can be checked by the coordinator. Honor authorization and budget limits. Reuse an independent reviewer’s evidence when it already covers the acceptance behavior on the same candidate. If a fresh verifier is unavailable, run the checks as coordinator and say who verified the result.

After implementation, give one fresh verifier the original requirements, acceptance criteria, repository rules, and the exact candidate. Supply any uncommitted changes needed to reproduce it. Keep the implementer's discussion and verdict out of the brief.

Ask the verifier to exercise the normal entry points and report observed results and coverage gaps using [prove-it](../../prove-it/SKILL.md). Preserve the reviewed checkout. Use isolated state for checks that create files or modify data. Resolve confirmed findings within the implementation scope and recheck affected behavior on the final candidate.
