---
name: code-review
description: "Review a branch, pull request, commit series, or local changes against requirements, repository rules, and risks in the diff. Follow a saved plan phase by phase or focus on a requested risk."
---

# Code review

Read the applicable repository rules and establish one candidate. The lead follows these review steps directly unless the request authorizes delegation. When authorized, load [delegate](../delegate/SKILL.md) for read-only review by fresh subagents. Give each reviewer the relevant requirements and candidate, plus the files and guidance needed for their question. For an explicit architecture acceptance verdict, apply [architecture-review](../architecture-review/SKILL.md) to the same candidate and report its findings separately from requirements and diff risks.

## Select the candidate

Use a phased review when requested or when reviewing implementation against a saved phased plan with identifiable commit boundaries.

- For **committed changes**, resolve the base and target to commits. Use the specified branch or pull request tip as target and `HEAD` for the current branch. For a branch review use `git diff <base>...<target>` and list commits with `git log <base>..<target>`. For a single commit use its diff against its parent, or the empty tree for a root commit. Inspect source at the target, using `git show` or a matching snapshot when the checkout differs. Ask for the base or target only when it cannot be inferred. Stop with the reason if the requested refs cannot be resolved or scoped changes are empty.
- For **local changes**, `git diff HEAD` covers staged and unstaged tracked changes together. With an explicit base and a request to include local work, use `git diff <merge-base>` after resolving the merge base of the base and `HEAD`. For staged only use `git diff --cached`. For unstaged tracked changes only use `git diff`. List untracked files with `git status --porcelain --untracked-files=all` and include relevant contents when the scope includes them. An untracked-only candidate is valid. Give reviewers the same captured diffs and file contents or the same read-only snapshot. Report changes to the candidate during review and recheck affected findings.
- When reviewing **by commit or phase**, map the commits to the phases and review in dependency order. For each commit inspect its own patch and the source at that commit. If a phase spans several commits, use the diff from the first commit's parent to the last commit of the phase. For a merge review the integrated change against the first parent and avoid repeating findings already covered. Map ambiguous commits only as far as the evidence supports. Check what the plan requires at that point, including whether the intermediate state must work on its own. In a final pass check assumptions that cross phases. Include local changes only when requested, as a separate review scope.

## Choose what to check

- In a **general review**, check both the originating requirements and repo standards when they apply. Requirements cover missing or incorrect behavior, regressions, and changes outside scope. Use a spec or plan named by the user first, then the linked issue or a relevant repo document. Use the agreed tracker workflow when needed. If no spec is available, review what the evidence supports and state that full spec coverage could not be assessed. Standards cover applicable repository rules and material design risks. Skip findings already enforced by the tooling unless they explain a gap the tooling misses.
- In a **focused review**, frame each investigation around one named question. If delegation is authorized, assign distinct questions to separate reviewers where useful. If asked for a specialist review without named risks, choose up to two risks from the diff. Keep the requested scope when selecting guidance.

## Load guidance when the diff warrants it

- For **state or invariants**, use the repo rules and `design-lenses`. Identify who writes the state, which combinations or event sequences can violate the contract, and where the rule is enforced. Look for an existing test that would fail on a violating sequence or state the missing check.
- For **module boundaries or interfaces**, use `codebase-design` to trace what callers must know, where ownership sits, and what public behavior can be tested.
- For **React component composition**, use `vercel-composition-patterns` for changes to component APIs, variants, context or ownership of shared UI state. Read the rules relevant to the installed React version and the change.
- For **maintainability**, name a plausible future change that this diff makes harder and explain the cost. Use `code-maintainability` for an explicit maintainability audit or refactor.

Resolve named skills from the active catalog. If one is unavailable, apply the checks above and the applicable repository rules. Share the relevant criteria with reviewers so they can work from a fresh context.

## Report

Lead with actionable findings. Give the location, affected requirement or rule, triggering input or event order, impact, and evidence. Call out unverified claims and missing coverage. Keep Standards and Spec distinct for general review and identify the phase or commit for findings from a phased review. Combine duplicates in focused review while preserving material disagreements. When fixes are requested, resolve confirmed findings and recheck the affected behavior.
