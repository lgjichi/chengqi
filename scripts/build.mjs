import { spawnSync } from "node:child_process";
import { copyFileSync, mkdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function moonEnv() {
  const home = process.env.MOON_HOME;
  if (!home) return process.env;
  const bin = path.join(home, "bin");
  const separator = process.platform === "win32" ? ";" : ":";
  return { ...process.env, PATH: `${bin}${separator}${process.env.PATH ?? ""}` };
}

function run(command, args) {
  const result = spawnSync(command, args, {
    cwd: root,
    env: moonEnv(),
    stdio: "inherit",
    shell: false,
  });
  if (result.error) {
    console.error(result.error.message);
    process.exit(127);
  }
  if (result.status !== 0) process.exit(result.status ?? 1);
}

run("moon", ["check", "--target", "js"]);
run("moon", ["test", "--target", "js"]);
run("moon", ["build", "--target", "js"]);

const bundle = path.join(root, "_build", "js", "debug", "build", "src", "jsapi", "jsapi.js");
const destinationDir = path.join(root, "web", "vendor");
mkdirSync(destinationDir, { recursive: true });
copyFileSync(bundle, path.join(destinationDir, "chengqi.js"));
console.log("browser bundle: web/vendor/chengqi.js");
