# ANOLISA os-skills: Windows 忽略绝对 HOME

未发 PR、issue 或评论，也没有 `/claim`。补丁只在本地。

## 缺陷

`src/os-skills/ai/install-openclaw/scripts/install_openclaw.py` 用 `Path.expanduser()` 展开 `~/.openclaw/openclaw.json`。按 [os.path.expanduser](https://docs.python.org/3/library/os.path.html#os.path.expanduser)，Python 3.8 起 Windows 不再读 `HOME`：先用 `USERPROFILE`，没有再用 `HOMEDRIVE` + `HOMEPATH`。调用方把 `HOME` 指到隔离目录时，安装器仍把 OpenClaw 配置、网关日志和 `~/.local/share/anolisa/adapters/tokenless` 定到交互用户的真实配置文件夹。

上游已有回归 `test_env_expands_a_home_relative_config_path`，要求绝对 `HOME` 生效。修复前在本机 Windows 上失败，实际展开为 `C:\Users\jichilin\.openclaw\openclaw.json`。

绝对 `HOME` 优先。没有 `HOME`、`HOME` 为空或 `HOME` 不是绝对路径时，保留 `os.path.expanduser` 的结果：Windows 上先 `USERPROFILE`，再 `HOMEDRIVE` + `HOMEPATH`。`~other` 不改写到这个 `HOME`，也不按当前用户的绝对 `HOME` 拼路径。

## 规则与撞车核查

查核日期：2026-12-08（Asia/Shanghai）。已读根 `AGENTS.md`、`CONTRIBUTING.md`、`specs/contributor-onboarding-guide.md`、`specs/issue-claim-and-pr-lifecycle.md`。`src/os-skills/` 没有 scoped `AGENTS.md`。tokenless scoped 规则读过，本次没改 tokenless。

公开列表里已有正式 PR 的相近缺陷没有重做：

- [issue 10397](https://github.com/agentic-os-org/ANOLISA/issues/10397)，正式 PR [10795](https://github.com/agentic-os-org/ANOLISA/pull/10795)、[10907](https://github.com/agentic-os-org/ANOLISA/pull/10907)：Windows 打包反斜杠。
- [issue 4661](https://github.com/agentic-os-org/ANOLISA/issues/4661)，正式 PR [4679](https://github.com/agentic-os-org/ANOLISA/pull/4679)：Windows venv 的 `Scripts` 路径。
- [issue 4020](https://github.com/agentic-os-org/ANOLISA/issues/4020) 的空 transport、[issue 10861](https://github.com/agentic-os-org/ANOLISA/issues/10861) 的 `__pycache__`、[issue 11487](https://github.com/agentic-os-org/ANOLISA/issues/11487) 的 PowerShell `#TYPE` 也都有开着的正式 PR。

这个 HOME 展开问题没有对应 issue。检索页：

- https://github.com/agentic-os-org/ANOLISA/issues?q=is%3Aissue+is%3Aopen+label%3Acomponent%3Askill
- https://github.com/search?q=repo%3Aagentic-os-org%2FANOLISA+openclaw.json+HOME&type=issues
- https://github.com/search?q=repo%3Aagentic-os-org%2FANOLISA+USERPROFILE&type=issues

相近但不是同一缺陷：[issue 11870](https://github.com/agentic-os-org/ANOLISA/issues/11870)（benchmark 的 OpenClaw 配置路径）。GitHub API 当天被限流，认领标记和 PR 是否为 Draft 以公开页面核对：上面列出的 PR 页面是 Open、非 Draft（`canConvertToDraft` 为可用，状态为 `pullOpened`）。

## 文件

- [UPSTREAM_REVISION.txt](UPSTREAM_REVISION.txt)：`441af01c6d3691fb8fc2a18998e2498b76bafbd1`，2026-12-08T17:26:14+08:00。
- [patch.diff](patch.diff)
- [verification.txt](verification.txt)
- 工作树：`.work/ANOLISA`（浅克隆，未提交）。

## 验证

修复前，Python 3.12 上现有用例失败，展开结果是真实用户目录。

这次验收补充后，只用 Python 3.11.15 重跑 `tests.test_install_openclaw_config_env`，没有重跑全仓。17 个用例里 16 个通过。`test_children_really_read_the_selected_config_not_the_default_fixture` 仍是既有 `WinError 193`：测试里的 `openclaw` 是 `#!/usr/bin/env python3` 脚本，不是 Win32 可执行文件。命令在 [verification.txt](verification.txt)。

没有在 Linux 上重跑。绝对 `HOME` 在 POSIX 上本来就会被 `expanduser` 使用。早先完整 `unittest discover -s src/os-skills/tests` 在这台 Windows 上有既有失败，这次不把那次结果说成全绿。
