# ANOLISA os-skills: Windows 忽略绝对 HOME

Draft PR 已开，未合并，也没有 `/claim` 或额外评论。这不是已生效的比赛贡献。

- Draft: https://github.com/agentic-os-org/ANOLISA/pull/11988
- Fork: https://github.com/lgjichi/ANOLISA
- Branch: `codex/skill/windows-absolute-home`
- Commit: `38a8388a7190646f757edbf066e03279d86d7e2f`

## 缺陷

`src/os-skills/ai/install-openclaw/scripts/install_openclaw.py` 用 `Path.expanduser()` 展开 `~/.openclaw/openclaw.json`。按 [os.path.expanduser](https://docs.python.org/3/library/os.path.html#os.path.expanduser)，Python 3.8 起 Windows 不再读 `HOME`：先用 `USERPROFILE`，没有再用 `HOMEDRIVE` + `HOMEPATH`。调用方把 `HOME` 指到隔离目录时，安装器仍把 OpenClaw 配置、网关日志和 `~/.local/share/anolisa/adapters/tokenless` 定到交互用户的真实配置文件夹。

上游已有回归 `test_env_expands_a_home_relative_config_path`，要求绝对 `HOME` 生效。修复前在本机 Windows 上失败，实际展开为 `C:\Users\jichilin\.openclaw\openclaw.json`。

绝对 `HOME` 优先。没有 `HOME`、`HOME` 为空或 `HOME` 不是绝对路径时，保留 `os.path.expanduser` 的结果：Windows 上先 `USERPROFILE`，再 `HOMEDRIVE` + `HOMEPATH`。`~other` 不改写到这个 `HOME`，也不按当前用户的绝对 `HOME` 拼路径。

## 规则与撞车核查

查核日期：2026-12-08（Asia/Shanghai）。已读最新上游根 `AGENTS.md`、`CONTRIBUTING.md`、`specs/commit-message-standard.md`、`specs/contributor-onboarding-guide.md`、`specs/issue-claim-and-pr-lifecycle.md`，以及 `.github/pull_request_template.md`。`src/os-skills/` 没有 scoped `AGENTS.md`。tokenless scoped 规则读过，本次没改 tokenless。

公开列表里已有正式 PR 的相近缺陷没有重做：

- [issue 10397](https://github.com/agentic-os-org/ANOLISA/issues/10397)，正式 PR [10795](https://github.com/agentic-os-org/ANOLISA/pull/10795)、[10907](https://github.com/agentic-os-org/ANOLISA/pull/10907)：Windows 打包反斜杠。
- [issue 4661](https://github.com/agentic-os-org/ANOLISA/issues/4661)，正式 PR [4679](https://github.com/agentic-os-org/ANOLISA/pull/4679)：Windows venv 的 `Scripts` 路径。
- [issue 4020](https://github.com/agentic-os-org/ANOLISA/issues/4020) 的空 transport、[issue 10861](https://github.com/agentic-os-org/ANOLISA/issues/10861) 的 `__pycache__`、[issue 11487](https://github.com/agentic-os-org/ANOLISA/issues/11487) 的 PowerShell `#TYPE` 也都有开着的正式 PR。

提交前把本地 `main` 快进到 `da777898`。该区间有 11 个提交，安装器新增了私有写入和 OpenClaw CLI 预检，但 `expanduser` 的四处调用仍在。补丁自动合上，没有冲突。GitHub 检索没有同缺陷的 open issue 或 open PR。

相近但不是同一缺陷：[issue 11870](https://github.com/agentic-os-org/ANOLISA/issues/11870) 已关闭，讲的是 benchmark 配置路径。[issue 8989](https://github.com/agentic-os-org/ANOLISA/issues/8989) 和正式 PR [8985](https://github.com/agentic-os-org/ANOLISA/pull/8985) 改的是 tokenless shell 脚本在 `HOME` 缺失或为空时的行为，不改这个 Python 安装器。没有开 issue，也没有 `/claim`。

检索：

- `repo:agentic-os-org/ANOLISA expanduser HOME openclaw`
- `repo:agentic-os-org/ANOLISA USERPROFILE install_openclaw`
- `repo:agentic-os-org/ANOLISA is:pr is:open install_openclaw`
- `repo:agentic-os-org/ANOLISA is:issue is:open install-openclaw HOME`

## 文件

- [UPSTREAM_REVISION.txt](UPSTREAM_REVISION.txt)：基线 `da777898ae157e3d390bf7524572babee1d649a6`，2026-12-08T20:16:49+08:00。
- [patch.diff](patch.diff)
- [verification.txt](verification.txt)
- 工作树：`.work/ANOLISA`，分支 `codex/skill/windows-absolute-home`，已推到 fork。原补丁先 stash，快进后再应用，stash 仍保留。

## 验证

修复前，Python 3.12 上现有用例失败，展开结果是真实用户目录。

快进到 `da777898` 并重新应用补丁后，只用 Python 3.11.15 重跑 `tests.test_install_openclaw_config_env`，没有重跑全仓。17 个用例里 16 个通过。`test_children_really_read_the_selected_config_not_the_default_fixture` 仍是既有 `WinError 193`：测试里的 `openclaw` 是 `#!/usr/bin/env python3` 脚本，不是 Win32 可执行文件。命令在 [verification.txt](verification.txt)。

没有在 Linux 上重跑，也没有在 fork 上另开 CI。绝对 `HOME` 在 POSIX 上本来就会被 `expanduser` 使用。早先完整 `unittest discover -s src/os-skills/tests` 在这台 Windows 上有既有失败，这次不把那次结果说成全绿。

上游 PR 打开后实际出现的检查只有 `Automation / PR Opened` 里的 `Auto Label` 和 `DingTalk Notification`，查看时都是 pass。`CI / PR Lint` 和 `Test OS Skills raw package` 没有出现在这次检查结果里。`os-skills-prebuilt-ci.yaml` 的任务声明跑在上游自托管 Linux runner，并会执行完整 `python3 -m unittest discover -s src/os-skills/tests`。
