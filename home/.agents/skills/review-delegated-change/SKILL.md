---
name: review-delegated-change
description: Review a delegated patch against the task and applicable design rules. Use when asked to review a delegation or when accepting delegated work with material state, concurrency, or data-loss risk.
---

# Review a delegated change

Review in read-only mode. When a separate review is authorized, use one fresh reviewer with the task brief, applicable rules, dispatch baseline, and changed files. The coordinating agent owns the acceptance decision.

1. **Establish scope.** Compare against the dispatch baseline. Include task changes in commits, staged and unstaged edits, and new files. When the checkout contained prior edits, use saved starting content for overlapping files. Report any scope you cannot attribute. Use the brief and repository rules as the sources of truth.
2. **Check design rules.** Trace affected state, its writers, and which transition owns each update. For an implicit state machine, cite the coupled fields, an invalid combination they allow, and competing paths where present. For each material invariant, identify the enforcing type, boundary, transition, or test. A documented constraint violation blocks acceptance even when tests pass.
3. **Check the requested behavior.** Trace the acceptance criteria through the public entry points. For regressions, inspect the counterexample, the expected failing assertion, and the passing result. Check whether generators reach the risky inputs and whether state assertions run at each relevant transition. For concurrent changes, check the ordering that can break the invariant.
4. **Report findings first.** For each finding, give severity, file and line, the applicable rule or requirement, and a concrete failing input, event order, or code path. Mark missing evidence as unverified. Report material findings and uncovered behavior, then give an acceptance verdict. Keep full logs outside the conversation and link only the evidence needed to decide.
