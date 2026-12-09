# 澄契（ChengQi）

澄契是一个本地报价条款核验工具。它读取中文 `.deal` 文稿，检查付款比例、外包支出和金额边界，再算出含税报价、未税收入、税费、自有人工、外包成本、预计净利润、毛利率和外部现金流。解析、金额、语义比对和客户导出全部由 MoonBit 完成。浏览器可以额外打开可选的 AI 草案副驾；不配置、不启动模型时，原有功能仍然完整可用。

核心业务全部写在 MoonBit 里。命令行和浏览器只负责读文件、展示和调用同一个内核。

## 代码怎么分工

- `src/core/parse.mbt` 把 `.deal` 文本解析成项目、交付物、付款和支出。诊断带有错误码、级别、行号、列号和修改建议。
- `src/core/money.mbt` 用整数「分」做四舍五入和比例分配。单笔、合计及中间结果的上限是 1 亿元。比例分配使用向下取整加最大余数法，每一份都不会变成负数。
- `src/core/engine.mbt` 负责损益和现金流。外包成本只取各交付物的外包金额，`支出` 只决定这些外包在哪一天支付。自有人工只进入损益，不进入外部现金流出。含税到账当天按同一比例预提税费，最后一期吸收分位尾差。
- `src/core/diff.mbt` 按交付物、付款节点和支出名称做语义比对，并给出报价、利润、毛利率和垫资缺口的差额。
- `src/core/export.mbt` 生成客户报价单。导出内容只保留项目、客户、交付物、工期、报价、付款节点、税费和总价。
- `src/core/dispatch.mbt` 提供浏览器使用的 JSON 接口。`src/cli/main.mbt` 提供 `check`、`diff`、`export` 和 `samples`。
- `examples/` 是三套内置样例的 V1、V2 文本。浏览器直接从编译后的 MoonBit 产物读取，不需要联网。

## 账目口径

设折扣或固定减免后的基准交易额为 `S`，税率为 `r`：

- 含税模式：客户含税总价是 `S`，未税收入是 `S / (1 + r)` 的四舍五入值，税费是两者差额。
- 未税模式：未税收入是 `S`，税费是 `S × r` 的四舍五入值，含税总价是两者之和。
- 预计净利润 = 未税收入 - 自有人工 - 外包成本。未税收入为 0 时，毛利率记为 0。
- 有支出行时，支出合计必须等于交付物外包合计，否则返回 `OUTSOURCE_PAYOUT_MISMATCH`，不生成账本。
- 有外包但没有支出行时，返回警告 `OUTSOURCE_SCHEDULE_MISSING`，并按第 0 天一次性垫付全部外包。
- 结项后，期末净现金流 = 未税收入 - 外包成本 = 预计净利润 + 自有人工。

## 准备 MoonBit

本机使用 MoonBit `0.1.20261207`。如果 `moon version` 找不到命令，先把官方工具链装到用户目录：

```powershell
$env:MOON_HOME = Join-Path $env:LOCALAPPDATA "Programs\moonbit"
New-Item -ItemType Directory -Force -Path $env:MOON_HOME | Out-Null
curl.exe -L --fail -o $env:TEMP\moonbit.zip https://cli.moonbitlang.com/binaries/latest/moonbit-windows-x86_64.zip
curl.exe -L --fail -o $env:TEMP\moonbit-core.zip https://cli.moonbitlang.com/cores/core-latest.zip
Expand-Archive $env:TEMP\moonbit.zip $env:MOON_HOME -Force
Expand-Archive $env:TEMP\moonbit-core.zip (Join-Path $env:MOON_HOME "lib") -Force
$env:PATH = (Join-Path $env:MOON_HOME "bin") + ";" + $env:PATH
moon version
```

命令行和浏览器产物都使用 JavaScript 后端，因此还需要本机 Node.js。当前验证使用 Node.js `v24.22.3`。

## 检查、测试和运行

在仓库根目录执行：

```powershell
moon check --target js
moon test --target js
moon build --target js
```

Windows 可以一次执行：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build.ps1
```

macOS、Linux 和 Windows 也可以使用同一条 Node.js 命令：

```sh
node scripts/build.mjs
```

`scripts/build.ps1` 与 `scripts/build.mjs` 都会检查、测试、构建，然后把 MoonBit 的 JavaScript 产物复制到 `web/vendor/chengqi.js`。浏览器只导入这一个模块，并调用 `chengqi_dispatch`。

CLI 的成功与失败退出码用真实子进程检查：

```sh
node scripts/cli-tests.mjs
```

它覆盖 `check`、`diff`、`export` 和 `samples` 的成功路径，以及文件缺失、文件为空、路径是目录和无法生成账本时的非零退出码。浏览器回归使用：

```sh
node --test web/*.test.mjs
```

如果 `moon` 不在 `PATH` 里，先设置官方安装脚本使用的 `MOON_HOME`。Windows 默认是 `%LOCALAPPDATA%\Programs\moonbit`，Unix 默认是 `~/.moon`。

核验一份文稿：

```powershell
moon run src/cli --target js -- check examples/studio-v1.deal
```

比较两个版本：

```powershell
moon run src/cli --target js -- diff examples/studio-v1.deal examples/studio-v2.deal
```

生成客户报价单：

```powershell
moon run src/cli --target js -- export examples/studio-v1.deal
```

内置样例有三对：`examples/studio-v1.deal` 与 `studio-v2.deal` 演示压价和删减交付物，`tool-v1.deal` 与 `tool-v2.deal` 演示工期压缩和外包上升，`advisory-v1.deal` 与 `advisory-v2.deal` 演示健康收款和九五折让利。

## 浏览器接口

`chengqi_dispatch` 接收 JSON 字符串，也返回 JSON 字符串。`evaluate`、`apply`、`diff`、`export`、`samples` 五个操作的金额字段都使用整数分。语法或业务错误返回 `ok: false`，并且不附带可展示账本。

## 可选 AI 草案副驾

编辑器工具栏的「AI 草案副驾」默认关闭。它有两种模式：从需求起草一份 `.deal`，或按意见修订当前已经通过 MoonBit 核验的条款。点击生成前会说明请求发往本机回环还是外部 HTTPS，以及是否包含当前条款。

默认端点是 `http://127.0.0.1:18181/v1`。测试连接会真实请求 `/v1/models`，并使用返回的模型编号。API Key 只留在页面内存里，不写入 `localStorage`、日志或仓库。明文 HTTP 只接受本机回环地址。

#### 本机真实模型演示

在源仓库根目录先生成浏览器核心 bundle：

```powershell
node scripts/build.mjs
```

启动本地 llama.cpp 服务（首次启动会下载并校验公开运行时和 Qwen 模型，不需要管理员权限）：

```powershell
./scripts/local-ai.ps1 start
```

在另一个终端、仍位于仓库根目录用已有 Node 启动静态页面。无需 Python。CORS 只允许 `58181` 页面来源，不要换成 8000 或 8080：

```sh
node scripts/serve.mjs
```

打开 `http://127.0.0.1:58181`，展开「AI 草案副驾」，点击「测试连接」，再分别选择「从客户需求起草 .deal」和「按客户意见修订当前条款」进行演示。生成草案不会自动覆盖编辑器；核验通过且草案仍有效时，需由用户手动采用。结束后可在 PowerShell 执行 `./scripts/local-ai.ps1 stop`。

随附的本地 demo ZIP 已包含生成后的 `web/vendor/chengqi.js`，可跳过 `node scripts/build.mjs`；源仓库 checkout 则须先构建。

模型文本只会经围栏剥离后交给 `chengqi_dispatch` 做 `evaluate`；修订模式再做 `diff`。页面展示的金额和差额都来自这次真实核验。MoonBit 报错时最多可以按诊断再请求一轮，并且会把上一稿原文一并送回。草案不会自动覆盖编辑器，也不会自动导出。采用后的金额仍只是核验后的草案，不是成交事实。

`node --test web/ai-copilot.test.mjs` 使用带 `STUB_HTTP_NOT_A_REAL_MODEL` 标记的临时 HTTP 服务检查协议，再调用当前 `web/vendor/chengqi.js` 做真实核验。它不能当作真实模型已经生成条款的证据。

主代理已完成真实本地 Qwen 模型起草、修订、人工采用、diff、过期拦截、脱敏导出及离线退化浏览器验收；具体输入和观察结果见[AI 真实演示验收记录](docs/submissions/final/AI真实演示验收.md)。该记录是两条虚构演示证据，不是客户效果或模型普遍准确性证明。

## 当前限制

- 首版只接受 `币种 CNY`。
- 单笔和合计金额不超过 1 亿元，单项和合计工期不超过 36500 天。
- 推演折扣限定在 80% 到 105%，首付款调整限定在 10% 到 60%。
- 还没有账号、数据库、云同步、电子签章、发票识别或支付功能。
- 当前构建只验证 JavaScript 后端。`moon.mod` 也声明了 `wasm-gc`，但浏览器交付使用 JavaScript 产物。

## 参赛材料

- [材料交接清单](docs/submissions/final/材料交接清单.md)：高邮个人信息栏待本人填写；MoonBit 一页申报正文须本人独立撰写。
- [运行与演示说明](docs/submissions/final/运行与演示说明.md)

三项赛事报名均尚未完成；材料准备不代表已报名或已提交。
