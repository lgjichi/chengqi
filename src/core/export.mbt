fn quote_text(value : String) -> String {
  let mut escaped = ""
  for ch in value {
    if ch == '\\' || ch == '"' {
      escaped = escaped + "\\"
    }
    escaped = escaped + ch.to_string()
  }
  "\"" + escaped + "\""
}

fn yuan_token(value : Int64) -> String {
  let amount = if value < 0L { 0L } else { value }
  let yuan = amount / 100L
  let cents = amount % 100L
  if cents == 0L {
    yuan.to_string()
  } else if cents < 10L {
    yuan.to_string() + ".0" + cents.to_string()
  } else if cents % 10L == 0L {
    yuan.to_string() + "." + (cents / 10L).to_string()
  } else {
    yuan.to_string() + "." + cents.to_string()
  }
}

fn mode_word(mode : TaxMode) -> String {
  match mode {
    Inclusive => "含税"
    Exclusive => "未税"
  }
}

fn one_line(value : String) -> String {
  let mut text = ""
  for ch in value {
    if ch == '\n' || ch == '\r' {
      text = text + " "
    } else {
      text = text + ch.to_string()
    }
  }
  text
}

fn table_cell(value : String) -> String {
  let mut text = ""
  for ch in value {
    if ch == '\\' {
      text = text + "\\\\"
    } else if ch == '|' {
      text = text + "\\|"
    } else if ch == '\n' || ch == '\r' {
      text = text + " "
    } else {
      text = text + ch.to_string()
    }
  }
  text
}

///|
pub fn render_deal(deal : Deal) -> String {
  let mut text = "项目 " + quote_text(deal.header.project) + "\n"
  text = text + "客户 " + quote_text(deal.header.client) + "\n"
  text = text + "版本 " + quote_text(deal.header.version) + "\n"
  text = text + "币种 " + deal.header.currency + "\n"
  text = text + "税率 " + format_bps(deal.header.tax_bps) + " " + mode_word(deal.header.tax_mode) + "\n"
  text = text + "目标毛利率 " + format_bps(deal.header.target_margin_bps) + "\n"
  text = text + "自有日成本 " + yuan_token(deal.header.daily_cost_fen) + "\n"
  match deal.header.adjustment {
    Adjustment::None => ()
    Adjustment::Percent(rate) => text = text + "折扣 " + format_bps(rate) + "\n"
    Adjustment::FixedFen(amount) => text = text + "固定减免 " + yuan_token(amount) + "\n"
  }
  text = text + "\n"
  for item in deal.deliverables {
    text = text + "交付物 " + quote_text(item.name) + " 工期 " + item.days.to_string() + "天 单价 " + yuan_token(item.price_fen) + " 外包 " + yuan_token(item.outsource_fen) + "\n"
  }
  text = text + "\n"
  for item in deal.payments {
    text = text + "付款 " + quote_text(item.name) + " 比例 " + format_bps(item.ratio_bps) + " 第 " + item.day.to_string() + "天\n"
  }
  if deal.payouts.length() > 0 {
    text = text + "\n"
  }
  for item in deal.payouts {
    text = text + "支出 " + quote_text(item.name) + " 金额 " + yuan_token(item.amount_fen) + " 第 " + item.day.to_string() + "天\n"
  }
  text
}

///|
pub fn apply_scenario_source(source : String, scenario : Scenario) -> (String?, Array[Diagnostic]) {
  let result = evaluate_source(source, scenario)
  match result.deal {
    None => (None, result.diagnostics)
    Some(deal) => (Some(render_deal(deal)), result.diagnostics)
  }
}

fn receipt_of(deal : Deal, ledger : Ledger, index : Int32) -> Int64 {
  let ratios : Array[Int32] = []
  for payment in deal.payments {
    ratios.push(payment.ratio_bps)
  }
  split_by_bps(ledger.quote_fen, ratios)[index]
}

///|
pub fn client_markdown(deal : Deal, ledger : Ledger) -> String {
  let mut text = "# " + one_line(deal.header.project) + "\n\n"
  text = text + "客户：" + one_line(deal.header.client) + "\n\n"
  text = text + "版本：" + one_line(deal.header.version) + "\n\n"
  text = text + "币种：" + deal.header.currency + "\n\n"
  text = text + "计价：" + mode_word(deal.header.tax_mode) + "，税率 " + format_bps(deal.header.tax_bps) + "\n\n"
  text = text + "## 交付内容\n\n"
  text = text + "| 交付物 | 工期 | 报价 |\n| --- | ---: | ---: |\n"
  let weights : Array[Int64] = []
  for item in deal.deliverables {
    weights.push(item.price_fen)
  }
  let quotes = allocate_by_weight(ledger.quote_fen, weights)
  for i = 0; i < deal.deliverables.length(); i = i + 1 {
    let item = deal.deliverables[i]
    text = text + "| " + table_cell(item.name) + " | " + item.days.to_string() + "天 | " + format_yuan(quotes[i]) + " |\n"
  }
  text = text + "\n## 付款节点\n\n"
  text = text + "| 节点 | 时间 | 比例 | 含税金额 |\n| --- | ---: | ---: | ---: |\n"
  for i = 0; i < deal.payments.length(); i = i + 1 {
    let item = deal.payments[i]
    text = text + "| " + table_cell(item.name) + " | 第 " + item.day.to_string() + " 天 | " + format_bps(item.ratio_bps) + " | " + format_yuan(receipt_of(deal, ledger, i)) + " |\n"
  }
  text = text + "\n## 合计\n\n"
  text = text + "未税金额：" + format_yuan(ledger.untaxed_fen) + "\n\n"
  text = text + "税额：" + format_yuan(ledger.tax_fen) + "\n\n"
  text = text + "含税总价：" + format_yuan(ledger.quote_fen) + "\n\n"
  text = text + "人民币（大写）：" + chinese_amount(ledger.quote_fen) + "\n"
  text
}

///|
pub fn export_markdown(source : String, scenario : Scenario) -> (String?, Array[Diagnostic]) {
  let result = evaluate_source(source, scenario)
  match (result.deal, result.ledger) {
    (Some(deal), Some(ledger)) => (Some(client_markdown(deal, ledger)), result.diagnostics)
    _ => (None, result.diagnostics)
  }
}
