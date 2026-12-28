# Evidence by role

- **Implement:** Give the relevant checks and where constraints are enforced. For regressions and changed contracts, use the failure control in [prove-it](../../prove-it/SKILL.md). For refactors, show the preserved contract.
- **Verify:** Report observed PASS, FAIL, or NOT-COVERED with a reason for each uncovered outcome.
- **Review:** Give findings with location and confidence. Confirmed findings have a reproducible check or direct evidence. For an unverified finding, say how to check it. Label style judgments as judgments.
- **Research:** Give source links and passages that support the material claims.

Keep full output in the artifact directory and pass back the evidence needed to decide. Check that returned artifacts belong to this run. Record relevant processes and whether they were stopped. For decisive or disputed evidence, replay the check yourself when feasible.
