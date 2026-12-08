import assert from "node:assert/strict";
import test from "node:test";
import { chengqi_dispatch } from "./vendor/chengqi.js";
import { clientExportAccepted } from "./app.mjs";

test("客户可见名称含风险、自有、毛利时仍接受报价单", () => {
  const markdown = [
    "# 风险管理系统定制",
    "",
    "客户 自有品牌工作室",
    "",
    "## 交付物",
    "",
    "- 毛利看板界面 工期 5天",
    "",
    "合计 ¥12,000.00",
  ].join("\n");
  const accepted = clientExportAccepted({
    ok: true,
    markdown,
    filename: "风险管理系统定制-V1.md",
  });
  assert.equal(accepted.ok, true);
  assert.equal(accepted.markdown, markdown);
  assert.equal(accepted.filename, "风险管理系统定制-V1.md");
});

test("真实样例 export 的 diagnostics 元数据可接受且只留下客户 markdown", () => {
  const listed = JSON.parse(chengqi_dispatch(JSON.stringify({ op: "samples" })));
  const source = listed.samples[0].v1;
  const exported = JSON.parse(chengqi_dispatch(JSON.stringify({ op: "export", source })));
  assert.equal(exported.ok, true);
  assert.ok(Array.isArray(exported.diagnostics));
  assert.equal(typeof exported.markdown, "string");
  assert.ok(exported.markdown.includes("清禾茶室"));

  const accepted = clientExportAccepted(exported);
  assert.equal(accepted.ok, true);
  assert.equal(accepted.markdown, exported.markdown);
  assert.equal(accepted.filename, exported.filename);
  assert.equal(Object.hasOwn(accepted, "diagnostics"), false);
  assert.deepEqual(Object.keys(accepted).sort(), ["filename", "markdown", "ok"]);

  const rejected = clientExportAccepted({ ...exported, ledger: { profit_fen: 1 } });
  assert.equal(rejected.ok, false);
  assert.match(rejected.reason, /ledger/);
});
