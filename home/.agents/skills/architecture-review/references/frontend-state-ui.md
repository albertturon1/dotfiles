# Frontend, UI and state rules

Use when the diff touches screens, components, styles, client state, routing, accessibility or client-side data fetching. General rules U1–U10 apply; this file adds UI-specific questions and points back to U3, U4, U5, U7, U8 and U9 instead of restating them. Applies to any component framework: shared primitives and one owner per piece of state matter more than framework syntax.

## F1. Shared layout and reusable composition — judgment

Screens share one application shell where the project defines one. Do not add a second top bar, duplicate navigation or render the same links twice on desktop. Route groups or layouts own chrome; a detail page should not inherit a marketing or tab shell it does not belong to. Reusable pieces receive labels, routes, items and actions from the caller instead of embedding one screen's defaults or checking one hardcoded path inside the component (general abstraction rule: U7).

Check:
- Which layout renders this screen? Is the header, back control, tab bar and container consistent with sibling screens?
- Does a reusable component contain route names, menu arrays or “special case” checks for a single screen?
- Is navigation rendered twice for responsive layouts, or is one source of truth hidden by CSS?
- Does a navigation control actually lead somewhere; are dead breadcrumbs or placeholder actions marked or removed?

Mechanical candidates: duplicate route/header component checks, forbidden hardcoded paths in shared components. Composition and information hierarchy are judgment.

## F2. Design system and visual discipline — judgment, partly mechanical

Use the project's established primitives and tokens when they exist. Raw `<button>`, `<span>`, `<h1>`, `div` click handlers or one-off typography are findings when they bypass a shared Button, Typography, Text, Link, IconButton or equivalent, or make behavior inconsistent. Report negative margins used to pull things into place, arbitrary `calc()` or `100dvh` expressions, magic pixel offsets, one-off shadows and border stacks, and inconsistent spacing, radius or type scale when a project rule forbids them or when the diff shows concrete breakage or inconsistency; where the project has no such convention, state the observed impact instead of inventing policy. Do not change one screen's alignment or gaps without checking its siblings.

Check:
- Does the component import and use primitives from the shared UI layer?
- Are spacing, height, radius and color values from existing tokens/utilities or invented here? Is the reason clear?
- Does the screen add separators, cards, shadows or borders where a shared component already handles grouping?
- Is an active state readable without relying on an accidental visual change? Does a chip/tab pattern match the rest of the app?
- Are layout heights and top bars stable across screens so navigation does not shift content?
- Did the change remove an existing affordance without instruction?

Mechanical candidates: no restricted raw elements where primitives exist, negative margin/padding lint, arbitrary-value pattern scan, unused `data-testid`/ID lint, token-only style rules. Judging visual consistency and the right hierarchy is judgment.

## F3. Real data, copy and states — judgment, partly mechanical

Apply U3 and U5 to UI data. Specifically, loading, empty, error, partial and offline states derive from actual state; no mocks, demo numbers, guessed durations, placeholder quantities or hardcoded domain lists when data is available. Labels that belong to translations or backend data come from there; use no inline untranslated strings where an i18n system exists. A skeleton loader is not an offline state; an empty state says what is missing and what the user can do.

Check:
- Where does every displayed value come from? Can a user make a decision from it?
- What renders when data is loading, absent, stale, disconnected or failed? Is the distinction visible?
- Are units, language, labels, icons and enum values stored canonically and presented at the edge, or reinvented in the component?
- Does the copy describe what the screen actually does, or repeat marketing placeholders?

Mechanical candidates: banned raw string literals outside translation helpers, forbidden mock imports in production paths, required test IDs or accessibility labels on controls. Truthfulness of data and state design is judgment.

## F4. State ownership and transitions — judgment

Apply U4 to UI state. Name the owner: URL/search params, route loader, server or query cache, form library, local component state or an explicit state machine. Do not duplicate server data into local state and sync with effects; reset local state when the route identity changes (`key`, remount boundary or state owned by the route). Keep offline and read-only behavior enforced at the data or mutation boundary, not sprinkled through components.

Check:
- What is the source of each value: props, URL, query cache, local `useState`, context or derived?
- Does navigating between entities keep stale local state (selected quantities, open dialogs, selected tab, search, form values)?
- Are pending, success, error, offline and disabled states coherent? Can a button allow a write while offline or during a pending mutation?
- Does a mutation invalidate the right queries and does the UI show the result from the source of truth?
- Are effects synchronizing state that could be derived or moved to an event handler?

Mechanical candidates: exhaustive state switches, banned `staleTime: Infinity`/global escape hatches by convention, lint for effect-driven sync where configured. Ownership and transition design are judgment.

## F5. Accessibility, focus and responsive behavior — judgment, mostly mechanical checks

Every interactive control is a real semantic control: button for actions, link for navigation, proper labels, visible focus and keyboard operation. Preserve focus after dialogs, route changes and destructive actions where the project has conventions. Check phone, desktop and short viewport; check touch targets, sticky bars, safe-area insets, scrolling one section versus the page, overflow and clipped content. Do not rely on hover-only affordances or color alone.

Check:
- Can this be used by keyboard and screen reader? What are the accessible names?
- Does the control submit a form or navigate as intended?
- Is the layout broken at a narrow width, short height, safe-area device or with long translated text?
- Does an inset or fixed bar cover content or hide the primary action?

Mechanical candidates: lint for non-semantic controls (`div` with click handler, raw button), missing labels, color contrast checks where configured, automated browser checks at fixed viewports. Usability and layout judgment remain judgment.

## F6. UI verification — judgment

Follow U9: do not accept visual or interaction changes from reading code. The author's evidence must cover the affected screens on the real surface, in the states the user described, compared with sibling screens, and record screen/state, viewport, failure case and result. If the reported scenario is a video- or button-driven flow, the evidence must cover that exact flow rather than a nearby platform shortcut. When no evidence is supplied, report the gap and the exact check needed; the reviewer may reproduce the flow only through the isolated read-only checks allowed in `SKILL.md`, otherwise mark it not verified.

Mechanical candidates: visual regression snapshots where the repo already has them, browser smoke tests for critical screens. Choosing which states and comparisons matter is judgment.

## F7. Dead and misleading UI — judgment, partly mechanical

Apply U8 to the interface. Remove or explicitly mark unfinished controls, dead links, fake buttons, unused IDs and placeholder actions. Every control signals what it does and does something; every badge or chip is backed by a rule or data. Do not keep a feature just because it renders.

Mechanical candidates: unused `data-testid`/`id`, links to missing routes, TODO markers. Intent and product completion are judgment.
