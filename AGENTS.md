# Project guidance

## Team roles
- Neon sets direction and visual style.
- Grok implements code and local tooling.
- Luna organizes source materials.
- The main agent reviews and accepts the deliverables.

## Sensitive application data
- Personal application data is expected to be entered by the user on 2026-12-10. The current round's finals are out of scope.
- Treat `.private/报名敏感资料.csv` as secret input. Never read, print, preview, search, screenshot, summarize, or pass its values into model context, logs, Git, PRs, or external AI endpoints. Never use `cat`, `Get-Content`, `rg`, spreadsheet previews, or other direct readers on this file or other `.private` contents.
- Use only a reviewed local tool that returns field status without values. A copy operation may place a requested value on the clipboard only for immediate paste into the official form, without displaying the value; clear the clipboard after entry.
- Accessibility inspection must discard the raw tree (`emit:false`) and return only booleans indicating whether the intended fields were filled. Do not take screenshots.
- If a local tool cannot guarantee that values stay out of output, logs, and model context, stop and have the user enter the data manually.
- Make conservative decisions when form behavior is uncertain. Do not submit, attest, or make irreversible choices without user direction; pause on material ambiguity or risk.
- Never put passwords, one-time codes, API keys, or other authentication secrets in the CSV.
