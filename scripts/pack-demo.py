import hashlib
import os
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "submissions" / "final" / "chengqi-demo.zip"
LICENSE_SRC = Path(os.environ["LOCALAPPDATA"]) / "Programs" / "moonbit" / "lib" / "core" / "LICENSE"
STAMP = (2026, 12, 9, 0, 0, 0)

FILES = [
    "examples/advisory-v1.deal",
    "examples/advisory-v2.deal",
    "examples/studio-v1.deal",
    "examples/studio-v2.deal",
    "examples/tool-v1.deal",
    "examples/tool-v2.deal",
    "scripts/local-ai.ps1",
    "scripts/serve.mjs",
    "web/ai-copilot.mjs",
    "web/ai-copilot.test.mjs",
    "web/app.mjs",
    "web/assets/mark.svg",
    "web/export-shape.test.mjs",
    "web/index.html",
    "web/quote-preview.test.mjs",
    "web/styles.css",
    "web/vendor/chengqi.js",
    "LICENSE",
]

README = """# 澄契本地演示包

这是报价核验工作台的离线页面包。浏览器使用的预编译核心在 `web/vendor/chengqi.js`。解压后不用安装 MoonBit，也不用编译。本包没有命令行入口和源码。

包内范围：

- `web/`：工作台页面、样式、预编译核心，以及 3 个可选的页面测试
- `examples/`：6 份虚构 `.deal` 样例
- `scripts/serve.mjs`：只监听 `127.0.0.1:58181`
- `scripts/local-ai.ps1`：可选，另开终端下载并启动本地模型
- `LICENSE`：本演示包代码的许可
- `THIRD-PARTY-NOTICES.md` 与 `LICENSES/MoonBit-core.txt`：MoonBit core 的 Apache-2.0 许可

不包含 Node、Edge、MoonBit 编译器、llama.cpp 和模型文件。
"""

RUN_LOCAL = """# 本机打开

先安装 Node.js。在解压后的目录执行：

```sh
node scripts/serve.mjs
```

浏览器打开 http://127.0.0.1:58181 。这个地址只在本机。源码在 https://github.com/lgjichi/chengqi 。`scripts/local-ai.ps1` 启动的模型服务只允许 `http://127.0.0.1:58181` 和 `http://localhost:58181` 两个页面来源，不要把工作台改到 8000 或 8080。

AI 草案不是启动页面的前提。需要模型时，另开一个终端：

```powershell
./scripts/local-ai.ps1 start
```

脚本会联网下载公开的 llama.cpp Windows CPU 运行时，以及约 639 MB 的公开模型（技术附注：639446688 字节）。工作台里打开「AI 草案副驾」，Base URL 保持 `http://127.0.0.1:18181/v1`，点「测试连接」。结束后执行：

```powershell
./scripts/local-ai.ps1 stop
```

模型只生成 `.deal` 草案。报价、利润、diff 和客户版导出由 MoonBit 核心计算。不要把个人资料或密钥发给本地端点。
"""

NOTICES = """# 第三方许可

`web/vendor/chengqi.js` 由澄契 MoonBit 源码编译，可能包含 MoonBit core 标准库所需代码。澄契项目源码与 MoonBit core 各自适用 Apache License 2.0。

- 版权：Copyright 2025 International Digital Economy Academy
- 许可全文：`LICENSES/MoonBit-core.txt`
- 本包不附带 MoonBit 编译器

llama.cpp 运行时和 Qwen 模型不在本 zip 内。`scripts/local-ai.ps1 start` 才从各自的公开地址下载。
"""

NAME_DENY = (".private", ".git", ".env", "id_rsa", "credential", "password", "secret", "敏感")


def read_bytes(rel):
    path = ROOT / rel
    if not path.is_file():
        raise SystemExit(f"missing {rel}")
    return path.read_bytes()


def members():
    items = [(rel, read_bytes(rel)) for rel in FILES]
    items.append(("README.md", README.encode("utf-8")))
    items.append(("RUN-LOCAL.md", RUN_LOCAL.encode("utf-8")))
    items.append(("THIRD-PARTY-NOTICES.md", NOTICES.encode("utf-8")))
    items.append(("LICENSES/MoonBit-core.txt", LICENSE_SRC.read_bytes()))
    return sorted(items, key=lambda item: item[0])


def main():
    payload = members()
    names = [name for name, _ in payload]
    lowered = [name.lower() for name in names]
    for name in lowered:
        for token in NAME_DENY:
            if token in name:
                raise SystemExit(f"secret-like entry name: {name}")
    if any(name.startswith(("src/", ".private/", ".git/", ".work/")) for name in names):
        raise SystemExit("allowlist leaked")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(OUT, "w") as archive:
        for name, data in payload:
            info = zipfile.ZipInfo(name, STAMP)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 0
            info.external_attr = 0
            info.flag_bits = 0x800
            archive.writestr(info, data, compresslevel=9)
    digest = hashlib.sha256(OUT.read_bytes()).hexdigest()
    print(f"entries={len(names)}")
    print(f"sha256={digest}")
    print("secret_name_check=pass")
    for name in names:
        print(name)


if __name__ == "__main__":
    main()
