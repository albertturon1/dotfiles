---
name: best-of-n
description: Run multiple independent implementations of the same task and select a winner using a common automated check and score. Use when candidates can be evaluated objectively.
---

# Best of N

1. Load [delegate](../delegate/SKILL.md). Before dispatch, fix the starting snapshot, acceptance checks, score and its direction, and any tie rule that affects selection. Preserve the evaluator outside candidate edits. Use two candidates by default. Honor the requested count when isolation and capacity support it.
2. Give every candidate the same task and starting snapshot in an isolated checkout. Pass intended uncommitted inputs as an exact patch and any new files. Have every worker establish and record the same starting contents before task edits. If a candidate cannot start from that snapshot, exclude it from the comparison and report why. Keep candidates unaware of other attempts. Use the same fixtures, commands, and conditions. Measure timing-sensitive candidates without overlapping benchmark runs when they share hardware.
3. Run the common evaluation on the actual candidates. Disqualify failures of mandatory checks. Report scores, failures, and the winner or tie. If no candidate qualifies, report that outcome. If the task authorizes applying the result, apply the selected change and rerun its acceptance checks.

Example: `$best-of-n Speed up CSV export. Keep the output fixtures identical and rank candidates by elapsed time on the same input.`
