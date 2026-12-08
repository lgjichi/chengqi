# Agentic OS 开源贡献赛独立贡献草案：os-skills / OpenClaw Windows HOME 修复

参赛者：**GitHub ID lgjichi（由已连接 GitHub 账号核实）；真实姓名待本人填写**  
状态：**上游 draft PR #11988 为 OPEN，尚未合并；当前不计比赛有效贡献**
核对日期：2026-12-08（北京时间）

> 这是与澄契主项目独立的 ANOLISA `os-skills` 贡献，不以澄契产品申报或代替赛题成果。主代理独立核验到上游 draft PR [#11988](https://github.com/agentic-os-org/ANOLISA/pull/11988)，标题为 `fix(skill): honor absolute HOME on Windows`，状态 OPEN。

## 赛事规则摘要

- 单人参赛；个人可免费报名，不面向中小学生。
- 首期统计期为 2026-10-01 至 2026-12-31，之后按季度持续至 2027-09-30。12 月 31 日是第一期截止日，不是整场赛项的最终截止日。
- 总奖金池 ¥100,000，包括四期每期 ¥20,000 的季度贡献奖池，以及 ¥20,000 年度最有价值贡献奖；个人分配名额/额度以正式后续规则为准。
- 贡献需原创，向指定开源项目提交 PR，并经社区审核合并后才计为有效贡献。文档、测试、示例也在可接受贡献范围内，但仍须满足项目上游标准。
- 第三方依赖需说明作用、占比和许可证；不得提交恶意代码、后门、已知漏洞或低质刷分 PR。
- 报名入口可能要求平台实名和个人联系方式；真实身份资料已向本人询问、待回复。收到资料后可由代理按授权办理官方表单；本文不记录身份证号、电话、邮箱或收款账户。

## 与澄契主项目的边界

Agentic OS 是指定上游仓库的独立开源贡献支线，不是澄契产品的子模块，也不能用澄契代码仓库、商业计划书或产品演示代替赛项贡献。主项目代码交验结果不会自动形成 Agentic OS 的有效成果。

## 当前本地候选：OpenClaw 安装器忽略隔离 HOME

Windows 下，`install_openclaw.py` 使用 `Path.expanduser()` 展开 `~/.openclaw/openclaw.json` 时优先采用平台用户配置，可能忽略调用方设置的隔离绝对 `HOME`，将 OpenClaw 配置、网关日志及 tokenless adapter 路径写入交互用户的真实 profile。

本地 patch 增加 `expand_config_path()`：存在绝对 `HOME` 且输入为当前用户的 `~` 路径时优先使用该目录；没有 `HOME` 或 `HOME` 不是绝对路径时回退到平台 `expanduser`；`~other` 保持平台原有处理。patch 同时增加 Windows 回归用例，覆盖配置、默认配置和日志路径指向隔离目录。

## 验证记录

- `UPSTREAM_REVISION.txt` 记录基线 `441af01c6d3691fb8fc2a18998e2498b76bafbd1`，时间为 2026-12-08 17:26:14 +08:00。
- `verification.txt`：Windows 上 Python 3.11.15 的最新 6 个目标回归全过，覆盖绝对、缺失和相对 `HOME`、`~other`、配置/网关日志/tokenless adapter 路径；`git diff --check` 通过。
- 同一记录注明 Python 3.11.15 模块测试 17 项中 16 项通过；另 1 项因测试里的 POSIX shebang stub 不能作为 Windows 可执行文件启动，报 `WinError 193`。这是 Windows 既有测试桩问题，但模块测试不是全过。
- 未在 Linux 上验证；未重跑完整 `unittest discover`。本段仅报告 6 个目标回归和 diff whitespace 检查，不声称全套测试通过。
- PR #11988 当前为 OPEN draft，尚未合并；补丁通过 6 个目标回归不等于赛事计分。

## 若决定提交上游，仍需完成的检查

1. 阅读 [ANOLISA 主仓库](https://github.com/agentic-os-org/ANOLISA) 的 `AGENTS`、`CONTRIBUTING` 与 `specs/contributor-onboarding-guide.md`，再按项目链接定位 `os-skills` / `tokenless` 上游仓库。
2. 确认目标 issue 未被 claim/assignee；检查是否已有覆盖相同工作的非 draft PR。
3. 对不明确的验收口径，优先先向项目 owner 确认；未经确认不宣称某个方向被上游接受。
4. PR #11988 已创建为 OPEN draft；继续跟踪 review 和合并状态。
5. **PR 未合并之前仍不是比赛有效贡献**；Agentic OS 平台报名尚未完成，需本人使用手机办理。

## 贡献状态记录

| 字段 | 当前状态 |
|---|---|
| 候选仓库/模块 | ANOLISA `src/os-skills/ai/install-openclaw/scripts/install_openclaw.py` |
| 缺陷 | Windows 忽略隔离绝对 `HOME`，路径回落到交互 profile |
| Issue / claim | README 记录没有对应 issue；无 `/claim`，但公开列表曾受 API 限流，提交前需再次核对 |
| 重复 PR | README 记录已检查相关相似 PR；提交前仍需复核当前开放 PR |
| 本地补丁 | [patch.diff](../../contributions/agentic-os/patch.diff) |
| 验证证据 | [verification.txt](../../contributions/agentic-os/verification.txt) |
| 上游基线 | [UPSTREAM_REVISION.txt](../../contributions/agentic-os/UPSTREAM_REVISION.txt) |
| README 与流程核查 | [README.md](../../contributions/agentic-os/README.md) |
| fallback 边界测试 | 已加入 6 个目标回归覆盖；Python 3.11 目标用例全过 |
| 上游 PR / 合并 | [#11988](https://github.com/agentic-os-org/ANOLISA/pull/11988)，OPEN draft；未合并 |
| 比赛有效贡献状态 | **目前不计有效贡献；须经社区评审并合并** |

## 申报叙述草稿（当前描述 OPEN draft PR 状态）

我以个人身份为 ANOLISA `os-skills` 的 OpenClaw Windows 安装流程提交了 draft PR [#11988](https://github.com/agentic-os-org/ANOLISA/pull/11988)，修复隔离绝对 `HOME` 被忽略、路径可能指向交互用户 profile 的问题，并添加边界回归测试。该 PR 当前为 OPEN draft，尚未获社区合并。Windows Python 3.11.15 下 6 个目标回归通过，`git diff --check` 通过；模块级 17 项中 16 项通过，另 1 项因 Windows 无法启动 POSIX 测试 stub 报 `WinError 193`。Linux 环境尚未验证。**未合并前不计为比赛有效贡献。**

PR [#11988](https://github.com/agentic-os-org/ANOLISA/pull/11988) 为 OPEN draft，尚未合并。真实身份资料已询问、待本人回复；赛事报名尚未完成，需本人使用手机办理。

## 官方规则与技术来源

- [龙蜥社区赛题发布公告](https://developer.aliyun.com/article/1777253)：赛期、参赛资格、贡献形式和奖励信息。
- [开放原子大赛赛项页](https://competition.openatom.tech/competitionInfo/a3621254e3edc1797e6600f43fe3d07d)：赛项平台入口；搜索可读条款，直接打开工具无法读取正文。
- [太乙赛事详情/报名入口](https://www.taiyi.top/competition-details?id=4fb6ad2c-bc98-11f1-8bb8-02420a000047)：报名页面需登录查看动态字段。
- [ANOLISA 主仓库](https://github.com/agentic-os-org/ANOLISA)：主代理验收的上游主仓库；详细贡献路径按仓库当前规范执行。
- [推荐贡献 Roadmap](https://github.com/agentic-os-org/ANOLISA/discussions/categories/community-roadmap)：选题参考，仍需检查 issue/PR 状态并确认 owner 口径。
