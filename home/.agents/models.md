# Model preferences

Edit the relevant row when a model changes. These preferences apply across languages and stacks. For each task, consider both columns and prefer a model listed under **First choice** when cost, latency, and risk are comparable. The [delegate skill](skills/delegate/SKILL.md) handles availability and billing.

| Model | First choice | Other uses |
| --- | --- | --- |
| GPT-6.2 Sol | Precise edits (`low`), implementation and coordination (`medium`) | Independent review (`high`) — preferred for review |
| Claude Sonnet 5.6 | Implementation and code exploration (`low` to `medium`) | Precise edits (`low`), coordination (`medium`) |
| DeepSeek V4.1 Flash 1214 | Preferred implementation (`high`), default review-loop reviewer | Scoped background implementation when cost and timing fit; precise edits with a clear acceptance check |
| Hy4.1 flash | Research, web scouting, and bulk mechanical work (`high`) | Cheaper than DeepSeek for scoped research fan-out and simple repetitive edits; escalate to DeepSeek V4.1 Flash 1214 when quality, long output, or careful verification matters |
| DeepSeek-V4.1-Flash-1017 | Preferred implementation (`high`) | Review-loop fallback when 1214 is unavailable |
| Claude Opus 5.6 | Architecture and independent review (`medium`) | High-consequence review (`high`) |
