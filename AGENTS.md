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

## Writing
- 中文商业计划、说明与报告写作/改稿时，显式读取 `.agents/skills/humanizer-zh/SKILL.md` 与 `.agents/skills/humanizer-zh/references/chinese-ai-patterns.md`，并遵从 `docs/design/04-application-editorial-contract.md` 和 `docs/design/05-writing-skill.md`；不适用于代码、规范引文与原始事实表。
- 先事实后措辞：禁止编造无来源用户、营收、夸大效果或替本人认领贡献，完整保留“默认/可选/仅演示/规划”等限定词。
- MoonBit 本人申报正文严禁 AI 代写、润色、拼接或借本技能伪装本人，仅可提供空白结构、格式与事实核对。
- 写作分工：Neon 定基调与语言审阅，Luna 整理/撰写允许 AI 的材料，Grok 仅负责本地工具代码，main 验收；所有 agent 严禁读取 `.private`。
