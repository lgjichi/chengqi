import http from "node:http";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const HOST = "127.0.0.1";
const PORT = 58181;
const WEB_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "web");

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".svg": "image/svg+xml",
};

function isInsideWebRoot(resolved) {
  const relative = path.relative(WEB_ROOT, resolved);
  return relative === "" || (!relative.startsWith("..") && !path.isAbsolute(relative));
}

function resolveWebPath(urlPath) {
  let decoded;
  try {
    decoded = decodeURIComponent(urlPath);
  } catch {
    return null;
  }
  if (decoded.includes("\0")) return null;
  const relative = decoded.replace(/^\/+/, "");
  const resolved = path.resolve(WEB_ROOT, relative);
  if (!isInsideWebRoot(resolved)) return null;
  return resolved;
}

async function handle(req, res) {
  if (req.method !== "GET" && req.method !== "HEAD") {
    res.writeHead(405, { Allow: "GET, HEAD" });
    res.end();
    return;
  }

  let pathname;
  try {
    pathname = new URL(req.url ?? "/", `http://${HOST}`).pathname;
  } catch {
    res.writeHead(400);
    res.end();
    return;
  }

  if (pathname === "/") pathname = "/index.html";
  const filePath = resolveWebPath(pathname);
  if (!filePath) {
    res.writeHead(403);
    res.end();
    return;
  }

  let stat;
  try {
    stat = await fs.stat(filePath);
  } catch {
    res.writeHead(404);
    res.end();
    return;
  }
  if (!stat.isFile()) {
    res.writeHead(404);
    res.end();
    return;
  }
  let realPath;
  try {
    realPath = await fs.realpath(filePath);
  } catch {
    res.writeHead(404);
    res.end();
    return;
  }
  if (!isInsideWebRoot(realPath)) {
    res.writeHead(403);
    res.end();
    return;
  }

  const type = MIME[path.extname(filePath).toLowerCase()] ?? "application/octet-stream";
  res.writeHead(200, {
    "Content-Type": type,
    "Content-Length": stat.size,
    "Cache-Control": "no-store",
  });
  if (req.method === "HEAD") {
    res.end();
    return;
  }
  res.end(await fs.readFile(realPath));
}

export function createPreviewServer() {
  return http.createServer((req, res) => {
    handle(req, res).catch(() => {
      if (!res.headersSent) res.writeHead(500);
      res.end();
    });
  });
}

function listen(port) {
  const server = createPreviewServer();
  server.on("error", (error) => {
    if (error && error.code === "EADDRINUSE" && port === PORT) {
      console.error(
        `Port ${PORT} is already in use. Open http://${HOST}:${PORT}/ or stop the existing preview server.`,
      );
      process.exitCode = 1;
      return;
    }
    console.error(error && error.message ? error.message : String(error));
    process.exitCode = 1;
  });
  server.listen(port, HOST, () => {
    console.log(`Preview: http://${HOST}:${port}/`);
  });
}

const isDirect = process.argv[1] && pathToFileURL(path.resolve(process.argv[1])).href === import.meta.url;
if (isDirect) listen(PORT);
