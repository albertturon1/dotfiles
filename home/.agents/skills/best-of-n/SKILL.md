---
name: best-of-n
description: Compare runnable prototypes or independent implementations from the same starting point, with shared scenarios or an objective score. Use model-council for comparing proposals without building them.
---

# Best of N

1. Load [delegate](../delegate/SKILL.md). For requests to see alternatives or drafts, use exploration. For requests to optimize or select by an objective measure, use scored selection. Define a common starting snapshot and scenarios. In scored selection, also fix mandatory checks, the score and its direction, and any tie rule before dispatch. Preserve the evaluator outside candidate edits. Use two candidates by default. Honor the requested count when isolation and capacity support it.
2. Give every candidate the same goal and starting snapshot in an isolated checkout. For exploration that requests different approaches, assign each candidate a distinct approach while keeping the scenarios and constraints common. Pass intended uncommitted inputs as an exact patch and any new files. Have every worker establish and record the same starting contents before task edits. If a candidate cannot start from that snapshot, exclude it from the comparison and report why. Keep candidates unaware of other attempts. Use the same fixtures, commands, and conditions. Measure timing-sensitive candidates without overlapping benchmark runs when they share hardware.
3. Check each candidate against the common scenarios. In exploration, compare the actual designs on the requested distinction. If designs overlap there, identify them as duplicates and report any missing distinct variant. Show the runnable drafts, observed behavior, and tradeoffs. Link the code and demonstration for each draft and report any scenario it could not exercise. Keep the candidates isolated and leave the choice to the user. In scored selection, disqualify failures of mandatory checks and report scores, failures, and the winner, tie, or lack of a qualifying candidate. Apply a candidate only when authorized and rerun its acceptance checks after applying it.

- Exploration: `$best-of-n Show two navigation engine drafts with distinct history mechanisms. Exercise back navigation, deep links, and state restoration in each.`
- Scored selection: `$best-of-n Speed up CSV export. Keep the output fixtures identical and rank candidates by elapsed time on the same input.`
