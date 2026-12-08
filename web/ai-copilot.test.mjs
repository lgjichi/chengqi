import http from "node:http";
// 本文件的 HTTP 服务是 STUB_HTTP_NOT_A_REAL_MODEL，只检查请求协议。
// evaluate 与 diff 调用 web/vendor/chengqi.js 的真实 chengqi_dispatch，不能把 stub 当成模型证据。
import fs from "node:fs";
import assert from "node:assert/strict";
import test from "node:test";
import { chengqi_dispatch } from "./vendor/chengqi.js";
import {
  DEFAULT_BASE_URL,
  buildMessagesWithDraft,
  completionBody,
  endpointNotice,
  normalizeBaseUrl,
  probeModels,
  requestDraft,
  verifyDraft,
} from "./ai-copilot.mjs";

const STUDIO = fs.readFileSync(new URL("../examples/studio-v1.deal", import.meta.url), "utf8").replace(/\r\n/g, "\n").trim();

const BAD_RATIO = STUDIO.replace("比例 30% 第 17天", "比例 10% 第 17天");

function listen(handler) {
  const server = http.createServer(handler);
  return new Promise((resolve) => {
    server.listen(0, "127.0.0.1", () => resolve(server));
  });
}

test("默认地址是本机 18181，外部明文 HTTP 被拒绝", () => {
  assert.equal(DEFAULT_BASE_URL, "http://127.0.0.1:18181/v1");
  assert.equal(normalizeBaseUrl("http://127.0.0.1:18181/v1/").baseUrl, DEFAULT_BASE_URL);
  assert.equal(normalizeBaseUrl("http://example.com/v1").ok, false);
  assert.equal(normalizeBaseUrl("https://api.example.com/v1").ok, true);
});

test("只有本机端点附加 llama thinking 兼容字段", () => {
  const local = completionBody("Qwen3-0.6B-Q8_0.gguf", [], DEFAULT_BASE_URL);
  const remote = completionBody("gpt-4.1-mini", [], "https://api.example.com/v1");
  assert.deepEqual(local.chat_template_kwargs, { enable_thinking: false });
  assert.equal(local.max_tokens, 1600);
  assert.equal(Object.hasOwn(remote, "chat_template_kwargs"), false);
  assert.equal(remote.stream, false);
});

test("修正轮把上一稿和诊断一起送回", () => {
  const built = buildMessagesWithDraft({
    mode: "draft",
    instruction: "把首付改成 20%",
    diagnostics: [{ line: 12, column: 1, code: "PAYMENT_RATIO_NOT_100", message: "付款比例合计不是 100%" }],
    previousDraft: BAD_RATIO,
  });
  assert.equal(built.ok, true);
  assert.match(built.messages.at(-1).content, /PAYMENT_RATIO_NOT_100/);
  assert.match(built.messages.at(-1).content, /比例 10% 第 17天/);
  assert.match(built.messages[0].content, /\/no_think/);
  const missing = buildMessagesWithDraft({
    mode: "draft",
    instruction: "修正",
    diagnostics: [{ code: "PAYMENT_RATIO_NOT_100", message: "合计不是 100%" }],
  });
  assert.equal(missing.ok, false);
});

test("修订模式发送前提示会附带当前条款", () => {
  const notice = endpointNotice(DEFAULT_BASE_URL, "revise");
  assert.equal(notice.loopback, true);
  assert.match(notice.message, /当前编辑器里的完整条款/);
  assert.match(endpointNotice("https://api.example.com/v1", "draft").message, /外部 HTTPS/);
});

test("STUB_HTTP_NOT_A_REAL_MODEL：合法草案经真实 MoonBit evaluate 与 diff", async () => {
  let seen = null;
  const server = await listen((request, response) => {
    if (request.method === "POST" && request.url === "/v1/chat/completions") {
      const chunks = [];
      request.on("data", (chunk) => chunks.push(chunk));
      request.on("end", () => {
        seen = JSON.parse(Buffer.concat(chunks).toString("utf8"));
        const body = {
          choices: [{ message: { content: "说明文字\n```deal\n" + STUDIO + "\n```" } }],
        };
        response.writeHead(200, { "content-type": "application/json" });
        response.end(JSON.stringify(body));
      });
      return;
    }
    response.writeHead(404).end();
  });
  const baseUrl = `http://127.0.0.1:${server.address().port}/v1`;
  try {
    const draft = await requestDraft({
      baseUrl,
      model: "stub-model",
      messages: [{ role: "user", content: "demo" }],
    });
    assert.equal(draft.ok, true);
    assert.equal(seen.model, "stub-model");
    assert.equal(seen.stream, false);
    assert.deepEqual(seen.chat_template_kwargs, { enable_thinking: false });
    const verified = verifyDraft(chengqi_dispatch, {
      mode: "revise",
      source: draft.source,
      currentSource: STUDIO.replace("单价 18000", "单价 16000"),
    });
    assert.equal(verified.ok, true);
    assert.equal(typeof verified.ledger.quote_fen, "number");
    assert.equal(verified.ledger.quote_fen > 0, true);
    assert.equal(verified.diff.ok, true);
    assert.equal(typeof verified.diff.profit_delta_fen, "number");
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test("STUB_HTTP_NOT_A_REAL_MODEL：付款比例不足由真实内核拦截", async () => {
  const server = await listen((request, response) => {
    response.writeHead(200, { "content-type": "application/json" });
    response.end(JSON.stringify({ choices: [{ message: { content: BAD_RATIO } }] }));
  });
  const baseUrl = `http://127.0.0.1:${server.address().port}/v1`;
  try {
    const draft = await requestDraft({ baseUrl, model: "stub-model", messages: [] });
    const verified = verifyDraft(chengqi_dispatch, { mode: "draft", source: draft.source });
    assert.equal(verified.ok, false);
    assert.equal(verified.ledger, null);
    assert.equal(verified.diagnostics.some((item) => item.code === "PAYMENT_RATIO_NOT_100"), true);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test("STUB_HTTP_NOT_A_REAL_MODEL：不可达、非 200 和空响应都不假装成功", async () => {
  const down = await probeModels({ baseUrl: "http://127.0.0.1:9/v1" });
  assert.equal(down.ok, false);
  assert.match(down.error, /不可达/);

  const deniedServer = await listen((request, response) => {
    response.writeHead(503, { "content-type": "application/json" });
    response.end(JSON.stringify({ error: { message: "model loading" } }));
  });
  const emptyServer = await listen((request, response) => {
    response.writeHead(200, { "content-type": "application/json" });
    response.end("");
  });
  const deniedRoot = `http://127.0.0.1:${deniedServer.address().port}/v1`;
  const emptyRoot = `http://127.0.0.1:${emptyServer.address().port}/v1`;
  try {
    const denied = await probeModels({ baseUrl: deniedRoot });
    assert.equal(denied.ok, false);
    assert.match(denied.error, /HTTP 503/);
    const empty = await requestDraft({ baseUrl: emptyRoot, model: "stub-model", messages: [] });
    assert.equal(empty.ok, false);
    assert.match(empty.error, /空响应/);
  } finally {
    await Promise.all([
      new Promise((resolve) => deniedServer.close(resolve)),
      new Promise((resolve) => emptyServer.close(resolve)),
    ]);
  }
});
