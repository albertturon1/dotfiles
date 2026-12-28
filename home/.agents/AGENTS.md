# AGENTS.md

Global rules for every harness and repo. Repo rules win on conflict.

## Question or request

A message asking why, whether, how, or "what do you think" is a question. Answer it and stop. Edit files, create branches, or run side effects only after an explicit request ("fix", "do it", "implement").

## Claims

- Verify claims about code and repo state in the code itself; treat docs and memory as possibly stale. Name the worktree path and branch a claim comes from.
- Ground library and API advice in the official docs fetched this session. Cite the URL and the passage; say so when the docs could not be fetched. This covers proposals as well as implementations: confirm a proposal is feasible before presenting it.
- Report a change as working only after observing it work. Load `prove-it` for the method.
- Before proposing keyboard shortcuts on macOS, check the app's default keybindings and Apple's macOS keyboard shortcuts so the combination collides with neither.

## Replies

- Start with the answer or conclusion, then the reasoning and details.
- Write complete, plain sentences. Skip abbreviations, shorthand, message or item numbers, and coined labels the user has not seen. Say the thing in words so the user never has to ask what a term means.

## Delegation

When the user authorizes delegation, load `delegate` before dispatch. Plain-language requests to delegate count. Use the harness's own mechanism.

## Git

Do not commit, push, merge, or change branches unless the user's message asks for it in that message.

## Code

- A comment longer than 3 lines signals a too-wordy comment or a too-complex implementation. Simplify the code.

## Verification and tests

- Find the target repository's own verification commands and surfaces; do not invent repo-specific setup or files there. When it has none, create a reusable recipe with `project-verification` or use a temporary harness outside tracked files and state what remains unverified.
- Passing checks are not empirical proof. For user-visible behavior, observe the real surface (browser, CLI, HTTP, file) before and after, including one unhappy or boundary path, and save the evidence.
- Do not add or change unit tests unless the user asks or the change fixes a confirmed regression. Integration and end-to-end tests are preferred. Keep a new test only when it catches a realistic regression that existing checks miss and users would hit, or guards high-consequence behavior. Otherwise the proof is one-off, lives outside tracked files, and is not a test file. Never write a test marked temporary or to be deleted before merge.
- Never mock code you own or internal collaborators. Use dependency injection so isolated tests exercise the real module; replace only external boundaries, and list what the replacement leaves unverified. Integration and end-to-end tests use real dependencies where feasible, such as a temporary database, real filesystem, or local service.
- When an invariant spans many inputs or events, use a property-based test with an independent oracle and record the seed and reduced counterexample on failure. The same rule applies: keep it permanently only when it guards a real invariant, otherwise run it as one-off proof. Do not restate the implementation in the property or target cosmetic timing.

## Invariants

- State each affected invariant and the inputs or states it applies to. Enforce it with types, boundary validation, or explicit transitions where possible. Before reporting the change done, enforce or explicitly report any affected invariant the code still relies on implicitly.
- Use property-based tests when a runtime invariant spans many combinations of inputs or events. Check state invariants after each transition where they must hold.

## No implicit state machines

- When several flags, refs, timers, or nullable fields depend on each other, name each valid combination as a state in one union type, and keep the transitions in one function. Do not spread them across handlers.
- Before adding a flag that depends on another, write the state table (states as rows, events as columns) and fill every cell.

## Where rules and memory live

- Project facts live in that project's AGENTS.md or local rules, never in global files or global memory.
- Keep global lessons project-agnostic: do not copy project names, internal paths, file names, URLs, customer or staff names, code identifiers, secrets or incident details into dotfiles; describe the general mistake pattern instead.
- Write lessons in neutral, professional language: paraphrase corrections instead of quoting raw messages and never include profanity or insults.
- When the user corrects you ("nie", "źle", "zawsze", "nigdy", "zapamiętaj"), when you notice you repeated a mistake or broke an existing rule, or when a reviewer flags a repeated pattern, load `learn-rule` before continuing. Log it in the lessons inbox; promote it into a durable check or rule only on a second occurrence or a standing rule. Prefer mechanical checks over prose, and put personal rules in dotfiles, never in project repositories.

## TypeScript

For TypeScript, follow [typescript rules](~/.agents/docs/agent-rules/typescript.md).
