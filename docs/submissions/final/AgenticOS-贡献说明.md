# Agentic OS 独立贡献说明

**状态（截至 2026-12-09）：**上游 PR [#11988](https://github.com/agentic-os-org/ANOLISA/pull/11988) `state=open`、`draft=true`、`merged=false`、`merged_at=null`；`updated_at=2026-12-08T12:46:38Z`。仍为 OPEN draft、未合并，不计比赛有效贡献。本轮未核查 review 或 comments。

## 候选修复

目标为 ANOLISA `os-skills` 的 OpenClaw Windows 安装器。当调用方设置隔离的绝对 `HOME` 时，原来的 `Path.expanduser()` 可能采用 Windows 用户配置目录，令配置与日志路径落到交互用户 profile。补丁增加 `expand_config_path()`，对绝对 `HOME` 下当前用户 `~` 路径优先使用隔离目录；相对/缺失 `HOME` 回退平台行为，`~other` 保持原处理。README 与 patch 见[贡献目录](../../../contributions/agentic-os/README.md)及[补丁](../../../contributions/agentic-os/patch.diff)。

## 验证边界

- Windows Python 3.11.15：6 个目标回归通过，覆盖 HOME 边界及配置/日志等路径；`git diff --check` 通过。
- 模块测试 17 项中 16 项通过，1 项因 POSIX shebang stub 在 Windows 报 `WinError 193`；未跑完整 unittest discover，Linux 未测。
- 未合并之前，目标回归通过不等于赛事有效贡献；是否接受由上游社区评审决定。

来源： [PR #11988](https://github.com/agentic-os-org/ANOLISA/pull/11988)、[龙蜥社区赛题公告](https://developer.aliyun.com/article/1777253)。公告列首期统计期至 2026-12-31，且 PR 经社区合并才计有效贡献。报名仍待本人通过手机办理。
