# Review and verify delegated work

## Review a delegated patch

Compare the task brief and repository rules against the full patch from the dispatch baseline. Include changes in commits, staged and unstaged edits, and new files. Use the saved baseline for overlapping prior edits and state any scope you cannot attribute.

For state or data risks, trace writers, ownership of transitions, and how each affected invariant is enforced. For an implicit state machine, identify the coupled fields, an invalid combination, and the paths that can reach it. Trace acceptance criteria through the normal entry points. For regressions, inspect the failing assertion and passing result. For concurrent changes, check the event order that could break the invariant. Treat a design constraint violation as blocking even when tests pass.

When a separate review is authorized, give one fresh reviewer the brief, rules, baseline, and candidate. Findings include severity, location, the applicable requirement, and a concrete failing input, event order, or path. Mark missing evidence as unverified. The coordinator decides acceptance.

## Review loop

Use this loop for delegated implementation with independent review. Count the initial review as round one and allow at most three rounds total.

1. Give the first reviewer the original task, acceptance criteria, repository rules, baseline, exact candidate, and verification results. Review the full candidate. Ask for approval or changes, with a stable identifier and evidence for each material finding.
2. The lead checks each finding against the task. Send confirmed, in-scope fixes back to the original implementer in the same checkout when the session can resume. If that is unavailable or the implementer is stuck on the same finding, hand the exact candidate and open findings to a new implementer. Record the evidence for disputed findings. Minor or out-of-scope suggestions do not require another round.
3. If a material finding is open or behavior changed after review, give a separate read-only reviewer the exact updated candidate, changes since the last round, and open findings with the lead's evidence. Check affected behavior again. Stop when the current behavior is approved, material findings are resolved, and the final evidence covers it.
4. If the third round ends without approval, report the remaining issues, evidence, and recommended next decision. If a material requirement is ambiguous, ask as soon as the lead has ruled out an answer from the brief or repo. Preserve the candidate for inspection.

## Verify independently

Decide from the brief and confirm from the finished diff. If the user requested a separate verification step, run it even if the lead or reviewer already checked the behavior. Otherwise, reuse an independent reviewer's evidence when it covers the acceptance behavior on the same candidate. If independent verification cannot run, the lead can still run the checks and report who verified the result and which independent check remains outstanding.

After implementation, give one fresh verifier the original requirements, acceptance criteria, repository rules, and the exact candidate. Supply any uncommitted changes needed to reproduce it. Keep the implementer's discussion and verdict out of the brief.

Ask the verifier to exercise the normal entry points and report observed results and coverage gaps using [prove-it](../../prove-it/SKILL.md). Preserve the reviewed checkout. Use isolated state for checks that create files or modify data. Resolve confirmed findings within the implementation scope and recheck affected behavior on the final candidate.

## When both review and verification are required

Follow any sequence specified by the user. Otherwise, verify independently before review and resolve confirmed findings before sending the candidate to the reviewer. After any behavior-changing fix, recheck affected behavior using the required verification method.

Record which candidate the reviewer approved. If later verification findings lead to a behavior-changing fix, approval covers only the earlier candidate. Send the updated candidate back through the same review workflow with the existing round count. After the round limit, report that approval of the current candidate is outstanding.
