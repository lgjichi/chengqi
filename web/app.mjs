const $ = (id) => document.getElementById(id);

import {
  DEFAULT_BASE_URL,
  DEFAULT_MODEL,
  DEMO_PROMPTS,
  REQUEST_TIMEOUT_MS,
  buildMessagesWithDraft,
  endpointNotice,
  probeModels,
  requestDraft,
  verifyDraft,
} from "./ai-copilot.mjs";

const state = {
  engine: null,
  bridge: null,
  samples: [],
  sampleId: "",
  side: "v1",
  origin: "none",
  source: "",
  dirty: false,
  current: null,
  baseline: null,
  scenario: null,
  quote: null,
  diff: null,
  timer: 0,
};

const ai = {
  models: [DEFAULT_MODEL],
  running: false,
  controller: null,
  proposal: null,
  repairs: 0,
};

const KIND_LABEL = {
  receipt: "含税收款",
  outsource: "外包支出",
  tax: "税费预提",
  Receipt: "含税收款",
  Outsource: "外包支出",
  Tax: "税费预提",
};

const GROUP_ORDER = ["基础条款", "交付物", "付款节奏", "外部支出"];

function text(node, value) {
  node.textContent = value == null ? "" : String(value);
}

function clear(node) {
  while (node.firstChild) node.removeChild(node.firstChild);
}

function el(tag, className, value) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (value != null) node.textContent = value;
  return node;
}

function fen(value) {
  if (value == null || value === "" || Number.isNaN(Number(value))) return "—";
  const fenValue = Math.trunc(Number(value));
  const sign = fenValue < 0 ? "-" : "";
  const abs = Math.abs(fenValue);
  const yuan = Math.floor(abs / 100);
  const cents = String(abs % 100).padStart(2, "0");
  return `${sign}¥${yuan.toLocaleString("zh-CN")}.${cents}`;
}

function signedFen(value) {
  if (value == null || Number.isNaN(Number(value))) return "—";
  const n = Math.trunc(Number(value));
  if (n > 0) return `+${fen(n)}`;
  return fen(n);
}

function bps(value) {
  if (value == null || Number.isNaN(Number(value))) return "—";
  return `${(Number(value) / 100).toFixed(2)}%`;
}

function signedBps(value) {
  if (value == null || Number.isNaN(Number(value))) return "—";
  const n = Number(value) / 100;
  const body = `${n > 0 ? "+" : ""}${n.toFixed(2)} pp`;
  return body;
}

function severityName(item) {
  const raw = String(item?.severity ?? item?.level ?? "").toLowerCase();
  if (raw.includes("error") || raw === "错误") return "error";
  if (raw.includes("warn") || raw === "警告") return "warning";
  return raw || "warning";
}

function hasErrors(result) {
  if (!result) return true;
  if (result.ok === false || result.valid === false) return true;
  const list = result.diagnostics || [];
  return list.some((item) => severityName(item) === "error");
}

function ledgerOf(result) {
  return result?.ledger || result?.account || null;
}

function validResult(result) {
  return Boolean(result && result.ok === true && ledgerOf(result));
}

function dealOf(result) {
  return result?.deal || null;
}

function setBanner(kind, message) {
  const banner = $("engine-banner");
  banner.hidden = !message;
  banner.className = `engine-banner${kind ? ` is-${kind}` : ""}`;
  text(banner, message || "");
}

function setBadge(mode, message) {
  const badge = $("parse-badge");
  badge.className = `status-badge is-${mode}`;
  text(badge, message);
}

function originLabel() {
  if (state.origin === "sample" && !state.dirty) return "内置样例";
  if (state.origin === "ai") return "AI 草案（已核验）";
  if (state.origin === "local" || state.dirty) return "本地文稿";
  return "未载入";
}

function sourceKindLabel() {
  if (state.origin === "sample" && !state.dirty) return "内置样例";
  if (state.origin === "ai") return "AI 草案（已核验）";
  if (state.origin === "local" || state.dirty) return "本地文稿";
  return "未载入";
}

function currentSample() {
  return state.samples.find((item) => item.id === state.sampleId) || null;
}

function sampleText(sample, side) {
  if (!sample) return "";
  if (side === "v2") return sample.v2 || sample.head || "";
  return sample.v1 || sample.base || sample.source || "";
}

function syncGutter() {
  const source = $("source");
  const gutter = $("gutter");
  const lines = source.value.split(/\n/).length;
  const errors = new Set(
    (state.current?.diagnostics || [])
      .filter((item) => severityName(item) === "error")
      .map((item) => Number(item.line)),
  );
  clear(gutter);
  for (let index = 1; index <= lines; index += 1) {
    const item = el("li", errors.has(index) ? "is-error" : "", String(index));
    gutter.appendChild(item);
  }
}

function renderDiagnostics(list) {
  const body = $("diag-list");
  const empty = $("diag-empty");
  clear(body);
  const items = list || [];
  text($("diag-count"), String(items.length));
  empty.hidden = items.length > 0;
  body.hidden = items.length === 0;
  items.forEach((item) => {
    const level = severityName(item);
    const button = el("button", `diag-item is-${level}`);
    button.type = "button";
    const title = el("b", "", `${item.line ?? "?"}:${item.column ?? "?"} ${item.code || ""}`);
    const message = el("span", "", ` ${item.message || ""}`);
    const suggestion = el("small", "", item.suggestion || "");
    button.append(title, message, suggestion);
    button.addEventListener("click", () => focusLine(Number(item.line) || 1));
    const row = el("li");
    row.appendChild(button);
    body.appendChild(row);
  });
}

function focusLine(line) {
  const source = $("source");
  const lines = source.value.split("\n");
  let offset = 0;
  for (let index = 0; index < line - 1 && index < lines.length; index += 1) {
    offset += lines[index].length + 1;
  }
  source.focus();
  source.setSelectionRange(offset, offset + (lines[line - 1]?.length || 0));
  const lineHeight = 21;
  source.scrollTop = Math.max(0, (line - 3) * lineHeight);
}

function blankMetrics() {
  ["m-quote", "m-profit", "m-margin", "m-gap"].forEach((id) => text($(id), "—"));
  text($("m-quote-sub"), "含税实收");
  text($("m-profit-sub"), "未税收入减成本");
  text($("m-margin-sub"), "相对目标");
  text($("m-gap-sub"), "外部现金净流出峰值");
  document.querySelectorAll(".metric").forEach((node) => {
    node.classList.remove("is-danger", "is-safe");
  });
  clear($("risk-list"));
  $("risk-list").appendChild(el("p", "quiet", state.bridge ? "当前文稿没有可展示的有效账目。" : "风险规则由 MoonBit 返回后显示。"));
  clear($("cash-bars"));
  fillTable($("cash-body"), 5, "尚无有效账目");
  fillTable($("item-body"), 7, "尚无有效账目");
  text($("scenario-delta"), "相对当前条款 —");
}

function fillTable(body, span, message) {
  clear(body);
  const row = el("tr");
  const cell = el("td", "empty-cell", message);
  cell.colSpan = span;
  row.appendChild(cell);
  body.appendChild(row);
}

function markMetric(id, danger, safe) {
  const node = $(id).closest(".metric");
  node.classList.toggle("is-danger", Boolean(danger));
  node.classList.toggle("is-safe", Boolean(safe) && !danger);
}

function renderLedger(result) {
  const ledger = ledgerOf(result);
  const texts = result.texts || {};
  text($("m-quote"), texts.quote || fen(ledger.quote_fen));
  text($("m-profit"), texts.profit || fen(ledger.profit_fen));
  text($("m-margin"), texts.margin || bps(ledger.margin_bps));
  text($("m-gap"), texts.gap || fen(ledger.max_gap_fen));
  const target = Number(ledger.target_margin_bps ?? 0);
  const margin = Number(ledger.margin_bps ?? 0);
  const gap = Number(ledger.max_gap_fen ?? 0);
  text($("m-margin-sub"), texts.margin_delta || "相对目标");
  text($("m-quote-sub"), `未税 ${fen(ledger.untaxed_fen ?? ledger.untaxedFen)} · 税费 ${fen(ledger.tax_fen ?? ledger.taxFen)}`);
  text($("m-profit-sub"), `人工 ${fen(ledger.labor_fen ?? ledger.laborFen)} · 外包 ${fen(ledger.outsource_fen ?? ledger.outsourceFen)}`);
  markMetric("m-margin", target != null && margin < Number(target), target != null && margin >= Number(target));
  markMetric("m-gap", gap > 0, gap === 0);
  markMetric("m-profit", Number(ledger.profit_fen ?? ledger.profitFen) < 0, Number(ledger.profit_fen ?? ledger.profitFen) >= 0);

  const risks = ledger.risks || result.risks || [];
  const host = $("risk-list");
  clear(host);
  if (!risks.length) {
    host.appendChild(el("p", "risk is-ok", "账目结构健康，未发现垫资与毛利红线冲突"));
  } else {
    risks.forEach((risk) => {
      const level = severityName(risk);
      host.appendChild(el("p", `risk is-${level === "error" ? "error" : "warning"}`, risk.message || risk.code || ""));
    });
  }
  renderCash(ledger);
  renderItems(ledger);
}

function renderCash(ledger) {
  // 只展示核心返回的外部收付。amount_fen 恒为正，外包与税费按 kind 显示为流出。自有人工只在损益里，不进现金流。
  const events = ledger.events || ledger.cashflow || [];
  const body = $("cash-body");
  const bars = $("cash-bars");
  clear(body);
  clear(bars);
  if (!events.length) {
    fillTable(body, 5, "核心未返回现金流节点");
    return;
  }
  const balances = events.map((item) => Number(item.balance_fen ?? item.balanceFen ?? 0));
  const peak = Math.max(1, ...balances.map((item) => Math.abs(item)));
  events.forEach((item) => {
    const balance = Number(item.balance_fen ?? item.balanceFen ?? 0);
    const amount = Number(item.amount_fen ?? item.amountFen ?? 0);
    const kind = item.kind || item.type || "";
    const outflow = kind !== "receipt" && kind !== "Receipt";
    const row = el("tr");
    row.append(
      el("td", "num", `第 ${item.day ?? 0} 天`),
      el("td", "", item.label || item.name || ""),
      el("td", "", KIND_LABEL[kind] || String(kind)),
      el("td", `num${outflow ? " neg" : ""}`, fen(outflow ? -Math.abs(amount) : amount)),
      el("td", `num${balance < 0 ? " neg" : ""}`, fen(balance)),
    );
    body.appendChild(row);

    const track = el("div", "bar-track");
    const bar = el("div", `bar ${balance < 0 ? "is-neg" : "is-pos"}`);
    const width = `${Math.max(2, (Math.abs(balance) / peak) * 50)}%`;
    bar.style.width = width;
    bar.style.left = balance < 0 ? `calc(50% - ${width})` : "50%";
    track.appendChild(bar);
    const line = el("div", "bar-row");
    line.append(el("span", "", `第 ${item.day ?? 0} 天`), track);
    bars.appendChild(line);
  });
}

function renderItems(ledger) {
  const body = $("item-body");
  clear(body);
  const rows = ledger.lines || [];
  if (!rows.length) {
    fillTable(body, 7, "核心未返回交付物拆解");
    return;
  }
  rows.forEach((item) => {
    const profit = Number(item.profit_fen ?? 0);
    const row = el("tr");
    row.append(
      el("td", "", item.name || ""),
      el("td", "num", `${item.days ?? 0} 天`),
      el("td", "num", fen(item.price_fen)),
      el("td", "num", fen(item.labor_fen)),
      el("td", "num", fen(item.outsource_fen)),
      el("td", `num${profit < 0 ? " neg" : ""}`, fen(profit)),
      el("td", "num", bps(item.share_bps)),
    );
    body.appendChild(row);
  });
}

function scenarioPayload() {
  const discount = Number($("sc-discount").value);
  const tax = $("sc-tax").value;
  const dailyYuan = $("sc-daily").value;
  const payload = {
    discount_bps: Math.round(discount * 100),
    tax_mode: tax === "keep" ? null : tax,
    upfront_bps: $("sc-upfront-on").checked ? Math.round(Number($("sc-upfront").value) * 100) : null,
    daily_cost_fen: dailyYuan === "" ? null : Math.round(Number(dailyYuan) * 100),
  };
  return payload;
}

function scenarioIsIdentity() {
  const payload = scenarioPayload();
  return payload.discount_bps === 10000 && !payload.tax_mode && payload.upfront_bps == null && payload.daily_cost_fen == null;
}

async function callBridge(name, args) {
  if (typeof state.dispatch !== "function") throw new Error("核心未就绪");
  const raw = state.dispatch(JSON.stringify({ op: name, ...args }));
  return normalizeResult(raw);
}

function normalizeResult(raw) {
  if (typeof raw === "string") return JSON.parse(raw);
  return raw;
}

async function evaluate({ scenario = false } = {}) {
  if (!state.bridge || !state.source) {
    state.current = null;
    state.scenario = null;
    blankMetrics();
    renderDiagnostics([]);
    syncGutter();
    refreshActions();
    return;
  }
  let current;
  try {
    current = await callBridge("evaluate", { source: state.source });
  } catch (error) {
    state.current = null;
    state.scenario = null;
    setBadge("bad", "核心调用失败");
    setBanner("bad", error instanceof Error ? error.message : "核心调用失败");
    blankMetrics();
    refreshActions();
    return;
  }
  state.current = current;
  const errors = (current.diagnostics || []).filter((item) => severityName(item) === "error");
  const warnings = (current.diagnostics || []).filter((item) => severityName(item) === "warning");
  if (errors.length) {
    setBadge("bad", `发现 ${errors.length} 处错误`);
    setBanner("bad", "存在语法或字段错误。当前账目无效，客户导出已禁用。");
    blankMetrics();
  } else if (validResult(current)) {
    setBadge(warnings.length ? "wait" : "ok", warnings.length ? `语法通过 · ${warnings.length} 条警告` : "语法通过 · 0 错误");
    setBanner("ok", "MoonBit 确定性核算引擎 · 纯本地运行");
    renderLedger(current);
  } else {
    setBadge("bad", "核心未返回有效账目");
    setBanner("bad", "核心没有返回可展示的账目。客户导出已禁用。");
    blankMetrics();
  }
  renderDiagnostics(current.diagnostics || []);
  syncGutter();
  state.scenario = null;
  if (scenario && validResult(current) && !scenarioIsIdentity()) {
    try {
      const projected = await callBridge("evaluate", { source: state.source, scenario: scenarioPayload() });
      state.scenario = projected;
      if (validResult(projected)) {
        renderLedger(projected);
        const base = Number(ledgerOf(current).profit_fen ?? 0);
        const next = Number(ledgerOf(projected).profit_fen ?? 0);
        text($("scenario-delta"), `相对当前条款 净利润 ${signedFen(next - base)}`);
      } else {
        blankMetrics();
        setBadge("bad", "推演未形成有效账目");
        setBanner("bad", "推演结果无效。当前账目已清空，客户导出已禁用。");
        renderDiagnostics(projected?.diagnostics || []);
        text($("scenario-delta"), "推演未形成有效账目");
      }
    } catch (error) {
      state.scenario = null;
      blankMetrics();
      setBadge("bad", "推演失败");
      setBanner("bad", error instanceof Error ? error.message : "推演失败");
      text($("scenario-delta"), error instanceof Error ? error.message : "推演失败");
    }
  } else {
    text($("scenario-delta"), "相对当前条款 —");
  }
  refreshActions();
  if ($("view-diff").classList.contains("is-active")) await renderDiff();
}

function refreshActions() {
  const ready = Boolean(state.bridge);
  const loaded = Boolean(state.source);
  const exportable = ready && validResult(state.current) && (scenarioIsIdentity() || validResult(state.scenario));
  $("source").disabled = !ready;
  $("sample-select").disabled = !ready || state.samples.length === 0;
  $("import-btn").disabled = !ready;
  $("export-deal").disabled = !loaded;
  $("reset-sample").disabled = !(ready && state.origin === "sample");
  $("open-quote").disabled = !exportable;
  ["sc-discount", "sc-tax", "sc-upfront", "sc-upfront-on", "sc-daily", "reset-scenario"].forEach((id) => {
    $(id).disabled = !validResult(state.current);
  });
  $("apply-scenario").disabled = !(
    ready &&
    validResult(state.scenario) &&
    !scenarioIsIdentity()
  );
  $("diff-base").disabled = !ready;
  $("diff-head").disabled = !ready;
  $("diff-current").disabled = !(ready && loaded);
  text($("source-kind"), sourceKindLabel());
  text($("origin-pill"), originLabel());
  const sample = currentSample();
  const version = dealOf(state.current)?.header?.version || sample?.title || "未命名文稿";
  text($("version-label"), version);
}

function scheduleEvaluate() {
  window.clearTimeout(state.timer);
  state.timer = window.setTimeout(() => {
    evaluate({ scenario: true });
  }, 120);
}

function renderSamples() {
  const select = $("sample-select");
  clear(select);
  if (!state.samples.length) {
    select.appendChild(el("option", "", "等待核心样例"));
    return;
  }
  state.samples.forEach((sample) => {
    const option = el("option", "", `[内置样例] ${sample.title}`);
    option.value = sample.id;
    select.appendChild(option);
  });
  select.value = state.sampleId;
  fillDiffSelects();
}

function fillDiffSelects() {
  ["diff-base", "diff-head"].forEach((id) => clear($(id)));
  const add = (id, value, label) => {
    const option = el("option", "", label);
    option.value = value;
    $(id).appendChild(option);
  };
  state.samples.forEach((sample) => {
    add("diff-base", `${sample.id}:v1`, `[内置样例] ${sample.title} · V1`);
    add("diff-head", `${sample.id}:v2`, `[内置样例] ${sample.title} · V2`);
  });
  add("diff-head", "current", "当前编辑稿");
  if (state.sampleId) {
    $("diff-base").value = `${state.sampleId}:v1`;
    $("diff-head").value = state.samples.some((item) => item.id === state.sampleId && item.v2) ? `${state.sampleId}:v2` : "current";
  }
}

function resolveSide(token) {
  if (token === "current") return { text: state.source, label: "当前编辑稿" };
  const [id, side] = String(token).split(":");
  const sample = state.samples.find((item) => item.id === id);
  return {
    text: sampleText(sample, side),
    label: sample ? `${sample.title} · ${side.toUpperCase()}` : token,
  };
}

async function renderDiff() {
  const base = resolveSide($("diff-base").value);
  const head = resolveSide($("diff-head").value);
  text($("raw-base"), base.text || "");
  text($("raw-head"), head.text || "");
  if (!state.bridge || !base.text || !head.text) {
    ["d-quote", "d-profit", "d-margin", "d-gap"].forEach((id) => text($(id), "—"));
    return;
  }
  try {
    const report = await callBridge("diff", { left: base.text, right: head.text });
    state.diff = report;
    if (!report || report.ok !== true) {
      ["d-quote", "d-profit", "d-margin", "d-gap"].forEach((id) => text($(id), "—"));
      clear($("diff-cards"));
      const note = (report?.left_diagnostics || []).concat(report?.right_diagnostics || []).map((item) => item.message).filter(Boolean).join("；");
      $("diff-cards").appendChild(el("p", "quiet", note || "有一侧文稿无效，不能给出财务差额。"));
      return;
    }
    paintDelta("d-quote", report.quote_delta_fen, signedFen);
    paintDelta("d-profit", report.profit_delta_fen, signedFen);
    paintDelta("d-margin", report.margin_delta_bps, signedBps);
    const gap = Number(report.gap_delta_fen ?? 0);
    const gapNode = $("d-gap");
    text(gapNode, gap === 0 ? fen(0) : gap > 0 ? `垫资扩大 ${fen(gap)}` : `垫资收窄 ${fen(Math.abs(gap))}`);
    gapNode.className = gap > 0 ? "neg" : gap < 0 ? "pos" : "";
    paintChanges(report.changes || []);
  } catch (error) {
    clear($("diff-cards"));
    $("diff-cards").appendChild(el("p", "quiet", error instanceof Error ? error.message : "比对失败"));
  }
}

function paintDelta(id, value, format) {
  const node = $(id);
  text(node, format(value));
  const numeric = Number(value || 0);
  node.className = numeric < 0 ? "neg" : numeric > 0 ? "pos" : "";
}

function paintChanges(changes) {
  const host = $("diff-cards");
  clear(host);
  if (!changes.length) {
    host.appendChild(el("p", "quiet", "两个版本没有语义差异。"));
    return;
  }
  const groups = new Map();
  changes.forEach((change) => {
    const name = change.group || "其他";
    if (!groups.has(name)) groups.set(name, []);
    groups.get(name).push(change);
  });
  const names = [...groups.keys()].sort((a, b) => {
    const ai = GROUP_ORDER.indexOf(a);
    const bi = GROUP_ORDER.indexOf(b);
    return (ai < 0 ? 99 : ai) - (bi < 0 ? 99 : bi);
  });
  names.forEach((name) => {
    const section = el("section", "diff-group");
    section.appendChild(el("h3", "", name));
    groups.get(name).forEach((change) => {
      const kind = String(change.kind || "").toLowerCase();
      const tone = kind.includes("add") ? "added" : kind.includes("remov") ? "removed" : "changed";
      const label = tone === "added" ? "新增" : tone === "removed" ? "删减" : "调整";
      const card = el("p", `change is-${tone}`);
      const detail = el("span");
      detail.append(el("b", "", change.label || ""));
      if (tone === "changed") {
        detail.append(document.createTextNode(` ${change.before || ""} → ${change.after || ""}`));
      } else if (change.after || change.before) {
        detail.append(document.createTextNode(` ${change.after || change.before}`));
      }
      card.append(el("span", "tag", label), detail);
      section.appendChild(card);
    });
    host.appendChild(section);
  });
}

function loadSample(id, side) {
  const sample = state.samples.find((item) => item.id === id);
  if (!sample) return;
  state.sampleId = id;
  state.side = side;
  state.origin = "sample";
  state.dirty = false;
  state.source = sampleText(sample, side);
  $("source").value = state.source;
  $("sample-select").value = id;
  resetScenarioControls();
  evaluate();
}

function resetScenarioControls() {
  $("sc-discount").value = "100";
  text($("sc-discount-out"), "100%");
  $("sc-tax").value = "keep";
  $("sc-upfront-on").checked = false;
  $("sc-upfront").value = "40";
  text($("sc-upfront-out"), "保持");
  $("sc-daily").value = "";
}

function bindEditor() {
  $("source").addEventListener("input", () => {
    state.source = $("source").value;
    state.dirty = true;
    state.origin = state.origin === "sample" ? "sample" : "local";
    refreshActions();
    syncGutter();
    scheduleEvaluate();
  });
  $("source").addEventListener("scroll", () => {
    $("gutter").scrollTop = $("source").scrollTop;
  });
}

function bindViews() {
  $("tab-ledger").addEventListener("click", () => switchView("ledger"));
  $("tab-diff").addEventListener("click", () => switchView("diff"));
  $("sub-cash").addEventListener("click", () => switchSub("cash"));
  $("sub-items").addEventListener("click", () => switchSub("items"));
}

function switchView(name) {
  const ledger = name === "ledger";
  $("view-ledger").hidden = !ledger;
  $("view-diff").hidden = ledger;
  $("view-ledger").classList.toggle("is-active", ledger);
  $("view-diff").classList.toggle("is-active", !ledger);
  $("tab-ledger").classList.toggle("is-active", ledger);
  $("tab-diff").classList.toggle("is-active", !ledger);
  $("tab-ledger").setAttribute("aria-selected", String(ledger));
  $("tab-diff").setAttribute("aria-selected", String(!ledger));
  if (!ledger) renderDiff();
}

function switchSub(name) {
  const cash = name === "cash";
  $("panel-cash").hidden = !cash;
  $("panel-items").hidden = cash;
  $("sub-cash").classList.toggle("is-active", cash);
  $("sub-items").classList.toggle("is-active", !cash);
}

function bindScenario() {
  $("sc-discount").addEventListener("input", () => {
    text($("sc-discount-out"), `${$("sc-discount").value}%`);
    scheduleEvaluate();
  });
  $("sc-upfront").addEventListener("input", () => {
    text($("sc-upfront-out"), $("sc-upfront-on").checked ? `${$("sc-upfront").value}%` : "保持");
    scheduleEvaluate();
  });
  $("sc-upfront-on").addEventListener("change", () => {
    text($("sc-upfront-out"), $("sc-upfront-on").checked ? `${$("sc-upfront").value}%` : "保持");
    scheduleEvaluate();
  });
  $("sc-tax").addEventListener("change", scheduleEvaluate);
  $("sc-daily").addEventListener("input", scheduleEvaluate);
  $("reset-scenario").addEventListener("click", () => {
    resetScenarioControls();
    evaluate();
  });
  $("apply-scenario").addEventListener("click", async () => {
    try {
      const next = await callBridge("apply", { source: state.source, scenario: scenarioPayload() });
      if (!next || next.ok !== true || !next.source) {
        renderDiagnostics(next?.diagnostics || []);
        throw new Error("核心没有返回可写回的条款");
      }
      const textValue = next.source;
      state.source = textValue;
      state.dirty = true;
      $("source").value = textValue;
      resetScenarioControls();
      await evaluate();
    } catch (error) {
      setBanner("bad", error instanceof Error ? error.message : "写回失败");
    }
  });
}

function isRuleRow(line) {
  return /^\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)+\|?$/.test(line.trim());
}

function splitCells(line) {
  let body = line.trim();
  if (body.startsWith("|")) body = body.slice(1);
  if (body.endsWith("|")) body = body.slice(0, -1);
  const cells = [];
  let current = "";
  for (let index = 0; index < body.length; index += 1) {
    const char = body[index];
    const next = body[index + 1];
    if (char === "\\" && (next === "|" || next === "\\")) {
      current += next;
      index += 1;
    } else if (char === "|") {
      cells.push(current.trim());
      current = "";
    } else {
      current += char;
    }
  }
  cells.push(current.trim());
  return cells;
}

function alignments(rule) {
  return splitCells(rule).map((cell) => {
    const right = cell.endsWith(":");
    const left = cell.startsWith(":");
    if (right && !left) return "num";
    return "";
  });
}

function appendCells(row, tag, cells, classes) {
  cells.forEach((cell, index) => row.appendChild(el(tag, classes[index] || "", cell)));
}

function markdownTable(header, aligns, body) {
  const table = document.createElement("table");
  const thead = document.createElement("thead");
  const head = document.createElement("tr");
  appendCells(head, "th", header, aligns);
  thead.appendChild(head);
  const tbody = document.createElement("tbody");
  body.forEach((cells) => {
    const line = document.createElement("tr");
    appendCells(line, "td", cells, aligns);
    tbody.appendChild(line);
  });
  table.append(thead, tbody);
  return table;
}

export function renderMarkdown(markdown) {
  const host = el("div");
  const lines = String(markdown || "").split(/\n/);
  for (let index = 0; index < lines.length; index += 1) {
    const line = lines[index];
    const next = lines[index + 1] || "";
    if (line.trim().startsWith("|") && isRuleRow(next)) {
      const header = splitCells(line);
      const aligns = alignments(next);
      const body = [];
      index += 2;
      while (index < lines.length && lines[index].trim().startsWith("|")) {
        body.push(splitCells(lines[index]));
        index += 1;
      }
      index -= 1;
      host.appendChild(markdownTable(header, aligns, body));
    } else if (line.startsWith("# ")) host.appendChild(el("h3", "", line.slice(2)));
    else if (line.startsWith("## ")) host.appendChild(el("h4", "", line.slice(3)));
    else if (line.trim()) host.appendChild(el("p", "", line));
  }
  return host;
}

const CLIENT_EXPORT_KEYS = new Set(["ok", "markdown", "filename", "diagnostics"]);

export function clientExportAccepted(exported) {
  if (!exported || exported.ok !== true || typeof exported.markdown !== "string" || exported.markdown.length === 0) {
    return { ok: false, reason: "核心拒绝导出客户报价单" };
  }
  if (exported.filename != null && typeof exported.filename !== "string") {
    return { ok: false, reason: "导出文件名无效" };
  }
  if (exported.diagnostics != null && !Array.isArray(exported.diagnostics)) {
    return { ok: false, reason: "导出结果带有非白名单字段 diagnostics" };
  }
  const extra = Object.keys(exported).find((key) => !CLIENT_EXPORT_KEYS.has(key));
  if (extra) return { ok: false, reason: `导出结果带有非白名单字段 ${extra}` };
  return { ok: true, markdown: exported.markdown, filename: exported.filename || "客户报价单.md" };
}

async function openQuote() {
  if (!validResult(state.current)) return;
  if (!scenarioIsIdentity() && !validResult(state.scenario)) return;
  const request = { source: state.source };
  if (!scenarioIsIdentity()) request.scenario = scenarioPayload();
  const exported = await callBridge("export", request);
  if (!exported || exported.ok !== true || !exported.markdown) throw new Error("核心拒绝导出客户报价单");
  const accepted = clientExportAccepted(exported);
  if (!accepted.ok) throw new Error(accepted.reason);
  const markdown = accepted.markdown;
  state.quote = { markdown, filename: accepted.filename };
  const paper = $("client-paper");
  clear(paper);
  paper.appendChild(renderMarkdown(markdown));
  $("copy-md").disabled = false;
  $("download-md").disabled = false;
  $("print-quote").disabled = false;
  $("drawer").hidden = false;
}

function closeQuote() {
  $("drawer").hidden = true;
}

function bindQuote() {
  $("open-quote").addEventListener("click", () => {
    openQuote().catch((error) => setBanner("bad", error instanceof Error ? error.message : "导出失败"));
  });
  $("close-drawer").addEventListener("click", closeQuote);
  $("drawer-backdrop").addEventListener("click", closeQuote);
  $("copy-md").addEventListener("click", async () => {
    if (!state.quote?.markdown) return;
    await navigator.clipboard.writeText(state.quote.markdown);
    text($("copy-md"), "已复制");
    window.setTimeout(() => text($("copy-md"), "复制 Markdown"), 1200);
  });
  $("download-md").addEventListener("click", () => {
    if (!state.quote?.markdown) return;
    const blob = new Blob([state.quote.markdown], { type: "text/markdown;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const link = el("a");
    link.href = url;
    link.download = state.quote.filename || "客户报价单.md";
    link.click();
    URL.revokeObjectURL(url);
  });
  $("print-quote").addEventListener("click", () => {
    const root = $("print-root");
    clear(root);
    const paper = $("client-paper").cloneNode(true);
    root.appendChild(paper);
    window.print();
  });
}

function bindFiles() {
  $("import-btn").addEventListener("click", () => $("import-file").click());
  $("import-file").addEventListener("change", async () => {
    const file = $("import-file").files?.[0];
    if (!file) return;
    state.source = await file.text();
    state.origin = "local";
    state.dirty = true;
    $("source").value = state.source;
    resetScenarioControls();
    await evaluate();
    $("import-file").value = "";
  });
  $("export-deal").addEventListener("click", () => {
    const blob = new Blob([state.source], { type: "text/plain;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const link = el("a");
    link.href = url;
    link.download = "文稿.deal";
    link.click();
    URL.revokeObjectURL(url);
  });
  $("reset-sample").addEventListener("click", () => loadSample(state.sampleId, state.side));
  $("sample-select").addEventListener("change", () => loadSample($("sample-select").value, "v1"));
  $("diff-base").addEventListener("change", renderDiff);
  $("diff-head").addEventListener("change", renderDiff);
  $("diff-current").addEventListener("click", () => {
    $("diff-head").value = "current";
    renderDiff();
  });
}

function bindDiagnostics() {
  $("diag-toggle").addEventListener("click", () => {
    const body = $("diag-body");
    const open = body.classList.toggle("is-collapsed");
    $("diag-toggle").setAttribute("aria-expanded", String(!open));
  });
}

function aiMode() {
  return document.querySelector("input[name='ai-mode']:checked")?.value || "draft";
}

function setAiStatus(kind, message) {
  const node = $("ai-status");
  node.className = `ai-status${kind ? ` is-${kind}` : ""}`;
  text(node, message);
}

function refreshAiDisclosure() {
  const notice = endpointNotice($("ai-base").value, aiMode());
  text($("ai-disclosure"), notice.ok ? notice.message : notice.error);
}

function fillModels(ids) {
  const select = $("ai-model");
  const current = select.value;
  clear(select);
  ids.forEach((id) => select.appendChild(el("option", "", id)));
  select.value = ids.includes(current) ? current : ids[0];
  ai.models = ids;
}

function currentSourceFingerprint() {
  return state.source;
}

function clearAiProposal() {
  ai.proposal = null;
  $("ai-result").hidden = true;
  text($("ai-badge"), "");
  text($("ai-source"), "");
  clear($("ai-metrics"));
  clear($("ai-diags"));
  $("ai-accept").disabled = true;
  $("ai-repair").hidden = true;
}

function renderProposal(proposal) {
  const host = $("ai-result");
  host.hidden = false;
  const badge = $("ai-badge");
  const metrics = $("ai-metrics");
  const diags = $("ai-diags");
  clear(metrics);
  clear(diags);
  text($("ai-source"), proposal.source);
  const stale = proposal.baseFingerprint !== currentSourceFingerprint();
  const passed = proposal.verified.ok && !stale;
  badge.className = `ai-badge is-${passed ? "ok" : "bad"}`;
  if (stale) {
    text(badge, "文稿已变化，这份草案已过期，不能采用");
  } else if (proposal.verified.ok) {
    text(badge, "MoonBit 核验通过 · 0 错误 · 金额只是草案核验值");
  } else {
    const count = proposal.verified.diagnostics.length;
    text(badge, `AI 草案未通过 MoonBit 核验（${count} 处错误）`);
  }
  const ledger = proposal.verified.ledger;
  if (ledger && !stale) {
    [
      `含税总价 ${fen(ledger.quote_fen)}`,
      `预计净利润 ${fen(ledger.profit_fen)}`,
      `真实毛利率 ${bps(ledger.margin_bps)}`,
      `最大垫资缺口 ${fen(ledger.max_gap_fen)}`,
    ].forEach((line) => metrics.appendChild(el("span", "", line)));
    const delta = proposal.verified.diff;
    if (delta?.ok) {
      metrics.appendChild(el("span", "", `利润变化 ${signedFen(delta.profit_delta_fen)}`));
      metrics.appendChild(el("span", "", `毛利变化 ${signedBps(delta.margin_delta_bps)}`));
      metrics.appendChild(el("span", "", `垫资变化 ${signedFen(delta.gap_delta_fen)}`));
    }
  }
  proposal.verified.diagnostics.forEach((item) => {
    diags.appendChild(el("li", "", `${item.line ?? "?"}:${item.column ?? "?"} ${item.code || ""} ${item.message || ""} ${item.suggestion || ""}`));
  });
  const repair = $("ai-repair");
  repair.hidden = passed || stale || ai.repairs >= 1 || proposal.verified.diagnostics.length === 0;
  $("ai-accept").disabled = !passed;
}

async function runAi(repair) {
  if (ai.running || !state.dispatch) return;
  if (repair && ai.repairs >= 1) return;
  const mode = aiMode();
  if (mode === "revise" && !validResult(state.current)) {
    setAiStatus("bad", "修订模式只发送已通过 MoonBit 核验的当前条款");
    return;
  }
  const built = buildMessagesWithDraft({
    mode,
    instruction: $("ai-instruction").value,
    currentSource: state.source,
    diagnostics: repair ? ai.proposal?.verified.diagnostics : [],
    previousDraft: repair ? ai.proposal?.source : "",
  });
  if (!built.ok) {
    setAiStatus("bad", built.error);
    return;
  }
  const notice = endpointNotice($("ai-base").value, mode);
  if (!notice.ok) {
    setAiStatus("bad", notice.error);
    return;
  }
  const baseFingerprint = currentSourceFingerprint();
  ai.controller = new AbortController();
  const timer = window.setTimeout(() => ai.controller.abort("timeout"), REQUEST_TIMEOUT_MS);
  ai.running = true;
  clearAiProposal();
  $("ai-send").disabled = true;
  $("ai-repair").disabled = true;
  $("ai-cancel").hidden = false;
  setAiStatus("", repair ? "正在按诊断修正" : "正在生成草案");
  try {
    const draft = await requestDraft({
      baseUrl: $("ai-base").value,
      apiKey: $("ai-key").value,
      model: $("ai-model").value,
      messages: built.messages,
      signal: ai.controller.signal,
    });
    if (!draft.ok) {
      setAiStatus("bad", draft.error);
      return;
    }
    const verified = verifyDraft(state.dispatch, {
      mode,
      source: draft.source,
      currentSource: baseFingerprint,
    });
    ai.proposal = { source: draft.source, mode, baseFingerprint, verified };
    if (repair) ai.repairs += 1;
    else ai.repairs = 0;
    renderProposal(ai.proposal);
    setAiStatus(verified.ok ? "ok" : "bad", verified.ok ? "草案已生成，等待人工采用" : "草案已被 MoonBit 拦截");
  } finally {
    window.clearTimeout(timer);
    ai.running = false;
    ai.controller = null;
    $("ai-send").disabled = false;
    $("ai-repair").disabled = false;
    $("ai-cancel").hidden = true;
  }
}

function adoptProposal() {
  const proposal = ai.proposal;
  if (!proposal || proposal.baseFingerprint !== currentSourceFingerprint() || !proposal.verified.ok) {
    if (proposal) renderProposal(proposal);
    setAiStatus("bad", "不能采用过期或未通过核验的草案");
    return;
  }
  state.source = proposal.source;
  state.origin = "ai";
  state.dirty = true;
  $("source").value = proposal.source;
  resetScenarioControls();
  evaluate();
  setAiStatus("ok", "已采用到编辑器。来源标记为 AI 草案（已核验）。");
}

function bindAi() {
  $("ai-toggle").addEventListener("click", () => {
    const panel = $("ai-panel");
    panel.hidden = !panel.hidden;
    $("ai-toggle").setAttribute("aria-expanded", String(!panel.hidden));
    refreshAiDisclosure();
  });
  $("ai-base").addEventListener("input", refreshAiDisclosure);
  document.querySelectorAll("input[name='ai-mode']").forEach((input) => {
    input.addEventListener("change", refreshAiDisclosure);
  });
  $("ai-demo-draft").addEventListener("click", () => {
    const demo = DEMO_PROMPTS.find((item) => item.mode === "draft");
    $("ai-instruction").value = demo.text;
    document.querySelector("input[value='draft']").checked = true;
    refreshAiDisclosure();
  });
  $("ai-demo-revise").addEventListener("click", () => {
    const demo = DEMO_PROMPTS.find((item) => item.mode === "revise");
    $("ai-instruction").value = demo.text;
    document.querySelector("input[value='revise']").checked = true;
    refreshAiDisclosure();
  });
  $("ai-test").addEventListener("click", async () => {
    const button = $("ai-test");
    button.disabled = true;
    const controller = new AbortController();
    const timer = window.setTimeout(() => controller.abort("timeout"), REQUEST_TIMEOUT_MS);
    setAiStatus("", "正在读取 /v1/models");
    try {
      const found = await probeModels({
        baseUrl: $("ai-base").value,
        apiKey: $("ai-key").value,
        signal: controller.signal,
      });
      if (!found.ok) {
        setAiStatus("bad", `未连接：${found.error}`);
        return;
      }
      fillModels(found.models);
      setAiStatus("ok", `已连接，发现 ${found.models.length} 个模型`);
    } finally {
      window.clearTimeout(timer);
      button.disabled = false;
    }
  });
  $("ai-send").addEventListener("click", () => {
    runAi(false).catch((error) => setAiStatus("bad", error instanceof Error ? error.message : "生成失败"));
  });
  $("ai-repair").addEventListener("click", () => {
    runAi(true).catch((error) => setAiStatus("bad", error instanceof Error ? error.message : "修正失败"));
  });
  $("ai-cancel").addEventListener("click", () => ai.controller?.abort("cancel"));
  $("ai-accept").addEventListener("click", adoptProposal);
  $("source").addEventListener("input", () => {
    if (ai.proposal) renderProposal(ai.proposal);
  });
}

async function loadEngine() {
  const moduleUrl = new URL("./vendor/chengqi.js", import.meta.url);
  let mod;
  try {
    mod = await import(moduleUrl.href);
  } catch (error) {
    setBadge("wait", "核心未就绪");
    setBanner("wait", "核心未就绪。账目只在 MoonBit 核心返回有效结果后显示，此处不会填入示例数字。");
    return;
  }
  if (typeof mod.chengqi_dispatch !== "function") {
    setBadge("bad", "核心接口不完整");
    setBanner("bad", "核心没有导出 chengqi_dispatch。已拒绝用页面规则补算。");
    return;
  }
  state.dispatch = mod.chengqi_dispatch;
  state.bridge = mod;
  let listed;
  try {
    listed = await callBridge("samples", {});
  } catch (error) {
    setBadge("bad", "样例接口失败");
    setBanner("bad", error instanceof Error ? error.message : "样例接口失败");
    refreshActions();
    return;
  }
  state.samples = Array.isArray(listed) ? listed : listed?.samples || [];
  if (!state.samples.length) {
    setBanner("wait", "核心没有返回内置样例。可以导入本地 .deal。");
  }
  state.sampleId = state.samples[0]?.id || "";
  renderSamples();
  if (state.sampleId) loadSample(state.sampleId, "v1");
  else refreshActions();
}

if (typeof document !== "undefined") {
  bindEditor();
  bindViews();
  bindScenario();
  bindQuote();
  bindFiles();
  bindDiagnostics();
  bindAi();
  syncGutter();
  loadEngine();
}
