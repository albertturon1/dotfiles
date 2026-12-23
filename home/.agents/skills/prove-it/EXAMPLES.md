# Examples

Worked cases for [SKILL.md](SKILL.md). Pick the nearest one; adapt the method, not the commands.

## Browser UI (agent-browser)

Run `agent-browser skills get core` first. Observed on agent-browser 0.26.0:

- `network route <url> --abort` works only with the **full URL** (`http://host:port/api/x`). Glob patterns from the help text (`**/api/*`) did not match a `fetch`.
- `network route --body` did not replace the response body in a probe. Confirm in the request log before relying on it.
- Routes take no status code and no delay. Use a server-side fault switch for 500 and slow responses.
- `set offline on` leaves document navigation to the server. Abort the document URL with `network route <document-url> --abort`.
- `network requests --filter api` shows whether the request fired and with what status. Use it as the control.
- Desktop Chrome has no home-indicator inset. Mark device-only layout as `NOT-COVERED` and propose a preview deploy on a real device.

## CLI, shell function, git

Build a throwaway sandbox: a bare repo as `origin`, a clone, fixed author variables, `GIT_CONFIG_GLOBAL=/dev/null`. One scenario per behavior, one assertion per outcome. Control: run the plain command too and show where it fails (`grefresh --fork-point` versus plain `git rebase`).

## API

Run the real server with a local database. Exercise with `curl` per outcome, then repeat with a failing dependency. Save the responses.

## Agent configuration (rules, skills, hooks)

Use a canary: add a rule that makes the agent start its reply with a unique marker, open a fresh session, ask a neutral question. Run once before adding the rule as the control. Use a different marker per location to learn which locations load.

## Property tests and concurrent changes

- **Choose the cheapest meaningful check.** Use types and lint for structural constraints, focused tests and generated properties for pure logic, and integration tests with real components and stores for wiring and behavior. Use a small end-to-end suite for critical user flows. Replace only system boundaries and report what the replacement leaves unverified.
- **Serializer.** Name the promised round-trip equality. For a normalizing format, compare with the documented canonical form. Generate supported edge combinations deliberately, such as nested styles and escaping characters. Keep the reduced input that reproduced the failure.
- **Reducer.** Generate valid action sequences and check invariants after each transition. A later reset can hide an earlier invalid state. Derive expected results from the contract or a smaller independent model.
- **Autosave.** Delay real responses at the boundary and deliver the newer response first. Check that the older response cannot replace the latest saved version. As a control, remove only the version check in an isolated copy and look for the stale version in the failed assertion.
- **Model checking.** Consider a finite model when event ordering can cause material data loss or a similar failure. Report the invariant, bounds, and assumptions. Replay a counterexample against the implementation and report separately whether it reproduced there.
- **Replay and runtime.** For fast-check, retain the logged seed and replay path and any additional command replay metadata. Set run counts from the project's measured test budget. Keep expensive exploratory runs outside the fast path when needed.
