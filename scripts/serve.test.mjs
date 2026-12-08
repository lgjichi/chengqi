import assert from "node:assert/strict";
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { createPreviewServer } from "./serve.mjs";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function start() {
  const server = createPreviewServer();
  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const { port } = server.address();
      resolve({ server, port });
    });
  });
}

function request(port, method, urlPath) {
  return new Promise((resolve, reject) => {
    const req = http.request(
      { hostname: "127.0.0.1", port, path: urlPath, method },
      (res) => {
        const chunks = [];
        res.on("data", (chunk) => chunks.push(chunk));
        res.on("end", () => {
          resolve({
            status: res.statusCode,
            type: res.headers["content-type"] ?? "",
            cache: res.headers["cache-control"] ?? "",
            body: Buffer.concat(chunks),
          });
        });
      },
    );
    req.on("error", reject);
    req.end();
  });
}

test("serves public web files with the right MIME types", async () => {
  const { server, port } = await start();
  try {
    const index = await request(port, "GET", "/");
    assert.equal(index.status, 200);
    assert.match(index.type, /^text\/html/);
    assert.equal(index.cache, "no-store");
    assert.match(index.body.toString("utf8"), /<html/i);

    const app = await request(port, "GET", "/app.mjs");
    assert.equal(app.status, 200);
    assert.match(app.type, /^text\/javascript/);

    const css = await request(port, "GET", "/styles.css");
    assert.equal(css.status, 200);
    assert.match(css.type, /^text\/css/);

    const svg = await request(port, "GET", "/assets/mark.svg");
    assert.equal(svg.status, 200);
    assert.equal(svg.type, "image/svg+xml");
    assert.equal(
      svg.body.compare(fs.readFileSync(path.join(repoRoot, "web", "assets", "mark.svg"))),
      0,
    );
  } finally {
    server.close();
  }
});

test("rejects traversal, missing files, HEAD body, and non-GET", async () => {
  const { server, port } = await start();
  try {
    for (const target of [
      "/%2e%2e/AGENTS.md",
      "/%2e%2e/%2eprivate/%E6%8A%A5%E5%90%8D%E6%95%8F%E6%84%9F%E8%B5%84%E6%96%99.csv",
      "/..%2fAGENTS.md",
      "/%2e%2e%2fpackage.json",
    ]) {
      const blocked = await request(port, "GET", target);
      assert.notEqual(blocked.status, 200);
      assert.equal(blocked.body.length, 0);
    }

    const missing = await request(port, "GET", "/no-such-file.txt");
    assert.equal(missing.status, 404);

    const head = await request(port, "HEAD", "/");
    assert.equal(head.status, 200);
    assert.match(head.type, /^text\/html/);
    assert.equal(head.body.length, 0);

    const post = await request(port, "POST", "/");
    assert.equal(post.status, 405);
    assert.equal(post.body.length, 0);
  } finally {
    server.close();
  }
});
