# Examples

Worked cases for [SKILL.md](SKILL.md). Pick the nearest one; adapt the shape, not the wording. `<artifacts>` stands for the run's artifact directory.

## Choose a model with the active account

- The plan names the files, expected behavior, and test. Use the precise-edit candidates in [model preferences](../../models.md). If two permitted providers offer the same model, use the session's preferred route and the model ID from that route.
- The user is waiting for a review result. Compare the eligible review candidates for speed and cost. A review that can run in the background leaves more room to prioritize cost.
- The user requests a model the active account cannot run as a child. Report the mismatch and use an alternative only if the user allowed it. When the request leaves the model open, choose another eligible review candidate.

For planning in a large unfamiliar repo, give each authorized code-exploration delegate a distinct question and source area. Ask for the answer, file and line evidence, and unresolved questions. The planner verifies the code contracts that drive the decision and records them in the plan for the execution session.

## Do it yourself

- A two-file rename. The brief costs as much as the edit.
- "Make the settings screen feel better." The design decision is open, and nothing can check done.
- A fix that depends on what was said ten messages ago and was never written down. Write it down first, then decide again.

## Implement in the background

Situation: the decisions are closed in the user's spec and the conversation moves on to the next feature.

```
Goal: implement CSV export as specified.
Working directory: <checkout>
Read first: AGENTS.md, and the spec at <location the user gave> (sections "Implementation Decisions", "Testing Decisions").
Role: implement. Edit only inside <checkout>. No commit, merge, push, or branch switch. Base: <sha>.
Artifact directory: <artifacts>
Done when, with evidence you choose:
  - a check for the export exists, fails before your change, and passes after it;
  - the endpoint returns a CSV whose first line is the header row `id,name,created_at`.
Report: for each command its text, exit code, output file path, excerpt; PASS/FAIL per line above; processes started with ports; artifact paths.
```

Post-check: compare the complete task diff and targeted check against the dispatch baseline.

## Verify with a browser

Situation: the change is finished, and you want proof in the real UI without spending the main context.

```
Role: verify. Make no change inside the repository.
Read first: AGENTS.md, then run `agent-browser skills get core`.
Artifact directory: <artifacts>
Done when, for each outcome, a screenshot in <artifacts> and the page text that shows it:
  1. Empty cart shows "Your cart is empty".
  2. With one item, the total equals the item price.
  3. With the API aborted, the error banner appears (include the request log).
Report: per outcome PASS/FAIL/NOT-COVERED with the reason, absolute screenshot paths, the port of the dev server you started.
```

Post-check: open at least one screenshot you choose yourself.

## Review a delegated state change

```
Role: review. Make no change inside the repository.
Goal: follow the delegated patch review instructions in references/review-and-verify.md for the autosave patch, including new files.
Scope: <changed paths>, compared with <dispatch baseline>.
Constraints: one transition function owns save state; an older response must
not replace the latest saved version. See <plan> for the state table.
Artifact directory: <artifacts>
Report: blocking findings with locations and failing event order, uncovered
behavior, and the exact replay command for any observed regression.
```

Post-check: resolve material findings before accepting. If an observation determines whether the patch is accepted, rerun it in isolation.

## Research

```
Role: research. Make no change inside the repository.
Goal: find how <library> handles <case>.
Done when: each claim cites the URL and quotes the passage; a claim with no source is listed under "not found".
Report: claims with sources, then "not found".
```

Post-check: open the source of the claim you rely on most.

## Briefs that go wrong

| Brief | Why it fails |
|---|---|
| "Implement what we discussed." | The discussion is not in the delegate's context. Point to a file or put the decisions in the brief. |
| "Done when it works." | Nothing observable, so the report can say PASS about anything. |
| "Report a summary of what you did." | A summary hides the evidence. Ask for captured output paths. |
| One brief with `implement` and `review` | The author reviews their own work. Dispatch the review as a separate delegate. |
| "Save screenshots in /tmp/verify" | Two parallel delegates collide, and old files pass "path exists". Give each run its own directory. |

## Where the decisions come from

Decisions go stale quickly, so keep them out of the repository and scope them to one task.

- Large task: point to the existing plan or spec and name the sections that govern the assigned slice. Include implementation constraints, acceptance checks, and boundaries on scope.
- Medium task: a short decisions note in the scratchpad directory, deleted when the task ends.
- Small task: the decisions sit in the brief; no file.

Whichever form you use, state in "Done when" how the result will be observed: a spec says what to build, not how you will check it.
