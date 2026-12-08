///|
pub struct DiffOutcome {
  left_ok : Bool
  right_ok : Bool
  left_diagnostics : Array[Diagnostic]
  right_diagnostics : Array[Diagnostic]
  changes : Array[Change]
  quote_delta_fen : Int64?
  profit_delta_fen : Int64?
  margin_delta_bps : Int32?
  gap_delta_fen : Int64?
}

fn push_change(changes : Array[Change], group : String, label : String, before : String, after : String) -> Unit {
  if before != after {
    changes.push({ group, kind: Changed, label, before, after })
  }
}

fn tax_text(mode : TaxMode, rate : Int32) -> String {
  let word = match mode {
    Inclusive => "含税"
    Exclusive => "未税"
  }
  format_bps(rate) + " " + word
}

fn adjustment_text(adjustment : Adjustment) -> String {
  match adjustment {
    Adjustment::None => "无"
    Adjustment::Percent(rate) => "折扣 " + format_bps(rate)
    Adjustment::FixedFen(amount) => "固定减免 " + format_yuan(amount)
  }
}

fn deliverable_text(item : Deliverable) -> String {
  item.days.to_string() + "天，报价 " + format_yuan(item.price_fen) + "，外包 " + format_yuan(item.outsource_fen)
}

fn payment_text(item : Payment) -> String {
  format_bps(item.ratio_bps) + "，第 " + item.day.to_string() + " 天"
}

fn payout_text(item : Payout) -> String {
  format_yuan(item.amount_fen) + "，第 " + item.day.to_string() + " 天"
}

fn[T] take_match(items : Array[T], used : Array[Bool], name_of : (T) -> String, name : String) -> Int32 {
  let mut found = -1
  for i = 0; i < items.length(); i = i + 1 {
    if !used[i] && name_of(items[i]) == name && found < 0 {
      found = i
    }
  }
  if found >= 0 {
    used[found] = true
  }
  found
}

fn compare_deals(left : Deal, right : Deal) -> Array[Change] {
  let changes : Array[Change] = []
  let group = "基础条款"
  push_change(changes, group, "项目", left.header.project, right.header.project)
  push_change(changes, group, "客户", left.header.client, right.header.client)
  push_change(changes, group, "版本", left.header.version, right.header.version)
  push_change(changes, group, "币种", left.header.currency, right.header.currency)
  push_change(changes, group, "税率", tax_text(left.header.tax_mode, left.header.tax_bps), tax_text(right.header.tax_mode, right.header.tax_bps))
  push_change(changes, group, "目标毛利率", format_bps(left.header.target_margin_bps), format_bps(right.header.target_margin_bps))
  push_change(changes, group, "自有日成本", format_yuan(left.header.daily_cost_fen), format_yuan(right.header.daily_cost_fen))
  push_change(changes, group, "价格调整", adjustment_text(left.header.adjustment), adjustment_text(right.header.adjustment))
  let right_used : Array[Bool] = []
  for i = 0; i < right.deliverables.length(); i = i + 1 {
    right_used.push(false)
  }
  for item in left.deliverables {
    let index = take_match(right.deliverables, right_used, fn(value) { value.name }, item.name)
    if index < 0 {
      changes.push({ group: "交付物", kind: Removed, label: item.name, before: deliverable_text(item), after: "" })
    } else {
      push_change(changes, "交付物", item.name, deliverable_text(item), deliverable_text(right.deliverables[index]))
    }
  }
  for i = 0; i < right.deliverables.length(); i = i + 1 {
    if !right_used[i] {
      let item = right.deliverables[i]
      changes.push({ group: "交付物", kind: Added, label: item.name, before: "", after: deliverable_text(item) })
    }
  }
  let payment_used : Array[Bool] = []
  for i = 0; i < right.payments.length(); i = i + 1 {
    payment_used.push(false)
  }
  for item in left.payments {
    let index = take_match(right.payments, payment_used, fn(value) { value.name }, item.name)
    if index < 0 {
      changes.push({ group: "付款节奏", kind: Removed, label: item.name, before: payment_text(item), after: "" })
    } else {
      push_change(changes, "付款节奏", item.name, payment_text(item), payment_text(right.payments[index]))
    }
  }
  for i = 0; i < right.payments.length(); i = i + 1 {
    if !payment_used[i] {
      let item = right.payments[i]
      changes.push({ group: "付款节奏", kind: Added, label: item.name, before: "", after: payment_text(item) })
    }
  }
  let payout_used : Array[Bool] = []
  for i = 0; i < right.payouts.length(); i = i + 1 {
    payout_used.push(false)
  }
  for item in left.payouts {
    let index = take_match(right.payouts, payout_used, fn(value) { value.name }, item.name)
    if index < 0 {
      changes.push({ group: "外部支出", kind: Removed, label: item.name, before: payout_text(item), after: "" })
    } else {
      push_change(changes, "外部支出", item.name, payout_text(item), payout_text(right.payouts[index]))
    }
  }
  for i = 0; i < right.payouts.length(); i = i + 1 {
    if !payout_used[i] {
      let item = right.payouts[i]
      changes.push({ group: "外部支出", kind: Added, label: item.name, before: "", after: payout_text(item) })
    }
  }
  changes
}

///|
pub fn diff_sources(left : String, right : String) -> DiffOutcome {
  let left_result = evaluate_source(left, Scenario::identity())
  let right_result = evaluate_source(right, Scenario::identity())
  let (left_parsed, _) = parse_deal(left)
  let (right_parsed, _) = parse_deal(right)
  match (left_result.deal, left_result.ledger, right_result.deal, right_result.ledger) {
    (Some(_), Some(left_ledger), Some(_), Some(right_ledger)) =>
      match (left_parsed, right_parsed) {
        (Some(left_deal), Some(right_deal)) => {
      left_ok: true,
      right_ok: true,
      left_diagnostics: left_result.diagnostics,
      right_diagnostics: right_result.diagnostics,
      changes: compare_deals(left_deal, right_deal),
      quote_delta_fen: Some(right_ledger.quote_fen - left_ledger.quote_fen),
      profit_delta_fen: Some(right_ledger.profit_fen - left_ledger.profit_fen),
      margin_delta_bps: Some(right_ledger.margin_bps - left_ledger.margin_bps),
      gap_delta_fen: Some(right_ledger.max_gap_fen - left_ledger.max_gap_fen),
        }
        _ => {
          left_ok: false,
          right_ok: false,
          left_diagnostics: left_result.diagnostics,
          right_diagnostics: right_result.diagnostics,
          changes: [],
          quote_delta_fen: None,
          profit_delta_fen: None,
          margin_delta_bps: None,
          gap_delta_fen: None,
        }
      }
    _ => {
      left_ok: left_result.ledger is Some(_),
      right_ok: right_result.ledger is Some(_),
      left_diagnostics: left_result.diagnostics,
      right_diagnostics: right_result.diagnostics,
      changes: [],
      quote_delta_fen: None,
      profit_delta_fen: None,
      margin_delta_bps: None,
      gap_delta_fen: None,
    }
  }
}
