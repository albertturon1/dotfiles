# Tooling, configuration and workflow rules

Use when the diff touches dependencies, package/build/test/lint/format config, scripts, environment, hooks, CI, documentation rules, branches, worktrees or databases as part of development workflow. General rules U1–U10 apply; this file adds tooling-specific checks and points back to U1, U8 and U9 instead of restating them.

## W1. Use the existing toolchain first — judgment, partly mechanical

Read the repository's manifests, scripts, task runner, existing config and docs before accepting anything new. Reuse the project's scripts, compiler paths, test runner and lint setup. Do not add a parallel config file, loader, wrapper script, dev binary or second framework when an existing one or a single documented flag does the job. Check official docs in the way W6 requires. Verify changes with the repository's own check command or commands.

Check:
- Does the repo already have a command or config for this? Why is a new file needed?
- Are custom value or logic wrappers duplicating a library or framework feature?
- Is an old tool left installed, auto-started or referenced after migration (for example, two window managers, two lint configs or two database clients)?
- Was the change verified with the project's own check on the real environment?

Mechanical candidates: duplicate config filename detection, unused dependency/script check, dead tool reference scan. Choosing the simplest existing mechanism is judgment.

## W2. Minimal, owned dependencies and files — judgment, partly mechanical

Apply U1 and U8 to tooling and generated artifacts. Every new dependency, lockfile, script or doc file needs a present justification and an owner; workspace-global configuration belongs outside the repository, and per-machine caches or scratch files do not belong in tracked paths. New files need a home that matches project conventions.

Check:
- List new files and dependencies. Which are required by the task, which are leftovers?
- Can a shell one-liner, existing script or dependency-free approach replace this helper?
- Does a generated artifact have a clean or ignore rule?
- Is configuration that belongs to one machine leaking into the repository?

Mechanical candidates: forbidden untracked or tracked temp patterns, dependency allowlist review, lockfile consistency. Necessity is judgment.

## W3. Rules and docs live where the knowledge lives — judgment

Project facts and conventions belong in the project's `AGENTS.md`, `docs/agents/*`, decision records or standards, not in global dotfiles, global memory or another project. When a decision changes, a finding should propose updating the decision record or PRD it contradicts; when a correction repeats, propose one short rule or mechanical check in the right existing place. Keep docs truthful and minimal: decisions, constraints, non-obvious rationale and commands; do not restate types, file paths, symbol names, error mappings or implementation steps that code, lint and tests already express. Do not require a new markdown or decision file by habit: a new doc needs a genuinely non-discoverable decision and an existing structure to fit; otherwise propose adding the short decision to an existing PRD or doc, or leave it to code, tests and review.

Check:
- Is this rule true only for this repository? Then it does not belong in global instructions.
- Does the changed code contradict a doc or decision? Which existing one needs a proposed update?
- Does the doc restate a symbol, path, error code or algorithm that code, types, lint or tests already define? Propose deleting it or linking the decision.
- Is a new markdown or decision file necessary, or can the decision live in existing docs, code or tests? If a new file is proposed, name the gap it fills.
- Is a new convention written as a one-line rule or automated check, instead of a long explanation?
- Are docs that describe removed behavior deleted or corrected in the proposed change?

Mechanical candidates: doc link checks, decision directory presence, stale reference checks. Placement and wording are judgment.

## W4. Git, branches and worktrees — judgment, partly mechanical

Review whether every commit, push, amend, rebase, branch switch or worktree operation was authorized by the user's request for the work under review. Check that changes stay on the named branch and unrelated work from another task was not mixed in. When the project expects separate logical changes, check that they were separated on request; the reviewed candidate must equal the intended scope. Check whether the base was integrated into the branch when needed, conflicts were resolved against the current base, and the result was verified. Flag `--no-verify` hiding failing hooks instead of fixing the cause, and flag worktrees or branches left behind when cleanup was requested. Changing main or a shared checkout while a branch was requested is a finding.

Check:
- Is every commit and branch operation authorized by the request?
- Does the branch contain only this task's commits? Any commits from another feature, auth, docs or generated files?
- Is the base included, and does conflict resolution preserve both sides deliberately?
- Are worktrees, branches and ports cleaned up or left where the user expects?
- Did the change modify main or the shared checkout while the user asked for a branch?

Mechanical candidates: pre-commit hook that checks staged scope, branch/base check in CI, protection against `--no-verify` only in policy or harness, worktree inventory. Intent and authorization are judgment.

## W5. Safe commands and state isolation — judgment, partly mechanical

Review the commands the change adds or the evidence runs. Before accepting a destructive or state-changing command (drop, truncate, force migrate or push, reset, clean, overwrite environment, kill process, delete config), require evidence that the target was verified: database URL, branch, directory, account and environment. Worktrees should have isolated local databases and ports; production credentials must not be copied into feature worktrees. The change must not run a production-affecting migration or force push to hide a test failure. If isolation does not exist, report it as a blocking gap rather than accepting an improvised workaround. Preserve unrelated local changes.

Check:
- Which exact database, branch, directory or account will this command affect?
- Is the target isolated to this task or worktree? What happens on a fresh machine?
- Does the diff delete or rewrite user data or config outside task scope?
- Is there documented recovery or backup when the action is irreversible?

Mechanical candidates: command wrapper refusing force or drop on non-test URLs, environment target banner, worktree initializer creating local database and port, hook checking destructive flags. Risk acceptance is judgment.

## W6. Official documentation, versions and platform facts — judgment

Ground library, framework and API claims in official docs or source for the installed version. Do not guess an API, flag or platform behavior; cite what was checked in the finding or summary. Verify against the actual platform and tool versions in use (macOS version, CPU architecture, runtime versions, browser). Read existing config before changing it. When a user names a tool (browser automation, package manager, model provider), the work should use that tool rather than an assumed substitute.

Check:
- Is the recommended API present in this version? Where did the author read it?
- Did the solution assume a different operating system, architecture, account or tool?
- Does it ignore an existing config or flag that already solves the problem?
- Are external claims and versions current?

Mechanical candidates: lockfile version check, platform check in scripts, docs link fetch in research. Research and judgment stay with the reviewer.

## W7. Mechanical enforcement ladder — reviewer action

`mechanical-vs-judgment.md` is the index of recurring patterns and where they belong; use this ladder when a finding is deterministic and you need to name the concrete home:

1. **Lint or AST rule** — banned elements, APIs or values, forbidden imports, raw strings where translations are required, forbidden test calls, duplicate literal checks.
2. **Compiler, type or schema check** — required fields, exhaustive states, schema-derived types, test directories included, environment validation.
3. **Repository test** — seed idempotence on existing data, migration drift, auth on every entry point, property-based invariants, cleanup assertions.
4. **Hook or CI** — scope, branch and base checks, staged-file checks, artifact cleanup, destructive-command policy.
5. **Written rule and reviewer question** — only when the judgment cannot be made deterministic.

Record the suggested home and the file or config it should live in; in a read-only review, propose the change rather than applying it. A correction that repeats without a mechanical catch is a process finding.

## Note on stack adaptation

State each rule in stack-neutral terms, then name the local realization only in the project's own docs or finding evidence. Examples: “schema is the source of truth” may be Drizzle with Zod, Pydantic with SQLAlchemy, Go structs with SQL or Rust serde with SQLx; the rule and review question stay the same. If a project needs a special case, add a short project rule near its code or config instead of creating a new global rule file for that language.
