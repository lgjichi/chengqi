import assert from "node:assert/strict";
import test from "node:test";
import { chengqi_dispatch } from "./vendor/chengqi.js";
import { renderMarkdown } from "./app.mjs";

class TestNode {
  constructor(tagName) {
    this.tagName = tagName;
    this.className = "";
    this.textContent = "";
    this.children = [];
  }

  append(...nodes) {
    this.children.push(...nodes);
  }

  appendChild(node) {
    this.children.push(node);
    return node;
  }
}

globalThis.document = {
  createElement(tagName) {
    return new TestNode(tagName);
  },
};

function nodes(root) {
  const found = [];
  const visit = (node) => {
    found.push(node);
    node.children.forEach(visit);
  };
  visit(root);
  return found;
}

function byTag(root, tagName) {
  return nodes(root).filter((node) => node.tagName === tagName);
}

test("真实样例报价单把管道表渲染成表格且标记只作为文本", () => {
  const listed = JSON.parse(chengqi_dispatch(JSON.stringify({ op: "samples" })));
  const source = listed.samples[0].v1;
  const exported = JSON.parse(chengqi_dispatch(JSON.stringify({ op: "export", source })));
  const paper = renderMarkdown(`${exported.markdown}\n<script>window.__quoteXss = 1</script>`);
  const tables = byTag(paper, "table");
  assert.equal(tables.length, 2);
  tables.forEach((table) => {
    assert.deepEqual(table.children.map((child) => child.tagName), ["thead", "tbody"]);
    assert.equal(byTag(table.children[0], "tr").length, 1);
    assert.ok(byTag(table.children[1], "tr").length > 0);
  });

  const deliveryHeads = byTag(tables[0], "th");
  assert.deepEqual(deliveryHeads.map((cell) => cell.textContent), ["交付物", "工期", "报价"]);
  assert.equal(deliveryHeads[2].className, "num");
  const deliveryCells = byTag(tables[0].children[1], "td");
  assert.equal(deliveryCells[0].textContent, "需求梳理与信息架构");
  assert.equal(deliveryCells[2].textContent, "¥6,000.00");

  const paymentHeads = byTag(tables[1], "th");
  assert.deepEqual(paymentHeads.map((cell) => cell.textContent), ["节点", "时间", "比例", "含税金额"]);
  assert.equal(byTag(tables[1].children[1], "td")[0].textContent, "签约启动");

  assert.equal(byTag(paper, "h3")[0].textContent, "品牌官网改版与前端交付");
  assert.equal(exported.markdown.includes("客户报价单"), false);
  assert.equal(byTag(paper, "h4").length, 3);
  assert.ok(byTag(paper, "p").some((node) => node.textContent.includes("含税总价：¥46,000.00")));
  assert.equal(byTag(paper, "script").length, 0);
  assert.ok(byTag(paper, "p").some((node) => node.textContent === "<script>window.__quoteXss = 1</script>"));
});

test("交付物名称里的竖线按转义保留且仍是三列", () => {
  const listed = JSON.parse(chengqi_dispatch(JSON.stringify({ op: "samples" })));
  const source = listed.samples[0].v1.replace("需求梳理与信息架构", "A|B\\\\方案");
  const exported = JSON.parse(chengqi_dispatch(JSON.stringify({ op: "export", source })));
  assert.equal(exported.ok, true);
  const paper = renderMarkdown(exported.markdown);
  const delivery = byTag(paper, "table")[0];
  const heads = byTag(delivery, "th");
  const row = byTag(delivery.children[1], "tr")[0];
  const cells = byTag(row, "td");
  assert.equal(heads.length, 3);
  assert.equal(cells.length, 3);
  assert.equal(cells[0].textContent, "A|B\\方案");
  assert.equal(cells[1].textContent, "3天");
  assert.equal(cells[2].textContent, "¥6,000.00");
});

test("交付物名称里的反斜线竖线还原为三列且首格精确", () => {
  const listed = JSON.parse(chengqi_dispatch(JSON.stringify({ op: "samples" })));
  const source = listed.samples[0].v1.replace("需求梳理与信息架构", "A\\\\|B");
  const exported = JSON.parse(chengqi_dispatch(JSON.stringify({ op: "export", source })));
  assert.equal(exported.ok, true);
  const paper = renderMarkdown(exported.markdown);
  const delivery = byTag(paper, "table")[0];
  const row = byTag(delivery.children[1], "tr")[0];
  const cells = byTag(row, "td");
  assert.equal(byTag(delivery, "th").length, 3);
  assert.equal(cells.length, 3);
  assert.equal(cells[0].textContent, "A\\|B");
  assert.equal(cells[1].textContent, "3天");
  assert.equal(cells[2].textContent, "¥6,000.00");
});
