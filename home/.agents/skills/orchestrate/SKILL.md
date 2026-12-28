---
name: orchestrate
description: Turn a large or parallel job into numbered, reviewable tasks, dispatch economical workers in isolated worktrees, review with a stronger model before the user, and track results in one inbox. Use when a change spans several tasks, multiple agents, or model routing.
---

# Orchestrate

Use for multi-task work. For a single small change, use one agent directly. Dispatch details live in [delegate](../delegate/SKILL.md), proof rules in [prove-it](../prove-it/SKILL.md), and project checks in [project-verification](../project-verification/SKILL.md).

## Roles

- **Lead** (strong model): plan, split tasks, choose models, review diffs, run acceptance checks, decide when to escalate.
- **Workers** (economical model): implement one task in an isolated worktree and return commits or a diff plus evidence. Workers never edit the plan or another worker's files.
- **Independent reviewer** (strong or different model, read-only): before the human, read the diff and repository rules, try to falsify the change, and run checks. Use `architecture-review` for judgment rules and `code-review` for general review.

## Steps

1. **Plan.** The lead works alone first: read the codebase and any existing spec or plan (for example the output of `to-spec` or `to-tickets`) and write or complete the plan outside tracked files, for example `<artifact-dir>/<date>-<slug>/plan.md`. Do not write a second spec when an adequate one already exists; fill only the missing fields below. State the goal, non-goals, constraints and invariants, architecture notes, acceptance and proof. Break the work into numbered tasks `T1..Tn`, each a reviewable change with allowed and forbidden paths, dependencies, acceptance command and expected evidence. Aim for small diffs; split mechanical work along interfaces and callers. List open questions explicitly. If questions need code or source investigation, write them as read-only research tasks `R1..Rn`; research agents return findings and never edit files. If the repository has no verification recipe, create one first with `project-verification`.
2. **Dispatch.** Give one task per worker run with a self-contained brief and fresh context through `delegate`. Parallel workers get separate worktrees and one writer per file. Keep the full conversation and history in the lead, not in the worker brief. Record the task id, worktree or branch, baseline and start time in the inbox.
3. **Collect.** Keep one inbox table: task, status, model, worktree, evidence, cost. A worker finishes its task and returns; the next task gets a new brief instead of continuing the old context.
4. **Review before the human.** The lead reads the diff and runs the acceptance command itself; a worker summary is not evidence. Check test quality and repository rules. For high-risk changes (concurrency, data, auth, migrations, architecture), send a fresh read-only reviewer. Fix clear failures with a new brief; after one or two failed attempts escalate to a stronger model or the user instead of retrying the same worker.
5. **Hand to the human.** Present the task, diff stat, proof path, checks run, residual risks and one decision. The human accepts or rejects. Integrate accepted work on one branch and update the inbox.
6. **Learn.** Record cost per accepted change, counting retries, review and human time. Turn repeated mistakes into a check, script, skill or one rule with `retro`.

Do not run a swarm for small work; orchestration overhead can cost more than the task. Keep the lead's context small: plans, briefs and results, not raw logs. Worked example with a complex change: [plan, research and workers](references/example.md).
