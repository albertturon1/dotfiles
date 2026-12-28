---
name: model-council
description: Get independent proposals from different models, have fresh judges compare them without author names, and synthesize a recommendation. Use for a design or architecture decision without a decisive automated measure.
---

# Model council

1. Load [delegate](../delegate/SKILL.md). State the decision, constraints, and criteria before dispatch. Infer criteria from the decision if the user gives none. Ask two distinct available models listed in [model preferences](../../models.md) by default for independent proposals under the same brief; never substitute a model outside that list. Honor an explicit count within the available models and budget. If fewer than two are available, report that the council could not run.
2. Give fresh judges the same criteria and proposals labeled neutrally. Remove author and model identities, preserve substantive content, and vary proposal order between judges where practical. Ask for criterion-by-criterion comparisons, tradeoffs, and disagreements before ranking. Use one fresh judge by default. Honor an explicit judge count within the available capacity and budget. Proposal and judging sessions are read-only.
3. Recommend a choice or a coherent combination. Explain decisive tradeoffs, unresolved disagreements, and what evidence would change the recommendation. Treat implementation as a separate step unless the request includes it.

Example: `$model-council How should we migrate the export format without forcing all clients to upgrade together?`
