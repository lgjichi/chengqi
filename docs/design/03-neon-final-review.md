# Neon 终审记录：MoonBit 核心优化项与高邮最小真实 AI 闭环合同

- 审查日期：2026-12-09
- 审查角色：Neon（产品方向、功能取舍、交互与视觉审美负责人）
- 执行分工：Grok 负责全部代码与测试落地；Luna 负责赛事材料同步；主代理负责最终验收。
- 审查基线：`master` 现 8 次真实提交（最新 `8f1ff9a`），20 项 MoonBit 测试、11 项 CLI 测试、4 项 Web 测试，Ubuntu CI 通过。本次不重复已修项（JSON 全控制字符、重复字段/同类重复名、Markdown 表格基础渲染、CLI 读失败、跨平台 build/CI），不臆测异步竞态，不为凑提交数造功能或拆碎提交。

---

## 一、MoonBit 核心已实测复现的独立优化项（供 Grok 编码）

以下 3 项均基于实读 `src/core/` 与 `web/` 源码并通过 `web/vendor/chengqi.js` 实测复现，互不重叠，均为真实的正确性/可靠性缺陷。**前 2 项为必做主线，第 3 项为小而实的边界补漏；每项独立提交并附最小必要回归测试。**

### 优化 1（P0 必做）：语义 Diff 丢失 `header.adjustment`（折扣/固定减免）且误报全部交付物改价

- **问题位置**：`src/core/diff.mbt:113-138`（`diff_sources`）、`src/core/engine.mbt:373-402`（`evaluate_deal`）。
- **根因**：`evaluate_deal` 生成 `effective` deal 时，当条款含有 `折扣` 或 `固定减免`，会把折扣/减免按权重摊入每个 `deliverable.price_fen` 并将 `effective.header.adjustment` 强行置为 `Adjustment::None`。`diff_sources` 直接对 `evaluate_source` 返回的 `effective` deal 调用 `compare_deals`，导致 `compare_deals` 中已写好的 `push_change(changes, group, "价格调整", ...)` 永远看到 `无 -> 无`，而每个未改单价的交付物反而被误报为单价变化。
- **实测复现**：
  对内置样例 `examples/advisory-v1.deal` 与 `examples/advisory-v2.deal`（两者唯一业务差异是 V2 增加 `折扣 95%` 和版本号变化）调用 `chengqi_dispatch({ op: "diff", left: v1, right: v2 })`：
  - 当前错误结果：`changes` 中**没有**「价格调整：无 → 折扣 95.00%」，反而错误输出 3 条交付物改价（`¥18,000.00 → ¥17,100.00`、`¥12,000.00 → ¥11,400.00`、`¥8,000.00 → ¥7,600.00`）。
- **修复要求**：
  - `diff_sources` 仍需用 `evaluate_source` 确认两侧均有效并计算 `ledger` 财务差额（`quote_delta_fen`、`profit_delta_fen`、`margin_delta_bps`、`gap_delta_fen`）；
  - `compare_deals` 必须比较**原始解析出的 `Deal`（`parse_deal` 产物）**，而不是已经被摊平折扣的 `effective` deal；
  - 不改动 `apply_scenario_source` 的现有语义（写回推演仍可保留摊平后的条款输出）。
- **可验收标准**：
  - `diff_sources(advisory_v1(), advisory_v2())` 返回 `ok: true`，财务差额保持不变（`quote_delta_fen: -190000`），`changes` 中包含 `{ group: "基础条款", kind: Changed, label: "价格调整", before: "无", after: "折扣 95.00%" }`，且不再误报 3 项未改价交付物。
  - 补充 MoonBit 单元测试覆盖「无调整 → 折扣」「无调整 → 固定减免」「固定减免 → 折扣」以及「同时改折扣与交付物单价」的语义 diff。

### 优化 2（P0 必做）：数值解析器接受十六进制、下划线、带符号小数与 `-0天`

- **问题位置**：`src/core/parse.mbt:140-255`（`parse_percent_token`、`parse_positive_days`、`parse_day_index`、`parse_money_yuan`）。
- **根因**：上述 4 个函数直接把未校验字符集的子串传给 `@string.parse_int` / `@string.parse_int64`，而 MoonBit 标准库解析器接受 `0x` 前缀、`+` / `-` 符号以及数字分隔符 `_`，导致明显非法的报价条款被静默当成有效金额/税率/天数参与财务核算。
- **实测复现**（基于 `examples/studio-v1.deal` 替换单个 token 调用 `chengqi_dispatch({ op: "evaluate", source })`）：
  - `单价 0x10` → `ok: true`，被静默算成 ¥16.00（`quote_fen: 4001600`）；
  - `单价 6000.+5` → `ok: true`，被静默算成 ¥6,000.05（`quote_fen: 4600005`）；
  - `单价 6_000` → `ok: true`，静默通过；
  - `税率 +6% 含税` / `税率 6.+5% 含税` → `ok: true`，分别算成 `600 bps` / `605 bps`；
  - `工期 +3天` / `第 -0天` / `第 +0天` → `ok: true`，静默通过。
- **修复要求**：
  - 在 `src/core/parse.mbt` 新增纯 ASCII 十进制数字校验辅助函数（如 `is_ascii_digits(s : String) -> Bool`，要求非空且每个字符均在 `'0'..='9'`）。
  - `parse_money_yuan`、`parse_percent_token`、`parse_positive_days`、`parse_day_index` 在调用 `@string.parse_int` / `@string.parse_int64` 之前，必须对整数段和小数段分别校验 `is_ascii_digits`；不满足直接返回 `None`，走现有精确行列号错误诊断。
- **可验收标准**：
  - 上述 8 种非法数值输入全部返回 `ok: false` 与对应诊断码（`PRICE_INVALID` / `TAX_INVALID` / `DURATION_INVALID` / `PAYMENT_INVALID`），合法输入（如 `0`、`6000`、`6000.5`、`6000.05`、`6%`、`6.5%`、`0.05%`、`3天`、`第 0天`）保持 100% 通过。
  - 在 `src/core/money_parse_test.mbt` 或 `src/core/parse_test.mbt` 增加对应正反用例。

### 优化 3（P1 建议顺手补齐）：客户 Markdown 表格 `table_cell` 未转义 `\` 导致 `A\|B` 渲染裂列

- **问题位置**：`src/core/export.mbt:48-58`（`table_cell`）。
- **根因**：`table_cell` 只把 `|` 替换成 `\|`，未先将 `\` 替换成 `\\`。而 `web/app.mjs` 的 `splitCells` 正确支持 `\\` 与 `\|` 两种转义。当交付物或付款节点名称中包含字面量 `\|`（在 `.deal` 字符串里写作 `A\\|B`）时，`table_cell` 输出 `| A\\|B |`，前端 `splitCells` 将 `\\` 解析为单个 `\`，后面的 `|` 退化为未转义的列分隔符，导致 3 列表格裂成 4 列。
- **实测复现**：
  将 `examples/studio-v1.deal` 首条交付物名改为 `A\\|B` 调用 `export` + `renderMarkdown`：
  - `export` 输出：`| A\\|B | 3天 | ¥6,000.00 |`；
  - `renderMarkdown` 渲染结果：4 列 `[ 'A\\', 'B', '3天', '¥6,000.00' ]`，表头仍为 3 列，表格错位。
- **修复要求**：
  - 在 `src/core/export.mbt` 的 `table_cell` 中，先将 `\` 转义为 `\\`，再将 `|` 转义为 `\|`（换行符仍转空格）。
- **可验收标准**：
  - 交付物名为 `A\|B`（源码 `"A\\|B"`）时，`table_cell` 输出 `A\\\|B`，`renderMarkdown` 还原为 3 列且首格文本严格等于 `A\|B`；同时保留原有 `A|B\方案` 回归用例全绿。

---

## 二、高邮 OPC 赛事 AI 属性核查与今晚最小真实 AI 闭环合同

### 1. 高邮现状核查与今晚决策

- **已核查规则口径**（基于 `docs/submissions/highyou-opc.md`、`docs/competitions/fact-sheet.md` 及 52shejisai 2026-12 征集转载记录）：
  - 赛道一「AI 工具」面向独立开发者与技术型创客；商业计划书须包含「AI 技术方案」（第 3 条），且需以原型、视频、截图或可运行链接支撑项目人工智能技术属性（第 4 条）。
  - 纯确定性 DSL/核算引擎本身**不能**冒充 AI；但「自然语言非结构化压价/需求文本 → 真实小模型生成结构化 `.deal` 草案 → MoonBit 确定性内核精算与 Diff 审计」既契合赛道一「AI 工具」的轻量可离线部署方向，又不破坏 MoonBit 核心主体地位。
  - 按用户最新授权：**今晚先忽略未知线下决赛问题，不等用户密钥或身份资料阻塞项目开发**，由 Grok 直接落地最小可验收的真实 AI 闭环。

### 2. 本地真模型运行时评估与选型（已核实硬件）

- **本机硬件**：Intel Core Ultra 7 265KF（20C/20T）、64GB RAM、NVIDIA GeForce RTX 5060、C 盘剩余 >760GB；无预装 Ollama，算力与内存充足，足以稳定运行本地轻量模型推理。
- **定案运行时**：采用 **portable `llama-server`（OpenAI 兼容默认地址 `http://127.0.0.1:18181/v1`，对话接口 `/v1/chat/completions`）+ 官方 `Qwen3-0.6B-GGUF`**（主代理并行准备中），前端配置面板同时兼容 Ollama（`http://127.0.0.1:11434/v1`）与任意 OpenAI 兼容 BYOK 端点。
- **架构红线**：
  1. **MoonBit 主体不动摇**：全部解析、分币财务核算、现金流、风控规则、语义 Diff、脱敏导出 100% 仍在 MoonBit 内核执行，不得用大模型替代任何数字计算。
  2. **主功能零密钥离线可跑**：即使不启动 `llama-server`、不填任何 API Key，澄契原有全部核心功能（编辑、核算、推演、比对、脱敏导出、CLI）必须零报错、零降级正常运行。
  3. **严禁伪 AI**：不得用硬编码模板、正则拼接或假打字机冒充模型响应。未连上真实端点时明确提示「未连接本地/兼容模型端点」，并给出清晰的连接配置入口。
  4. **数据安全硬边界**：AI 副驾**仅接收非敏感的演示报价需求/客户压价文本**；严禁自动读取、上传或拼接 `.private/` 目录及任何 CSV 敏感文件。

### 3. 最小 AI 副驾 UI 安放与审美合同（供 Grok 实现）

严格沿用 `docs/design/02-ui-and-visual-spec.md` 的「当代契约文书 × 精密财务账本」视觉令牌（`--bg-canvas`、`--bg-surface`、`--accent-primary` 黛青绿、`--status-safe/warn/danger`），禁止黑底霓虹、发光渐变或聊天机器人气泡墙。

- **入口安放**：
  - 在顶部栏或左栏条款编辑器工具栏增加一枚轻量次级按钮 **`AI 草案副驾`**（`btn tiny` 或 `btn ghost`，不抢夺主按钮 `生成客户报价单` 的视觉重心）。
  - 点击后展开一个**独立侧滑抽屉或折叠面板**（默认关闭，首次打开不影响原双栏工作台首屏秩序）。
- **面板内最小 4 块结构**（从上到下，紧凑清晰）：
  1. **合规标识与连接状态条**：
     - 顶部黛青浅底提示：`AI 辅助生成草案 · 生成结果将强制经 MoonBit 确定性引擎核验，数值以内核为准`。
     - 可折叠的「端点设置」小行：
       - Base URL（默认 `http://127.0.0.1:18181/v1`，支持切换/手填 Ollama `http://127.0.0.1:11434/v1` 或任意 OpenAI 兼容地址）
       - Model（默认 `qwen3-0.6b` 或自动从 `/v1/models` 读取）
       - API Key（可选，留空用于本地 `llama-server` / Ollama；仅存内存，不写入仓库或默认导出）
       - 「测试连接」按钮（真实请求 `GET /v1/models`，显示就绪状态或明确失败原因，无假成功）。
  2. **自然语言输入区**：
     - 场景模式单选（两项即可）：
       - `从客户需求起草 .deal`（适合新需求）
       - `按客户压价意见修订当前条款`（将当前编辑器 `.deal` 作为上下文，让模型只做条款修订）
     - 多行文本框 + 2 条非敏感内置演示话术快捷填入（例如：「客户要求总价压到 4 万以内，首付降到 20%，验收款拉长到第 45 天，但保留官网视觉与开发两项交付物」）。
     - 动作按钮：`生成 .deal 草案`（支持请求中禁用与取消/超时提示）。
  3. **MoonBit 确定性核验预览区（核心闭环）**：
     - 收到模型返回的文本后，前端仅做最小代码块围栏剥离（如提取 ```` ```deal ... ``` ```` 或纯文本），**立刻调用 `chengqi_dispatch({ op: "evaluate", source: draft })`**；若是修订模式，同时调用 `chengqi_dispatch({ op: "diff", left: currentSource, right: draft })`。
     - **展示真实核验结果**：
       - 若 MoonBit 返回 `ok: true`：显示绿色徽章 `MoonBit 核验通过 · 0 错误`，展示摘要（含税总价、预计净利润、真实毛利率、最大垫资缺口；修订模式附带相对当前稿的利润/毛利/垫资 Delta）和生成的 `.deal` 原文。
       - 若 MoonBit 返回语法/业务错误：显示朱砂红徽章 `AI 草案未通过 MoonBit 核验（N 处错误）`，逐条列出 MoonBit 诊断（行号、原因、建议），并提供一键 **`按诊断让模型修正（最多 1 轮）`** 或允许用户直接「载入编辑器手动修复」。
  4. **显式人工确认落盘**：
     - 按钮 **`采用草案到编辑器`**（需用户主动点击，绝不自动覆盖用户正在编辑的文稿）；采用后编辑器来源标识更新为 `AI 草案（已核验）` 或 `本地文稿`，并自动触发主工作台刷新。

### 4. 实现约束与测试验收标准（供 Grok 自检与主代理验收）

- **代码结构约束**：
  - 新增纯 ESM 模块 `web/ai-copilot.mjs`（零第三方 npm 依赖，纯标准 `fetch`），封装 Prompt 构造、OpenAI 兼容 `/v1/models` 与 `/v1/chat/completions` 调用、围栏提取、以及交由 `chengqi_dispatch` 核验的纯逻辑函数，便于 `node --test` 单测。
  - 若浏览器直连本地 `llama-server` 存在 CORS 限制，可通过 `llama-server` 自带 CORS 头或轻量本地静态服务转发验证，不在仓库引入重型后端框架。
  - 所有 AI 相关代码严格控制在 `web/` 外围，**不向 `src/core/` 注入任何网络或非确定性逻辑**，保持 MoonBit 仓库主体纯净。
- **必过验收清单**：
  1. **离线零模型回归**：未启动任何推理服务时，打开页面、运行 `node scripts/build.mjs`、`node scripts/cli-tests.mjs`、`node --test web/*.test.mjs` 全部通过；点击「测试连接」如实显示未连接错误，主工作台所有功能正常。
  2. **协议与闭环单测**（`web/ai-copilot.test.mjs`）：使用本地临时 HTTP stub server 验证：
     - 正确向 `/v1/chat/completions` 发送 OpenAI 兼容请求并剥离代码块围栏；
     - 合法 `.deal` 草案通过真实 `chengqi_dispatch(evaluate / diff)` 返回核验通过与准确账目；
     - 模型输出非法 `.deal`（如付款比例合计 80%）时，被 MoonBit 准确拦截并返回 `PAYMENT_RATIO_NOT_100` 诊断，绝不伪造通过；
     - 端点不可达 / 非 200 / 空响应时返回明确错误态，无假结果。
  3. **本地真模型端到端实跑验收**（由 Grok / 主代理在本地 `llama-server` + `Qwen3-0.6B-GGUF` 跑通）：
     - 真实连接 `http://127.0.0.1:18181/v1`；
     - 输入至少 1 条中文压价/需求自然语言，获得模型真实生成的 `.deal` 草案（含 0 轮直接通过，或 1 轮带 MoonBit 诊断自动纠错后通过）；
     - 经 MoonBit 确定性内核核验并点击「采用草案到编辑器」，完成核验、Diff 与脱敏报价单预览，截图留存作为高邮赛道一原型证据。

---

## 三、给 Luna 的材料同步口径（待 Grok 验收后执行）

- 在 Grok 完成上述核心优化与本地真模型端到端实跑验收**之前**，不提前把 AI 副驾写成「已完成」。
- 验收通过后，同步更新 `docs/submissions/highyou-opc.md` 与商业计划书审阅稿：
  - 如实写明架构为「本地轻量大模型（Qwen3-0.6B-GGUF via OpenAI 兼容本地推理服务）负责非结构化中文压价/需求解析起草 + MoonBit 确定性财务内核负责 100% 精确核算、风控与语义 Diff 审计」；
  - 明确标注 AI 生成内容均经确定性内核核验且需人工确认，仍不虚构客户试点、收入或未实测效果数据。
