---
name: ship-it
description: Assess whether an existing branch is ready to merge, or integrate it locally when requested and the repository permits it. Use for "czy można mergować" or "scal lokalnie do main".
---

# Ship it

## Assess readiness

Use this mode for questions such as "czy można mergować?". Read the repo's merge rules, inspect the candidate and available checks, and report readiness and gaps. Leave the branch, commits, and remote review request as they are. Treat unavailable or stale evidence as unverified. If the repository requires review through a request, explain the required path and report any known missing approvals.

## Integrate an existing branch locally

1. Use this mode only on a request to merge an existing branch and when the repository permits local integration. Resolve the intended source and base from the request and repo rules. If a hosted review request is required, use the authorized repository workflow instead of integrating locally.
2. Record worktree status and the intended commits. Preserve unrelated edits and exclude them from any commit. If changes overlap and cannot be separated safely, report the blocker. Update the base information as authorized. For a stacked branch, use the applicable parent. Check for foreign commits, including earlier changes already squash-merged. If their boundary is clear, rebase with `--onto` to replay only the intended commits. Resolve mechanical conflicts and ask when a resolution needs a product decision.
3. Use [prove-it](../prove-it/SKILL.md) and the repo's required checks on the final candidate. If a check fails, compare against the base when feasible and label the result as branch failure, pre-existing failure, or unverified. Follow the repo's policy for pre-existing failures. Stop if a required check is unresolved or the candidate no longer matches the evidence.
4. Integrate with the repo's documented local merge or squash method. Push only within the task's authorization. Report the resulting commit, tests or evidence, and whether the result is local or published.
