---
name: ux-iterate
description: Explore and compare UI directions with realistic data and screenshots, or verify a specified layout or label correction in context. Generate variants when the choice is open.
---

# UX iterate

Choose the mode from the request. When the user specifies a layout or label correction, make that one change if editing is requested. Verify it in the rendered screen with realistic data and the widths or boundary states it can affect. Report the observed result.

When the direction is open or the user requests alternatives, generate variants with `prototype` (its UI branch). Use the following checks before showing them:

1. **Data.** Fill the screen with realistic data: the repo's seed, plus an empty case, a one-item case, and a long-names case. Done when the variant renders without placeholders.
2. **Screenshots.** Render each variant at phone and desktop widths with `agent-browser` and list the absolute screenshot paths.
3. **Glossary.** Explain new or unclear labels, numbers, and icons and where their values come from. Rename or remove labels that need long explanations.
4. **Copy.** Every string answers a decision the user is making at that moment. Show only the action states the user needs; do not add reject, review, or similar states unless they solve a stated need. Diff-style text ("+2 dishes, −1 dish"), counts that change nothing, and internal terms go.
5. **Real estate.** When fixed headers, banners, or bars differ between variants, measure the space they take at phone width.
6. **Present** two or three variants with their trade-offs and a recommendation. Record each principle the user states (a rejection reason counts) as a proposed line for the repo's UI guidelines doc.
