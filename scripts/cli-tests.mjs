import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const scratch = mkdtempSync(path.join(tmpdir(), "chengqi-cli-"));
const failures = [];

function moonEnv() {
  const home = process.env.MOON_HOME;
  if (!home) return process.env;
  const bin = path.join(home, "bin");
  const separator = process.platform === "win32" ? ";" : ":";
  return { ...process.env, PATH: `${bin}${separator}${process.env.PATH ?? ""}` };
}

function cli(args) {
  return spawnSync("moon", ["run", "src/cli", "--target", "js", "--", ...args], {
    cwd: root,
    env: moonEnv(),
    encoding: "utf8",
    shell: false,
  });
}

function check(name, condition, detail) {
  if (condition) {
    console.log(`ok  ${name}`);
  } else {
    failures.push(`${name}: ${detail}`);
    console.error(`fail  ${name}\n${detail}`);
  }
}

function expect(name, args, status, includes = [], excludes = []) {
  const result = cli(args);
  const output = `${result.stdout ?? ""}\n${result.stderr ?? ""}`;
  const found = includes.every((text) => output.includes(text));
  const absent = excludes.every((text) => !output.includes(text));
  check(
    name,
    result.status === status && found && absent,
    `status=${result.status}\n${output}`,
  );
}

try {
  expect("usage", [], 1, ["用法:"]);
  expect("samples", ["samples"], 0, ["studio", "样例正文已内置"]);
  expect(
    "check success",
    ["check", "examples/studio-v1.deal"],
    0,
    ["客户含税总价", "预计净利润"],
    ["错误"],
  );
  expect(
    "diff success",
    ["diff", "examples/studio-v1.deal", "examples/studio-v2.deal"],
    0,
    ["总报价变化", "净利润变化"],
  );
  expect(
    "export success",
    ["export", "examples/studio-v1.deal"],
    0,
    ["# 品牌官网改版与前端交付", "含税总价：¥46,000.00"],
  );

  const missing = path.join(scratch, "missing.deal");
  expect("missing file", ["check", missing], 1, [`找不到文件：${missing}`], ["客户含税总价"]);
  expect(
    "missing second file",
    ["diff", "examples/studio-v1.deal", missing],
    1,
    [`找不到文件：${missing}`],
    ["总报价变化"],
  );

  const empty = path.join(scratch, "empty.deal");
  writeFileSync(empty, "");
  expect("empty file", ["check", empty], 1, [`文件为空：${empty}`], ["客户含税总价"]);

  const invalid = path.join(scratch, "invalid.deal");
  writeFileSync(invalid, "这不是一份报价文稿\n", "utf8");
  expect("invalid deal", ["check", invalid], 1, ["诊断："], ["客户含税总价"]);
  expect("invalid export", ["export", invalid], 1, ["诊断："], ["含税总价："]);

  const directory = path.join(scratch, "not-a-file.deal");
  mkdirSync(directory);
  expect("directory read", ["check", directory], 1, [`读取文件失败：${directory}`], ["客户含税总价", "找不到文件"]);
} finally {
  rmSync(scratch, { recursive: true, force: true });
}

if (failures.length > 0) {
  console.error(`\n${failures.length} CLI test(s) failed`);
  process.exit(1);
}
console.log("CLI tests passed");
