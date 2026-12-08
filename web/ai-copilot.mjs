export const DEFAULT_BASE_URL = "http://127.0.0.1:18181/v1";
export const DEFAULT_MODEL = "qwen3-0.6b";
export const REQUEST_TIMEOUT_MS = 45000;

export const DEMO_PROMPTS = [
  {
    id: "draft-site",
    mode: "draft",
    label: "演示：起草官网需求",
    text: "客户清禾茶室需要品牌官网改版。保留需求梳理、视觉规范和静态站开发三项。税率 6% 含税，目标毛利率 45%，自有日成本 1200 元。总价控制在 5 万以内，首付 40%，余款按设计和验收两期支付。",
  },
  {
    id: "revise-price",
    mode: "revise",
    label: "演示：按压价修订",
    text: "客户要求总价压到 4 万以内，首付降到 20%，验收款拉长到第 45 天，但保留官网视觉与开发两项交付物。",
  },
];

const DRAFT_RULES = [
  "你是澄契报价条款起草员。只输出一份 .deal 文稿，不要解释，不要思考过程。",
  "文稿使用这些行：项目、客户、版本、币种 CNY、税率、目标毛利率、自有日成本、交付物、付款、支出。",
  "交付物写成：交付物 \"名称\" 工期 N天 单价 金额 外包 金额。单价和外包是人民币元，可带两位小数。",
  "付款写成：付款 \"名称\" 比例 N% 第 N天。全部付款比例合计必须正好 100%。",
  "有外包时必须写支出，支出金额合计必须等于全部交付物外包合计。数字不要带元、天以外的单位。完整示例：支出 \"外包\" 金额 1000 第 5天。",
  "税率写成：税率 6% 含税 或 税率 6% 未税。金额只写十进制数字，不要写货币符号、千分位、下划线或十六进制。",
  "金额、工期和比例只是草案数字，不是已经成交的商业事实。",
  "不要输出内部利润、毛利计算结果或风险判断。用 ```deal 围栏包住全文。",
  "最小完整示例：",
  "```deal",
  "项目 \"品牌官网改版\"",
  "客户 \"清禾茶室\"",
  "版本 \"草案\"",
  "币种 CNY",
  "税率 6% 含税",
  "目标毛利率 45%",
  "自有日成本 1200",
  "交付物 \"视觉规范\" 工期 5天 单价 8000 外包 0",
  "付款 \"签约\" 比例 40% 第 0天",
  "付款 \"验收\" 比例 60% 第 12天",
  "```",
].join("\n");

export function normalizeBaseUrl(value) {
  const raw = String(value ?? "").trim();
  if (!raw) return { ok: false, error: "Base URL 不能为空" };
  let url;
  try {
    url = new URL(raw);
  } catch {
    return { ok: false, error: "Base URL 不是合法地址" };
  }
  if (url.username || url.password) return { ok: false, error: "Base URL 不能包含账号或密码" };
  if (url.search || url.hash) return { ok: false, error: "Base URL 不能包含查询参数或片段" };
  const protocol = url.protocol.toLowerCase();
  const host = url.hostname.toLowerCase();
  const loopback = host === "127.0.0.1" || host === "localhost" || host === "::1";
  if (protocol === "http:" && !loopback) return { ok: false, error: "明文 HTTP 只允许本机回环地址" };
  if (protocol !== "http:" && protocol !== "https:") return { ok: false, error: "只接受 http 或 https" };
  const path = url.pathname.replace(/\/+$/, "") || "/v1";
  const base = `${protocol}//${url.host}${path.startsWith("/") ? path : `/${path}`}`;
  return { ok: true, baseUrl: base, loopback, protocol: protocol.slice(0, -1) };
}

export function endpointNotice(baseUrl, mode) {
  const normalized = normalizeBaseUrl(baseUrl);
  if (!normalized.ok) return { ok: false, error: normalized.error };
  const where = normalized.loopback ? "本机回环端点" : "外部 HTTPS 端点";
  const payload = mode === "revise"
    ? "会发送你输入的修订意见，以及当前编辑器里的完整条款"
    : "会发送你输入的需求文本，不附带当前编辑器条款";
  return {
    ok: true,
    loopback: normalized.loopback,
    where,
    message: `即将发往${where} ${normalized.baseUrl}。${payload}。不会自动覆盖编辑器、不会自动导出、也不会把 API Key 写入磁盘。`,
  };
}

export function buildMessages({ mode, instruction, currentSource, diagnostics }) {
  return buildMessagesWithDraft({ mode, instruction, currentSource, diagnostics, previousDraft: "" });
}

export function buildMessagesWithDraft({ mode, instruction, currentSource, diagnostics, previousDraft }) {
  const task = String(instruction ?? "").trim();
  if (!task) return { ok: false, error: "请先输入需求或修订意见" };
  if (mode !== "draft" && mode !== "revise") return { ok: false, error: "未知的副驾模式" };
  const messages = [
    { role: "system", content: `${DRAFT_RULES}\n/no_think` },
  ];
  if (mode === "draft") {
    messages.push({ role: "user", content: `请按下面的客户需求起草 .deal：\n${task}` });
  } else {
    const current = String(currentSource ?? "").trim();
    if (!current) return { ok: false, error: "修订模式需要当前条款" };
    messages.push({
      role: "user",
      content: `当前条款如下，请按意见修订，保留未点名的项目、客户、币种和交付结构：\n\`\`\`deal\n${current}\n\`\`\`\n修订意见：\n${task}`,
    });
  }
  const issues = Array.isArray(diagnostics) ? diagnostics : [];
  if (issues.length) {
    const prior = String(previousDraft ?? "").trim();
    if (!prior) return { ok: false, error: "修正轮缺少上一稿条款" };
    const lines = issues.slice(0, 12).map((item) => {
      const at = item?.line != null ? `${item.line}:${item.column ?? 1}` : "?";
      return `- ${at} ${item?.code || ""} ${item?.message || ""} ${item?.suggestion || ""}`.trim();
    });
    messages.push({
      role: "user",
      content: `上一稿未通过 MoonBit 核验。请基于上一稿只修正下列诊断，仍只输出一份 .deal：\n\`\`\`deal\n${prior}\n\`\`\`\n诊断：\n${lines.join("\n")}`,
    });
  }
  return { ok: true, messages };
}

export function usesLlamaThinkingCompat(baseUrl) {
  const normalized = normalizeBaseUrl(baseUrl);
  return Boolean(normalized.ok && normalized.loopback);
}

export function completionBody(model, messages, baseUrl) {
  const body = {
    model,
    messages,
    temperature: 0.2,
    max_tokens: 1600,
    stream: false,
  };
  if (usesLlamaThinkingCompat(baseUrl)) body.chat_template_kwargs = { enable_thinking: false };
  return body;
}

export function extractDeal(content) {
  const text = String(content ?? "").replace(/<think>[\s\S]*?<\/think>/gi, "").trim();
  if (!text) return { ok: false, error: "模型返回空内容" };
  const fenced = [...text.matchAll(/```(?:deal|text)?\s*([\s\S]*?)```/gi)].map((item) => item[1].trim());
  const candidate = fenced.find((item) => item.includes("项目")) || fenced[0] || text;
  const start = candidate.indexOf("项目");
  const source = (start >= 0 ? candidate.slice(start) : candidate).trim();
  if (!source.includes("项目") || !source.includes("交付物")) {
    return { ok: false, error: "模型没有返回可识别的 .deal 条款" };
  }
  return { ok: true, source };
}

function contentOf(payload) {
  const choice = payload?.choices?.[0];
  const message = choice?.message;
  if (typeof message?.content === "string" && message.content.trim()) return message.content;
  if (Array.isArray(message?.content)) {
    const joined = message.content.map((part) => part?.text || "").join("");
    if (joined.trim()) return joined;
  }
  if (typeof choice?.text === "string" && choice.text.trim()) return choice.text;
  return "";
}

export function readCompletion(payload) {
  if (!payload || typeof payload !== "object") return { ok: false, error: "模型响应不是 JSON 对象" };
  if (payload.error) {
    const message = payload.error.message || payload.error.code || "模型端点返回错误";
    return { ok: false, error: String(message) };
  }
  return extractDeal(contentOf(payload));
}

export function readModels(payload) {
  const rows = Array.isArray(payload?.data) ? payload.data : [];
  const ids = rows.map((row) => String(row?.id || "").trim()).filter(Boolean);
  if (!ids.length) return { ok: false, error: "端点没有返回可用模型" };
  return { ok: true, models: ids };
}

function headersFor(apiKey) {
  const headers = { Accept: "application/json" };
  const key = String(apiKey ?? "").trim();
  if (key) headers.Authorization = `Bearer ${key}`;
  return headers;
}

export async function probeModels({ baseUrl, apiKey, fetchImpl, signal }) {
  const normalized = normalizeBaseUrl(baseUrl);
  if (!normalized.ok) return normalized;
  const fetcher = fetchImpl || fetch;
  const called = await fetcher(`${normalized.baseUrl}/models`, {
    method: "GET",
    headers: headersFor(apiKey),
    signal,
  }).then(async (response) => {
    const raw = await response.text();
    return { response, raw };
  }).catch((error) => ({ error }));
  if (called.error) {
    if (called.error.name === "AbortError") {
      return { ok: false, error: signal?.reason === "timeout" ? "请求超时" : "请求已取消" };
    }
    return { ok: false, error: "端点不可达" };
  }
  if (!called.response.ok) return { ok: false, error: `HTTP ${called.response.status}` };
  if (!called.raw.trim()) return { ok: false, error: "端点返回空响应" };
  let payload;
  try {
    payload = JSON.parse(called.raw);
  } catch {
    return { ok: false, error: "端点返回的不是 JSON" };
  }
  return readModels(payload);
}

export async function requestDraft({ baseUrl, apiKey, model, messages, fetchImpl, signal }) {
  const normalized = normalizeBaseUrl(baseUrl);
  if (!normalized.ok) return normalized;
  const chosen = String(model ?? "").trim();
  if (!chosen) return { ok: false, error: "请先选择模型" };
  const fetcher = fetchImpl || fetch;
  let called;
  try {
    const response = await fetcher(`${normalized.baseUrl}/chat/completions`, {
      method: "POST",
      headers: { ...headersFor(apiKey), "Content-Type": "application/json" },
      body: JSON.stringify(completionBody(chosen, messages)),
      body: JSON.stringify(completionBody(chosen, messages, normalized.baseUrl)),
      signal,
    });
    called = { response, raw: await response.text() };
  } catch (error) {
    if (error?.name === "AbortError") {
      return { ok: false, error: signal?.reason === "timeout" ? "请求超时" : "请求已取消" };
    }
    return { ok: false, error: "端点不可达" };
  }
  if (!called.response.ok) {
    let detail = "";
    try {
      detail = JSON.parse(called.raw)?.error?.message || "";
    } catch {
      detail = called.raw.trim().slice(0, 180);
    }
    return { ok: false, error: `HTTP ${called.response.status}${detail ? `：${detail}` : ""}` };
  }
  if (!called.raw.trim()) return { ok: false, error: "端点返回空响应" };
  let payload;
  try {
    payload = JSON.parse(called.raw);
  } catch {
    return { ok: false, error: "端点返回的不是 JSON" };
  }
  return readCompletion(payload);
}

function callDispatch(dispatch, request) {
  const raw = dispatch(JSON.stringify(request));
  const parsed = typeof raw === "string" ? JSON.parse(raw) : raw;
  return parsed;
}

export function verifyDraft(dispatch, { source, currentSource, mode }) {
  const evaluation = callDispatch(dispatch, { op: "evaluate", source });
  const revision = mode === "revise";
  let diff = null;
  if (revision && currentSource) {
    diff = callDispatch(dispatch, { op: "diff", left: currentSource, right: source });
  }
  const ledger = evaluation?.ok === true ? evaluation.ledger || null : null;
  return {
    ok: evaluation?.ok === true && (!revision || diff?.ok === true),
    evaluation,
    diff,
    ledger,
    diagnostics: evaluation?.ok === true ? [] : evaluation?.diagnostics || [],
  };
}
