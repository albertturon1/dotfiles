---
name: allegro
description: Read and compare Allegro.pl offers from pasted allegro.pl URLs (/oferta/<slug>-<id>, /produkt/<slug>-<uuid>?offerId=<id>) or via /allegro <url> [url...]. Also fires on "sprawdź / porównaj ofertę na Allegro" and on 403 JS-challenge errors from allegro.pl. Extracts the exact offer price, seller, parameters, ratings and description through a real browser — never through plain HTTP — and reports a comparison table with a verdict.
---

# Allegro offers

Fetch exact data from Allegro.pl offer pages and compare them. Invoke with `/allegro <url> [url...]`, or just paste allegro.pl links into the message.

## Workflow

1. **Parse the links.** From each URL take the offer identity: `/oferta/<slug>-<numericId>` → the numeric id; `/produkt/<slug>-<uuid>?offerId=<id>` → `offerId`; a trailing EAN in the product slug. Strip tracking params (`bi_s`, `bi_m`, `bi_c`, `bi_t`, `referrer`, `emission_unit_id`). Dedupe: several links pointing at the same offer are one offer.
2. **Fetch each offer in a real browser, not plain HTTP.** allegro.pl sits behind a JavaScript anti-bot challenge: any plain HTTP client (`web_fetch`, `curl`, `requests`) gets a 403 whose body says "Please enable JS" / captcha-delivery.com / DataDome / Cloudflare — that response is expected and means "use a browser", not "blocked". Open the URL with the browser tool (`preview_open` / agent-browser / Playwright), `wait_until="domcontentloaded"`, then wait for the `h1`.
3. **Dismiss the cookie banner first** (the "Zgadzam się" button) — otherwise it covers the offer body.
4. **Extract via JS in the page** (`document.body.innerText` or section selectors). Collect: `h1` title, product name + EAN, **price from the "Warunki oferty → cena" section** (bundle boxes like "Zamów zestaw w jednej przesyłce / cena za N produktów" are set prices — never report them as the offer price), seller name, Super Sprzedawca badge, "poleca X%", "N osób kupiło", stock ("z N sztuk"), the "Parametry" table, the description, opinions ("Średnia ocen X na 5, N ocen i M recenzji"), and delivery terms.
5. **Flag listing inconsistencies.** Allegro parameter tables sometimes contradict the title/description (e.g. color, length). Report both and treat the description as the offer's actual claim.
6. **Compare** distinct offers against the user's use case. Choose columns for the product category. Show the total with delivery, seller, condition, availability, return terms, and warranty where shown, and label missing facts. State which offer best satisfies the stated criteria. When a purchase recommendation depends on quality, reliability, or tested performance, use [independent product research](../independent-product-research/SKILL.md) for that part.
7. **Report** with Markdown links to each source offer and the date checked. Answer in the user's language.

## Fallbacks and limits

- Browser also blocked, or the page demands login: stop and report the blocker. Never attempt to bypass authentication.
- Search-result snippets keyed by offerId/EAN work as secondary evidence. Mirror shops (e.g. the seller's own store) are usable only when clearly labeled as non-Allegro sources.
- Allegro's REST API requires OAuth; without credentials, use pages only.
- Read single public offer pages for the user's question only. Respect robots.txt and the ToS — no bulk scraping.

## Done when

- Every pasted link is accounted for: data extracted, or an explicit blocker reported.
- Every price comes from "Warunki oferty → cena", never from a bundle box.
- With multiple distinct offers: the comparison table and the verdict are present, and every source is linked.
- The result gives the date checked, separates offer claims from independently verified results, and states any missing fact that could change the choice.
