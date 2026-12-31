---
name: project-verification
description: Build, extend, or run a reusable verification procedure when explicitly invoked or when the task calls for a repeatable check in the repository. For proving a single change, use prove-it and assemble a focused check from existing tools when needed.
---

# Project verification

Build the recipe once per repository and reuse it in every change. Stay harness-agnostic: use the repository's own runtimes, scripts, browsers and tests, with no dependency on Claude Code or Cursor.

**An invocation by name is enough to start.** Run or extend the existing recipe when it fits. If there is none, build the smallest reusable command that exercises the relevant flow with the repo's tools. Expand it into a project-wide recipe when that is the goal. Choose flows from the existing code and tests, make reasonable defaults, and run the result.

1. **Detect the stack and existing pieces.** Do not assume JavaScript, Bun or Playwright. Read `AGENTS.md`, `README`, the build and task runners (`package.json` scripts, `Makefile`, `justfile`, Gradle, Maven, Cargo, Go modules, Python project files, Composer and similar), test and end-to-end configs, testing docs, scripts, dev and preview commands, fixtures, seeded accounts, fault toggles and cleanup hooks. Use whichever of them the repository already has; add no dependency or parallel stack without asking. If no runner exists, use plain shell or the language's standard tooling.
2. **Write the recipe in the repository.**
   - Add one entry point in the existing task runner, named and implemented in that stack (examples: `bun run verify -- <flow>`, `npm run verify`, `make verify`, `just verify`, `go run ./cmd/verify`, `python -m verify`, `./scripts/verify`). It runs one flow or all flows, prints PASS or FAIL, writes evidence, always cleans up and exits nonzero on failure.
   - For multiple flows, keep the flow map in code and provide a way to list it. Keep exact assertions, error paths, and cleanup in the checks that execute them.
   - Fail early with a clear instruction when required configuration or tools are unavailable. Add a separate preflight command when setup is complex or routinely fails.
   - Wrap existing tests or browser automation instead of duplicating them. A verification-only browser config can add evidence capture (screenshot after each test, trace per test, video on failure, machine-readable report) and an ignored output directory without touching the normal test config. Use the repository's browser tool when no browser automation exists; a CLI or HTTP flow is fine for non-visual behavior.
   - Record provenance in each evidence summary: commit, branch, dirty working tree state, tool/runner version and browser version. That lets a reviewer know which code and environment produced the artifact.
   - Document prerequisites, how to run the check, evidence location, and known limits in the repo's existing operational documentation when needed. Point to the executable checks for details.
   - When useful, add a short repository-local `SKILL.md` that points agents to the command, `--list`, and the code, plus a one-line pointer in `AGENTS.md`. Do not list all flows in the skill; let the command print them.
3. **Make it real.** Exercise the flows promised by the recipe on the real surface and include a relevant failure or boundary case. Open at least one artifact and confirm cleanup preserves the starting worktree state apart from intended changes. For a project-wide recipe, also exercise setup from a fresh checkout or isolated worktree.
4. **Prove the check can fail.** On an isolated copy or in the scratch worktree, break the behavior the flow claims to catch and confirm the flow fails with evidence; restore and rerun to PASS. A flow that cannot fail is not proof.
5. **Use it.** Before reporting done, run the relevant flow and report PASS, FAIL or NOT-COVERED with the evidence path. When a surface cannot run locally (device hardware, third-party service, production-only service worker), name the gap and the real route that covers it.
6. **Report back in plain language.** Say what you added, how to invoke the command in the next task, which flows exist and what evidence you observed, where the evidence lives, and what remains uncovered. The user should not need to remember or paste any setup prompt.

## Pitfalls seen in practice

- If each flow starts its own test process and global setup creates fixture accounts, reset the isolated test database per flow, not once per command; otherwise the second flow can fail on duplicate fixtures.
- Never reset or write the development database for verification; isolate a dedicated test database and leave untracked evidence under an ignored directory.
- If the repository has no safe isolation (shared/staging database, single live instance), use the closest safe boundary it provides: dedicated test database or schema, transaction rollback, ephemeral container, temporary data directory. If none exists, do not reset or double-drive a shared instance: make the recipe refuse that path and state the limitation and manual prerequisite.
- In skills and README files, never put secrets, tokens, or duplicated flow behavior that will go stale; keep one source of truth in code.
