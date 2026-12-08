///|
pub struct LineView {
  name : String
  days : Int32
  price_fen : Int64
  labor_fen : Int64
  outsource_fen : Int64
  profit_fen : Int64
  share_bps : Int32
}

///|
pub struct Evaluation {
  diagnostics : Array[Diagnostic]
  deal : Deal?
  ledger : Ledger?
  lines : Array[LineView]
}

fn failed(diagnostics : Array[Diagnostic]) -> Evaluation {
  { diagnostics, deal: None, ledger: None, lines: [] }
}

fn has_error(diagnostics : Array[Diagnostic]) -> Bool {
  let mut found = false
  for item in diagnostics {
    if item.severity is Error {
      found = true
    }
  }
  found
}

fn note(
  code : String,
  severity : Severity,
  message : String,
  suggestion : String,
) -> Diagnostic {
  { code, severity, line: 1, column: 1, message, suggestion }
}

fn fen_big(value : Int64) -> @bigint.BigInt {
  @bigint.BigInt::from_uint64(value.reinterpret_as_uint64())
}

/// 按权重做向下取整后的最大余数分配。各项非负，总和等于 total。
fn allocate_by_weight(total : Int64, weights : Array[Int64]) -> Array[Int64] {
  let count = weights.length()
  if count == 0 {
    []
  } else if total == 0L {
    let zeros : Array[Int64] = []
    for i = 0; i < count; i = i + 1 {
      zeros.push(0L)
    }
    zeros
  } else {
    let mut weight_sum = 0L
    for weight in weights {
      weight_sum = weight_sum + weight
    }
    if weight_sum == 0L {
      let each = total / count.to_int64()
      let mut extra = total % count.to_int64()
      let result : Array[Int64] = []
      for i = 0; i < count; i = i + 1 {
        if extra > 0L {
          result.push(each + 1L)
          extra = extra - 1L
        } else {
          result.push(each)
        }
      }
      result
    } else {
      let base : Array[Int64] = []
      let remainders : Array[Int64] = []
      let mut assigned = 0L
      let scale = fen_big(weight_sum)
      for weight in weights {
        let product = fen_big(total).mul(fen_big(weight))
        let part = product.div(scale).to_int64()
        base.push(part)
        remainders.push(product.mod(scale).to_int64())
        assigned = assigned + part
      }
      let mut leftover = total - assigned
      while leftover > 0L {
        let mut best = 0
        for i = 1; i < count; i = i + 1 {
          if remainders[i] > remainders[best] {
            best = i
          }
        }
        base[best] = base[best] + 1L
        remainders[best] = -1L
        leftover = leftover - 1L
      }
      base
    }
  }
}

fn capped_sum(values : Array[Int64]) -> Int64? {
  let mut total = 0L
  for value in values {
    if value < 0L || value > MAX_FEN || total > MAX_FEN - value {
      return None
    }
    total = total + value
  }
  Some(total)
}

fn fit_i32(value : Int64) -> Int32? {
  if value > 2147483647L || value < -2147483648L {
    None
  } else {
    Some(value.to_int())
  }
}

fn contract_base(list_fen : Int64, adjustment : Adjustment) -> Result[Int64, Diagnostic] {
  match adjustment {
    Adjustment::None => Ok(list_fen)
    Adjustment::Percent(rate) => Ok(mul_div_round(list_fen, rate.to_int64(), BPS_TOTAL.to_int64()))
    Adjustment::FixedFen(amount) =>
      if amount > list_fen {
        Err(note(
          "ADJUSTMENT_EXCEEDS_QUOTE",
          Error,
          "固定减免大于交付物报价合计",
          "把固定减免调到不超过报价合计，或改用折扣",
        ))
      } else {
        Ok(list_fen - amount)
      }
  }
}

fn rescale_payments(payments : Array[Payment], upfront_bps : Int32) -> Array[Payment] {
  if payments.length() < 2 {
    payments
  } else {
    let rest = (BPS_TOTAL - upfront_bps).to_int64()
    let weights : Array[Int64] = []
    for i = 1; i < payments.length(); i = i + 1 {
      weights.push(payments[i].ratio_bps.to_int64())
    }
    let parts = allocate_by_weight(rest, weights)
    let result : Array[Payment] = []
    let first = payments[0]
    result.push({
      name: first.name,
      ratio_bps: upfront_bps,
      day: first.day,
      line: first.line,
    })
    for i = 1; i < payments.length(); i = i + 1 {
      let item = payments[i]
      result.push({
        name: item.name,
        ratio_bps: parts[i - 1].to_int(),
        day: item.day,
        line: item.line,
      })
    }
    result
  }
}

priv struct RawEvent {
  day : Int32
  label : String
  kind : CashKind
  amount_fen : Int64
}

fn kind_rank(kind : CashKind) -> Int32 {
  match kind {
    Receipt => 0
    Outsource => 1
    Tax => 2
  }
}

fn earlier(left : RawEvent, right : RawEvent) -> Bool {
  left.day < right.day || (left.day == right.day && kind_rank(left.kind) < kind_rank(right.kind))
}

fn sort_events(events : Array[RawEvent]) -> Array[RawEvent] {
  let ordered : Array[RawEvent] = []
  for event in events {
    let mut index = ordered.length()
    for i = 0; i < ordered.length(); i = i + 1 {
      if earlier(event, ordered[i]) && index == ordered.length() {
        index = i
      }
    }
    ordered.push(event)
    let mut cursor = ordered.length() - 1
    while cursor > index {
      let next = ordered[cursor]
      ordered[cursor] = ordered[cursor - 1]
      ordered[cursor - 1] = next
      cursor = cursor - 1
    }
  }
  ordered
}

fn push_event(events : Array[RawEvent], day : Int32, label : String, kind : CashKind, amount : Int64) -> Unit {
  if amount > 0L {
    events.push({ day, label, kind, amount_fen: amount })
  }
}

fn cash_events(deal : Deal, quote_fen : Int64, tax_fen : Int64, outsource_fen : Int64) -> Array[CashEvent] {
  let ratios : Array[Int32] = []
  for payment in deal.payments {
    ratios.push(payment.ratio_bps)
  }
  let receipts = split_by_bps(quote_fen, ratios)
  let taxes = split_by_bps(tax_fen, ratios)
  let raw : Array[RawEvent] = []
  for i = 0; i < deal.payments.length(); i = i + 1 {
    let payment = deal.payments[i]
    push_event(raw, payment.day, payment.name, Receipt, receipts[i])
    push_event(raw, payment.day, "税费预提·" + payment.name, Tax, taxes[i])
  }
  if deal.payouts.length() == 0 && outsource_fen > 0L {
    push_event(raw, 0, "外包成本（未安排支出，按第 0 天垫付）", Outsource, outsource_fen)
  } else {
    for payout in deal.payouts {
      push_event(raw, payout.day, payout.name, Outsource, payout.amount_fen)
    }
  }
  let ordered = sort_events(raw)
  let result : Array[CashEvent] = []
  let mut balance = 0L
  for event in ordered {
    balance = match event.kind {
      Receipt => balance + event.amount_fen
      Outsource | Tax => balance - event.amount_fen
    }
    result.push({
      day: event.day,
      label: event.label,
      kind: event.kind,
      amount_fen: event.amount_fen,
      balance_fen: balance,
    })
  }
  result
}

fn minimum_balance(events : Array[CashEvent]) -> Int64 {
  let mut lowest = 0L
  for event in events {
    if event.balance_fen < lowest {
      lowest = event.balance_fen
    }
  }
  lowest
}

fn add_amount(total : Int64, amount : Int64) -> Int64 {
  if amount < 0L {
    -999999999999L
  } else if total < 0L {
    total
  } else {
    total + amount
  }
}

///|
pub fn sum_receipts(events : Array[CashEvent]) -> Int64 {
  let mut total = 0L
  for event in events {
    if event.kind is Receipt {
      total = add_amount(total, event.amount_fen)
    }
  }
  total
}

///|
pub fn sum_taxes(events : Array[CashEvent]) -> Int64 {
  let mut total = 0L
  for event in events {
    if event.kind is Tax {
      total = add_amount(total, event.amount_fen)
    }
  }
  total
}

///|
pub fn sum_outsources(events : Array[CashEvent]) -> Int64 {
  let mut total = 0L
  for event in events {
    if event.kind is Outsource {
      total = add_amount(total, event.amount_fen)
    }
  }
  total
}

///|
pub fn Scenario::trial(discount_bps : Int32, upfront_bps : Int32?, daily_cost_fen : Int64?) -> Scenario {
  { discount_bps, tax_mode: None, upfront_bps, daily_cost_fen }
}

fn build_risks(
  deal : Deal,
  margin_bps : Int32,
  target_bps : Int32,
  quote_fen : Int64,
  max_gap_fen : Int64,
  first_ratio_bps : Int32,
  untaxed_fen : Int64,
) -> Array[Risk] {
  let risks : Array[Risk] = []
  if untaxed_fen == 0L {
    risks.push({
      code: "ZERO_REVENUE",
      severity: Warning,
      message: "未税收入为 0，毛利率按 0 计",
    })
  } else if margin_bps < 0 {
    risks.push({
      code: "NEGATIVE_MARGIN",
      severity: Warning,
      message: "预计净利润为负，真实毛利率 " + format_bps(margin_bps),
    })
  } else if margin_bps < target_bps {
    risks.push({
      code: "MARGIN_BELOW_TARGET",
      severity: Warning,
      message: "真实毛利率 " + format_bps(margin_bps) + "，低于目标 " + format_bps(target_bps),
    })
  }
  if quote_fen > 0L && max_gap_fen * 5L > quote_fen {
    risks.push({
      code: "CASH_GAP",
      severity: Warning,
      message: "最大垫资缺口 " + format_yuan(max_gap_fen) + "，超过含税总价的 20%",
    })
  }
  if first_ratio_bps < 3000 {
    risks.push({
      code: "LOW_UPFRONT",
      severity: Warning,
      message: "首付款比例 " + format_bps(first_ratio_bps) + "，低于 30%",
    })
  }
  for item in deal.deliverables {
    if item.days > 30 {
      risks.push({
        code: "DURATION_HEAVY",
        severity: Warning,
        message: item.name + "工期 " + item.days.to_string() + " 天，超过 30 天",
      })
    }
  }
  risks
}

fn build_lines(
  deal : Deal,
  untaxed_fen : Int64,
  daily_cost_fen : Int64,
) -> Array[LineView] {
  let weights : Array[Int64] = []
  for item in deal.deliverables {
    weights.push(item.price_fen)
  }
  let untaxed = allocate_by_weight(untaxed_fen, weights)
  let shares = allocate_by_weight(BPS_TOTAL.to_int64(), weights)
  let lines : Array[LineView] = []
  for i = 0; i < deal.deliverables.length(); i = i + 1 {
    let item = deal.deliverables[i]
    let labor = item.days.to_int64() * daily_cost_fen
    lines.push({
      name: item.name,
      days: item.days,
      price_fen: item.price_fen,
      labor_fen: labor,
      outsource_fen: item.outsource_fen,
      profit_fen: untaxed[i] - labor - item.outsource_fen,
      share_bps: shares[i].to_int(),
    })
  }
  lines
}

///|
pub fn evaluate_source(source : String, scenario : Scenario) -> Evaluation {
  let (parsed, diagnostics) = parse_deal(source)
  if has_error(diagnostics) {
    failed(diagnostics)
  } else {
    match parsed {
      None => failed(diagnostics)
      Some(deal) => evaluate_deal(deal, scenario, diagnostics)
    }
  }
}

fn evaluate_deal(deal : Deal, scenario : Scenario, diagnostics : Array[Diagnostic]) -> Evaluation {
  if scenario.discount_bps < 8000 || scenario.discount_bps > 10500 {
    diagnostics.push(note(
      "SCENARIO_DISCOUNT_INVALID",
      Error,
      "整单折扣推演只接受 80% 到 105%",
      "把折扣调回 80% 至 105%",
    ))
  }
  match scenario.upfront_bps {
    Some(upfront) =>
      if upfront < 1000 || upfront > 6000 {
        diagnostics.push(note(
          "SCENARIO_UPFRONT_INVALID",
          Error,
          "预付款推演只接受 10% 到 60%",
          "把预付款比例调回 10% 至 60%",
        ))
      } else if deal.payments.length() < 2 {
        diagnostics.push(note(
          "UPFRONT_UNCHANGED",
          Warning,
          "只有一个付款节点，预付款比例保持 100%",
          "增加后续付款节点后才能下调首付款",
        ))
      }
    None => ()
  }
  let mut daily_cost = deal.header.daily_cost_fen
  match scenario.daily_cost_fen {
    Some(cost) =>
      if cost < 0L || cost > MAX_FEN {
        diagnostics.push(note(
          "SCENARIO_DAILY_COST_INVALID",
          Error,
          "自有日成本必须在 0 到 1 亿元之间",
          "填写不超过 1 亿元的自有日成本",
        ))
      } else {
        daily_cost = cost
      }
    None => ()
  }
  if has_error(diagnostics) {
    return failed(diagnostics)
  }
  let prices : Array[Int64] = []
  let outs : Array[Int64] = []
  let mut total_days = 0
  for item in deal.deliverables {
    prices.push(item.price_fen)
    outs.push(item.outsource_fen)
    total_days = total_days + item.days
  }
  match (capped_sum(prices), capped_sum(outs)) {
    (None, _) | (_, None) => {
      diagnostics.push(note("AMOUNT_OVERFLOW", Error, "报价或外包合计超过 1 亿元", "拆小金额或减少条目"))
      return failed(diagnostics)
    }
    (Some(list_fen), Some(outsource_fen)) => {
      match contract_base(list_fen, deal.header.adjustment) {
        Err(item) => {
          diagnostics.push(item)
          failed(diagnostics)
        }
        Ok(base_fen) => {
          let adjusted = mul_div_round(base_fen, scenario.discount_bps.to_int64(), BPS_TOTAL.to_int64())
          if adjusted > MAX_FEN {
            diagnostics.push(note("AMOUNT_OVERFLOW", Error, "折扣或加成后的交易额超过 1 亿元", "降低报价或折扣"))
            return failed(diagnostics)
          }
          let mode = match scenario.tax_mode {
            Some(chosen) => chosen
            None => deal.header.tax_mode
          }
          let rate = deal.header.tax_bps
          let (quote_fen, untaxed_fen, tax_fen) = match mode {
            Inclusive => {
              let untaxed = mul_div_round(adjusted, BPS_TOTAL.to_int64(), (BPS_TOTAL + rate).to_int64())
              (adjusted, untaxed, adjusted - untaxed)
            }
            Exclusive => {
              let tax = mul_div_round(adjusted, rate.to_int64(), BPS_TOTAL.to_int64())
              let quote = adjusted + tax
              if quote > MAX_FEN {
                diagnostics.push(note("AMOUNT_OVERFLOW", Error, "未税金额加税费后超过 1 亿元", "降低报价或税率"))
                return failed(diagnostics)
              }
              (quote, adjusted, tax)
            }
          }
          if daily_cost != 0L && total_days.to_int64() > @int64.MAX_VALUE / daily_cost {
            diagnostics.push(note("LABOR_COST_OVERFLOW", Error, "自有人工成本超出可表示范围", "降低日成本或工期"))
            return failed(diagnostics)
          }
          let labor_fen = total_days.to_int64() * daily_cost
          if labor_fen > MAX_FEN {
            diagnostics.push(note("LABOR_COST_OVERFLOW", Error, "自有人工成本合计超过 1 亿元", "降低日成本或工期"))
            return failed(diagnostics)
          }
          let profit_fen = untaxed_fen - labor_fen - outsource_fen
          let margin_bps = if untaxed_fen == 0L {
            diagnostics.push(note("ZERO_REVENUE", Warning, "未税收入为 0，毛利率按 0 计", "检查单价、折扣和固定减免"))
            0
          } else {
            match fit_i32(mul_div_round(profit_fen, BPS_TOTAL.to_int64(), untaxed_fen)) {
              None => {
                diagnostics.push(note("MARGIN_OVERFLOW", Error, "毛利率超出可显示范围", "检查报价和成本是否异常"))
                return failed(diagnostics)
              }
              Some(value) => value
            }
          }
          let mut payments = deal.payments
          match scenario.upfront_bps {
            Some(upfront) =>
              if upfront >= 1000 && upfront <= 6000 && payments.length() >= 2 {
                payments = rescale_payments(payments, upfront)
              }
            None => ()
          }
          let mut deliverables = deal.deliverables
          let adjustment_active = match deal.header.adjustment {
            Adjustment::None => false
            _ => true
          }
          if adjustment_active || scenario.discount_bps != BPS_TOTAL {
            let rebated = allocate_by_weight(adjusted, prices)
            let next : Array[Deliverable] = []
            for i = 0; i < deal.deliverables.length(); i = i + 1 {
              let item = deal.deliverables[i]
              next.push({
                name: item.name,
                days: item.days,
                price_fen: rebated[i],
                outsource_fen: item.outsource_fen,
                line: item.line,
              })
            }
            deliverables = next
          }
          let adjustment = Adjustment::None
          let effective : Deal = {
            header: {
              project: deal.header.project,
              client: deal.header.client,
              version: deal.header.version,
              currency: deal.header.currency,
              tax_bps: deal.header.tax_bps,
              tax_mode: mode,
              target_margin_bps: deal.header.target_margin_bps,
              daily_cost_fen: daily_cost,
              adjustment,
            },
            deliverables,
            payments,
            payouts: deal.payouts,
          }
          let events = cash_events(effective, quote_fen, tax_fen, outsource_fen)
          let lowest = minimum_balance(events)
          let max_gap_fen = if lowest < 0L { -lowest } else { 0L }
          let terminal = if events.length() == 0 { 0L } else { events[events.length() - 1].balance_fen }
          let first_ratio = if payments.length() == 0 { 0 } else { payments[0].ratio_bps }
          let risks = build_risks(effective, margin_bps, deal.header.target_margin_bps, quote_fen, max_gap_fen, first_ratio, untaxed_fen)
          let lines = build_lines(effective, untaxed_fen, daily_cost)
          let effective_daily = if total_days == 0 {
            0L
          } else {
            div_round(untaxed_fen, total_days.to_int64())
          }
          {
            diagnostics,
            deal: Some(effective),
            lines,
            ledger: Some({
              quote_fen,
              untaxed_fen,
              tax_fen,
              labor_fen,
              outsource_fen,
              total_cost_fen: labor_fen + outsource_fen,
              profit_fen,
              margin_bps,
              target_margin_bps: deal.header.target_margin_bps,
              total_days,
              effective_daily_fen: effective_daily,
              max_gap_fen,
              terminal_cash_fen: terminal,
              events,
              risks,
            }),
          }
        }
      }
    }
  }
}

///|
pub fn evaluate(source : String, scenario : Scenario) -> EngineResult {
  let result = evaluate_source(source, scenario)
  { diagnostics: result.diagnostics, deal: result.deal, ledger: result.ledger }
}
