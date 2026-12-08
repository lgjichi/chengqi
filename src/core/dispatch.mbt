fn json_escape(value : String) -> String {
  let mut out = ""
  for ch in value {
    if ch == '\\' {
      out = out + "\\\\"
    } else if ch == '"' {
      out = out + "\\\""
    } else if ch == '\n' {
      out = out + "\\n"
    } else if ch == '\r' {
      out = out + "\\r"
    } else if ch == '\t' {
      out = out + "\\t"
    } else {
      out = out + ch.to_string()
    }
  }
  out
}

fn j_string(value : String) -> String {
  "\"" + json_escape(value) + "\""
}

fn j_join(items : Array[String]) -> String {
  let mut out = ""
  for i = 0; i < items.length(); i = i + 1 {
    if i > 0 {
      out = out + ","
    }
    out = out + items[i]
  }
  out
}

fn severity_name(severity : Severity) -> String {
  match severity {
    Error => "error"
    Warning => "warning"
  }
}

fn mode_name(mode : TaxMode) -> String {
  match mode {
    Inclusive => "inclusive"
    Exclusive => "exclusive"
  }
}

fn kind_name(kind : CashKind) -> String {
  match kind {
    Receipt => "receipt"
    Outsource => "outsource"
    Tax => "tax"
  }
}

fn change_name(kind : ChangeKind) -> String {
  match kind {
    Added => "added"
    Removed => "removed"
    Changed => "changed"
  }
}

fn diagnostic_json(item : Diagnostic) -> String {
  "{" + j_join([
    "\"code\":" + j_string(item.code),
    "\"severity\":" + j_string(severity_name(item.severity)),
    "\"line\":" + item.line.to_string(),
    "\"column\":" + item.column.to_string(),
    "\"message\":" + j_string(item.message),
    "\"suggestion\":" + j_string(item.suggestion),
  ]) + "}"
}

fn diagnostics_json(items : Array[Diagnostic]) -> String {
  let rows : Array[String] = []
  for item in items {
    rows.push(diagnostic_json(item))
  }
  "[" + j_join(rows) + "]"
}

fn adjustment_json(adjustment : Adjustment) -> String {
  match adjustment {
    Adjustment::None => "{\"type\":\"none\"}"
    Adjustment::Percent(rate) => "{\"type\":\"percent\",\"bps\":" + rate.to_string() + "}"
    Adjustment::FixedFen(amount) => "{\"type\":\"fixed_fen\",\"fen\":" + amount.to_string() + "}"
  }
}

fn deal_json(deal : Deal) -> String {
  let header = "{" + j_join([
    "\"project\":" + j_string(deal.header.project),
    "\"client\":" + j_string(deal.header.client),
    "\"version\":" + j_string(deal.header.version),
    "\"currency\":" + j_string(deal.header.currency),
    "\"tax_bps\":" + deal.header.tax_bps.to_string(),
    "\"tax_mode\":" + j_string(mode_name(deal.header.tax_mode)),
    "\"target_margin_bps\":" + deal.header.target_margin_bps.to_string(),
    "\"daily_cost_fen\":" + deal.header.daily_cost_fen.to_string(),
    "\"adjustment\":" + adjustment_json(deal.header.adjustment),
  ]) + "}"
  let deliverables : Array[String] = []
  for item in deal.deliverables {
    deliverables.push("{" + j_join([
      "\"name\":" + j_string(item.name),
      "\"days\":" + item.days.to_string(),
      "\"price_fen\":" + item.price_fen.to_string(),
      "\"outsource_fen\":" + item.outsource_fen.to_string(),
      "\"line\":" + item.line.to_string(),
    ]) + "}")
  }
  let payments : Array[String] = []
  for item in deal.payments {
    payments.push("{" + j_join([
      "\"name\":" + j_string(item.name),
      "\"ratio_bps\":" + item.ratio_bps.to_string(),
      "\"day\":" + item.day.to_string(),
      "\"line\":" + item.line.to_string(),
    ]) + "}")
  }
  let payouts : Array[String] = []
  for item in deal.payouts {
    payouts.push("{" + j_join([
      "\"name\":" + j_string(item.name),
      "\"amount_fen\":" + item.amount_fen.to_string(),
      "\"day\":" + item.day.to_string(),
      "\"line\":" + item.line.to_string(),
    ]) + "}")
  }
  "{" + j_join([
    "\"header\":" + header,
    "\"deliverables\":[" + j_join(deliverables) + "]",
    "\"payments\":[" + j_join(payments) + "]",
    "\"payouts\":[" + j_join(payouts) + "]",
  ]) + "}"
}

fn ledger_json(ledger : Ledger, lines : Array[LineView]) -> String {
  let events : Array[String] = []
  for event in ledger.events {
    events.push("{" + j_join([
      "\"day\":" + event.day.to_string(),
      "\"label\":" + j_string(event.label),
      "\"kind\":" + j_string(kind_name(event.kind)),
      "\"amount_fen\":" + event.amount_fen.to_string(),
      "\"balance_fen\":" + event.balance_fen.to_string(),
    ]) + "}")
  }
  let risks : Array[String] = []
  for risk in ledger.risks {
    risks.push("{" + j_join([
      "\"code\":" + j_string(risk.code),
      "\"severity\":" + j_string(severity_name(risk.severity)),
      "\"message\":" + j_string(risk.message),
    ]) + "}")
  }
  let rows : Array[String] = []
  for line in lines {
    rows.push("{" + j_join([
      "\"name\":" + j_string(line.name),
      "\"days\":" + line.days.to_string(),
      "\"price_fen\":" + line.price_fen.to_string(),
      "\"labor_fen\":" + line.labor_fen.to_string(),
      "\"outsource_fen\":" + line.outsource_fen.to_string(),
      "\"profit_fen\":" + line.profit_fen.to_string(),
      "\"share_bps\":" + line.share_bps.to_string(),
    ]) + "}")
  }
  "{" + j_join([
    "\"quote_fen\":" + ledger.quote_fen.to_string(),
    "\"untaxed_fen\":" + ledger.untaxed_fen.to_string(),
    "\"tax_fen\":" + ledger.tax_fen.to_string(),
    "\"labor_fen\":" + ledger.labor_fen.to_string(),
    "\"outsource_fen\":" + ledger.outsource_fen.to_string(),
    "\"total_cost_fen\":" + ledger.total_cost_fen.to_string(),
    "\"profit_fen\":" + ledger.profit_fen.to_string(),
    "\"margin_bps\":" + ledger.margin_bps.to_string(),
    "\"target_margin_bps\":" + ledger.target_margin_bps.to_string(),
    "\"total_days\":" + ledger.total_days.to_string(),
    "\"effective_daily_fen\":" + ledger.effective_daily_fen.to_string(),
    "\"max_gap_fen\":" + ledger.max_gap_fen.to_string(),
    "\"terminal_cash_fen\":" + ledger.terminal_cash_fen.to_string(),
    "\"events\":[" + j_join(events) + "]",
    "\"risks\":[" + j_join(risks) + "]",
    "\"lines\":[" + j_join(rows) + "]",
  ]) + "}"
}

fn texts_json(ledger : Ledger) -> String {
  let delta = ledger.margin_bps - ledger.target_margin_bps
  "{" + j_join([
    "\"quote\":" + j_string(format_yuan(ledger.quote_fen)),
    "\"profit\":" + j_string(format_yuan(ledger.profit_fen)),
    "\"margin\":" + j_string(format_bps(ledger.margin_bps)),
    "\"gap\":" + j_string(format_yuan(ledger.max_gap_fen)),
    "\"margin_delta\":" + j_string(format_signed_bps(delta)),
    "\"chinese_amount\":" + j_string(chinese_amount(ledger.quote_fen)),
  ]) + "}"
}

fn parse_root(request : String) -> Json? {
  try {
    Some(@json.parse(request))
  } catch {
    _ => None
  }
}

fn json_field(root : Json, key : String) -> Json? {
  root.value(key)
}

fn json_text(root : Json, key : String) -> String? {
  match json_field(root, key) {
    Some(value) => value.as_string()
    None => None
  }
}

fn whole_number(value : Double) -> Int64? {
  if value.is_nan() || value.is_inf() {
    None
  } else {
    let rounded = value.to_int64()
    if rounded.to_double() == value {
      Some(rounded)
    } else {
      None
    }
  }
}

fn json_i32_value(value : Json) -> Int32? {
  match value.as_number() {
    Some(number) =>
      match whole_number(number) {
        Some(parsed) =>
          if parsed > 2147483647L || parsed < -2147483648L {
            None
          } else {
            Some(parsed.to_int())
          }
        None => None
      }
    None => None
  }
}

fn json_i64_value(value : Json) -> Int64? {
  match value.as_number() {
    Some(number) => whole_number(number)
    None => None
  }
}

fn invalid_request(message : String) -> String {
  let item : Diagnostic = {
    code: "REQUEST_INVALID",
    severity: Error,
    line: 1,
    column: 1,
    message,
    suggestion: "按 chengqi_dispatch 的 JSON 契约重新发送",
  }
  "{" + j_join([
    "\"ok\":false",
    "\"diagnostics\":" + diagnostics_json([item]),
  ]) + "}"
}

fn read_scenario(root : Json) -> Result[Scenario, String] {
  match json_field(root, "scenario") {
    None => Ok(Scenario::identity())
    Some(value) =>
      match value.as_null() {
        Some(_) => Ok(Scenario::identity())
        None => {
          let discount = match json_field(value, "discount_bps") {
            None => 10000
            Some(field) =>
              match json_i32_value(field) {
                Some(parsed) => parsed
                None => return Err("discount_bps 必须是整数")
              }
          }
          let tax_mode : TaxMode? = match json_field(value, "tax_mode") {
            None => None
            Some(field) =>
              match field.as_null() {
                Some(_) => None
                None =>
                  match field.as_string() {
                    Some("inclusive") => Some(TaxMode::Inclusive)
                    Some("exclusive") => Some(TaxMode::Exclusive)
                    _ => return Err("tax_mode 只能是 inclusive、exclusive 或 null")
                  }
              }
          }
          let upfront : Int32? = match json_field(value, "upfront_bps") {
            None => None
            Some(field) =>
              match field.as_null() {
                Some(_) => None
                None =>
                  match json_i32_value(field) {
                    Some(parsed) => Some(parsed)
                    None => return Err("upfront_bps 必须是整数或 null")
                  }
              }
          }
          let daily : Int64? = match json_field(value, "daily_cost_fen") {
            None => None
            Some(field) =>
              match field.as_null() {
                Some(_) => None
                None =>
                  match json_i64_value(field) {
                    Some(parsed) => Some(parsed)
                    None => return Err("daily_cost_fen 必须是整数分或 null")
                  }
              }
          }
          Ok({ discount_bps: discount, tax_mode, upfront_bps: upfront, daily_cost_fen: daily })
        }
      }
  }
}

fn file_name_for(deal : Deal) -> String {
  let raw = deal.header.project + "-" + deal.header.version + ".md"
  let mut out = ""
  for ch in raw {
    if ch == '/' || ch == '\\' || ch == ':' || ch == '*' || ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|' {
      out = out + "-"
    } else {
      out = out + ch.to_string()
    }
  }
  out
}

fn samples_json() -> String {
  let rows : Array[String] = []
  for sample in builtin_samples() {
    rows.push("{" + j_join([
      "\"id\":" + j_string(sample.id),
      "\"title\":" + j_string(sample.title),
      "\"v1\":" + j_string(sample.v1),
      "\"v2\":" + j_string(sample.v2),
    ]) + "}")
  }
  "{" + j_join(["\"ok\":true", "\"samples\":[" + j_join(rows) + "]"]) + "}"
}

fn evaluate_json(source : String, scenario : Scenario) -> String {
  let result = evaluate_source(source, scenario)
  match (result.deal, result.ledger) {
    (Some(deal), Some(ledger)) =>
      "{" + j_join([
        "\"ok\":true",
        "\"diagnostics\":" + diagnostics_json(result.diagnostics),
        "\"deal\":" + deal_json(deal),
        "\"ledger\":" + ledger_json(ledger, result.lines),
        "\"texts\":" + texts_json(ledger),
      ]) + "}"
    _ =>
      "{" + j_join([
        "\"ok\":false",
        "\"diagnostics\":" + diagnostics_json(result.diagnostics),
        "\"deal\":null",
        "\"ledger\":null",
        "\"texts\":null",
      ]) + "}"
  }
}

///|
pub fn dispatch_json(request : String) -> String {
  match parse_root(request) {
    None => invalid_request("请求不是合法 JSON")
    Some(root) =>
      match json_text(root, "op") {
        None => invalid_request("缺少 op")
        Some("samples") => samples_json()
        Some(op) =>
          match read_scenario(root) {
            Err(message) => invalid_request(message)
            Ok(scenario) =>
              match op {
                "evaluate" =>
                  match json_text(root, "source") {
                    Some(source) => evaluate_json(source, scenario)
                    None => invalid_request("evaluate 缺少 source")
                  }
                "apply" =>
                  match json_text(root, "source") {
                    None => invalid_request("apply 缺少 source")
                    Some(source) => {
                      let (rendered, diagnostics) = apply_scenario_source(source, scenario)
                      match rendered {
                        Some(text) => "{" + j_join(["\"ok\":true", "\"diagnostics\":" + diagnostics_json(diagnostics), "\"source\":" + j_string(text)]) + "}"
                        None => "{" + j_join(["\"ok\":false", "\"diagnostics\":" + diagnostics_json(diagnostics), "\"source\":null"]) + "}"
                      }
                    }
                  }
                "export" =>
                  match json_text(root, "source") {
                    None => invalid_request("export 缺少 source")
                    Some(source) => {
                      let (markdown, diagnostics) = export_markdown(source, scenario)
                      match markdown {
                        None => "{" + j_join(["\"ok\":false", "\"diagnostics\":" + diagnostics_json(diagnostics), "\"markdown\":null", "\"filename\":null"]) + "}"
                        Some(text) => {
                          let result = evaluate_source(source, scenario)
                          let filename = match result.deal {
                            Some(deal) => file_name_for(deal)
                            None => "报价单.md"
                          }
                          "{" + j_join([
                            "\"ok\":true",
                            "\"diagnostics\":" + diagnostics_json(diagnostics),
                            "\"markdown\":" + j_string(text),
                            "\"filename\":" + j_string(filename),
                          ]) + "}"
                        }
                      }
                    }
                  }
                "diff" =>
                  match (json_text(root, "left"), json_text(root, "right")) {
                    (Some(left), Some(right)) => {
                      let outcome = diff_sources(left, right)
                      let deltas = match (outcome.quote_delta_fen, outcome.profit_delta_fen, outcome.margin_delta_bps, outcome.gap_delta_fen) {
                        (Some(quote), Some(profit), Some(margin), Some(gap)) => [
                          "\"quote_delta_fen\":" + quote.to_string(),
                          "\"profit_delta_fen\":" + profit.to_string(),
                          "\"margin_delta_bps\":" + margin.to_string(),
                          "\"gap_delta_fen\":" + gap.to_string(),
                        ]
                        _ => ["\"quote_delta_fen\":null", "\"profit_delta_fen\":null", "\"margin_delta_bps\":null", "\"gap_delta_fen\":null"]
                      }
                      let changes : Array[String] = []
                      for change in outcome.changes {
                        changes.push("{" + j_join([
                          "\"group\":" + j_string(change.group),
                          "\"kind\":" + j_string(change_name(change.kind)),
                          "\"label\":" + j_string(change.label),
                          "\"before\":" + j_string(change.before),
                          "\"after\":" + j_string(change.after),
                        ]) + "}")
                      }
                      let fields = [
                        "\"ok\":" + (if outcome.left_ok && outcome.right_ok { "true" } else { "false" }),
                        "\"left_ok\":" + (if outcome.left_ok { "true" } else { "false" }),
                        "\"right_ok\":" + (if outcome.right_ok { "true" } else { "false" }),
                        "\"left_diagnostics\":" + diagnostics_json(outcome.left_diagnostics),
                        "\"right_diagnostics\":" + diagnostics_json(outcome.right_diagnostics),
                        "\"changes\":[" + j_join(changes) + "]",
                      ]
                      for field in deltas {
                        fields.push(field)
                      }
                      "{" + j_join(fields) + "}"
                    }
                    _ => invalid_request("diff 需要 left 和 right")
                  }
                _ => invalid_request("不认识的 op")
              }
          }
      }
  }
}
