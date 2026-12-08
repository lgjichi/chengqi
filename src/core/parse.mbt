struct Draft {
  mut project : String?
  mut client : String?
  mut version : String?
  mut currency : String
  mut tax_bps : Int32?
  mut tax_mode : TaxMode?
  mut target_margin_bps : Int32?
  mut daily_cost_fen : Int64?
  mut adjustment : Adjustment
  mut project_line : Int32
  mut client_line : Int32
  mut version_line : Int32
  mut currency_line : Int32
  mut tax_line : Int32
  mut margin_line : Int32
  mut daily_line : Int32
  mut adjustment_line : Int32
  deliverables : Array[Deliverable]
  payments : Array[Payment]
  payouts : Array[Payout]
  diagnostics : Array[Diagnostic]
}

fn Draft::new() -> Draft {
  {
    project: None,
    client: None,
    version: None,
    currency: "CNY",
    tax_bps: None,
    tax_mode: None,
    target_margin_bps: None,
    daily_cost_fen: None,
    adjustment: None,
    project_line: 0,
    client_line: 0,
    version_line: 0,
    currency_line: 0,
    tax_line: 0,
    margin_line: 0,
    daily_line: 0,
    adjustment_line: 0,
    deliverables: [],
    payments: [],
    payouts: [],
    diagnostics: [],
  }
}

fn diagnostic(
  code : String,
  severity : Severity,
  line : Int32,
  column : Int32,
  message : String,
  suggestion : String,
) -> Diagnostic {
  { code, severity, line, column, message, suggestion }
}

fn error(
  draft : Draft,
  code : String,
  line : Int32,
  column : Int32,
  message : String,
  suggestion : String,
) -> Unit {
  draft.diagnostics.push(
    diagnostic(code, Error, line, column, message, suggestion),
  )
}

fn warning(
  draft : Draft,
  code : String,
  line : Int32,
  column : Int32,
  message : String,
  suggestion : String,
) -> Unit {
  draft.diagnostics.push(
    diagnostic(code, Warning, line, column, message, suggestion),
  )
}

fn is_space(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\r'
}

fn at(text : String, index : Int32) -> Char {
  text.unsafe_get(index).unsafe_to_char()
}

fn skip_space(text : String, index : Int32) -> Int32 {
  let mut cursor = index
  while cursor < text.length() && is_space(at(text, cursor)) {
    cursor = cursor + 1
  }
  cursor
}

fn read_quoted(text : String, index : Int32) -> Result[(String, Int32), String] {
  if index >= text.length() || at(text, index) != '"' {
    Err("需要用双引号包裹文本")
  } else {
    let mut cursor = index + 1
    let mut value = ""
    let mut closed = false
    while cursor < text.length() {
      let ch = at(text, cursor)
      if ch == '"' {
        closed = true
        break
      } else if ch == '\\' && cursor + 1 < text.length() {
        value = value + at(text, cursor + 1).to_string()
        cursor = cursor + 2
      } else {
        value = value + ch.to_string()
        cursor = cursor + 1
      }
    }
    if closed {
      Ok((value, cursor + 1))
    } else {
      Err("引号没有闭合")
    }
  }
}

fn read_token(text : String, index : Int32) -> (String, Int32) {
  let mut cursor = index
  while cursor < text.length() && !is_space(at(text, cursor)) {
    cursor = cursor + 1
  }
  (text[index:cursor].to_owned(), cursor)
}

fn checked_bps(whole : Int32, fraction : Int32) -> Int32? {
  if whole < 0 || fraction < 0 || fraction > 99 || whole > (2147483647 - fraction) / 100 {
    None
  } else {
    Some(whole * 100 + fraction)
  }
}

fn is_ascii_digits(text : String) -> Bool {
  if text.length() == 0 {
    false
  } else {
    let mut ok = true
    for ch in text {
      if ch < '0' || ch > '9' {
        ok = false
      }
    }
    ok
  }
}

fn parse_percent_token(token : String) -> Int32? {
  if !token.has_suffix("%") {
    None
  } else {
    let body = token[:token.length() - 1].to_owned()
    match body.split_once(".") {
      None =>
        if !is_ascii_digits(body) {
          None
        } else {
          try {
            let whole = @string.parse_int(body)
            checked_bps(whole, 0)
          } catch {
            _ => None
          }
        }
      Some((whole_text, fraction_text)) =>
        if !is_ascii_digits(whole_text.to_owned()) || !is_ascii_digits(fraction_text.to_owned()) || fraction_text.length() > 2 {
          None
        } else {
          try {
            let whole = @string.parse_int(whole_text)
            let mut fraction = @string.parse_int(fraction_text)
            if fraction_text.length() == 1 {
              fraction = fraction * 10
            }
            checked_bps(whole, fraction)
          } catch {
            _ => None
          }
        }
    }
  }
}

fn parse_positive_days(token : String) -> Int32? {
  if !token.has_suffix("天") {
    None
  } else {
    let body = token[:token.length() - 1].to_owned()
    if !is_ascii_digits(body) {
      None
    } else {
      try {
        let value = @string.parse_int(body)
        if value > 0 && value <= MAX_DAY { Some(value) } else { None }
      } catch {
        _ => None
      }
    }
  }
}

fn parse_day_index(token : String) -> Int32? {
  if !token.has_suffix("天") {
    None
  } else {
    let body = token[:token.length() - 1].to_owned()
    if !is_ascii_digits(body) {
      None
    } else {
      try {
        let value = @string.parse_int(body)
        if value >= 0 && value <= MAX_DAY { Some(value) } else { None }
      } catch {
        _ => None
      }
    }
  }
}

fn read_ordinal_day(line : String, key : String, key_next : Int32) -> (Int32?, Int32) {
  if key == "第" {
    let day_at = skip_space(line, key_next)
    let (token, next) = read_token(line, day_at)
    (parse_day_index(token), next)
  } else if key.has_prefix("第") && key.has_suffix("天") {
    (parse_day_index(key[1:].to_owned()), key_next)
  } else {
    (None, key_next)
  }
}

fn add_fen(total : Int64, amount : Int64) -> Int64? {
  if amount < 0L || total > MAX_FEN - amount {
    None
  } else {
    Some(total + amount)
  }
}

fn parse_money_yuan(token : String) -> Int64? {
  if token == "" || token.has_prefix("-") || token.has_prefix("+") {
    None
  } else {
    match token.split_once(".") {
      None =>
        if !is_ascii_digits(token) {
          None
        } else {
          try {
            let yuan = @string.parse_int64(token)
            if yuan > MAX_FEN / 100L { None } else { Some(yuan * 100L) }
          } catch {
            _ => None
          }
        }
      Some((yuan_text, fraction_text)) =>
        if !is_ascii_digits(yuan_text.to_owned()) || !is_ascii_digits(fraction_text.to_owned()) || fraction_text.length() > 2 {
          None
        } else {
          try {
            let yuan = @string.parse_int64(yuan_text)
            let mut cents = @string.parse_int64(fraction_text)
            if fraction_text.length() == 1 {
              cents = cents * 10L
            }
            if yuan < 0L || cents < 0L || yuan > MAX_FEN / 100L {
              None
            } else {
              Some(yuan * 100L + cents)
            }
          } catch {
            _ => None
          }
        }
    }
  }
}

fn field_column(line : String, key : String) -> Int32 {
  match line.find(key) {
    Some(index) => index + 1
    None => 1
  }
}

fn duplicate_name(names : Array[String], name : String) -> Bool {
  let mut found = false
  for existing in names {
    if existing == name {
      found = true
    }
  }
  found
}

fn require_header(draft : Draft) -> Bool {
  let mut ok = true
  match draft.project {
    None => {
      error(draft, "MISSING_PROJECT", 1, 1, "缺少项目名称", "在首行写：项目 \"项目名称\"")
      ok = false
    }
    Some(_) => ()
  }
  match draft.client {
    None => {
      error(draft, "MISSING_CLIENT", 1, 1, "缺少客户名称", "补上一行：客户 \"客户名称\"")
      ok = false
    }
    Some(_) => ()
  }
  match draft.version {
    None => {
      error(draft, "MISSING_VERSION", 1, 1, "缺少版本名称", "补上一行：版本 \"V1 初版\"")
      ok = false
    }
    Some(_) => ()
  }
  match draft.tax_bps {
    None => {
      error(draft, "MISSING_TAX", 1, 1, "缺少税率与含税方式", "写：税率 6% 含税，或税率 6% 未税")
      ok = false
    }
    Some(_) => ()
  }
  match draft.target_margin_bps {
    None => {
      error(draft, "MISSING_TARGET_MARGIN", 1, 1, "缺少目标毛利率", "写：目标毛利率 45%")
      ok = false
    }
    Some(_) => ()
  }
  match draft.daily_cost_fen {
    None => {
      error(draft, "MISSING_DAILY_COST", 1, 1, "缺少自有日成本", "写：自有日成本 1200")
      ok = false
    }
    Some(_) => ()
  }
  ok
}

fn validate_business(draft : Draft) -> Unit {
  if draft.deliverables.length() == 0 {
    error(draft, "MISSING_DELIVERABLE", 1, 1, "至少需要一项交付物", "补一行：交付物 \"名称\" 工期 1天 单价 1000 外包 0")
  }
  if draft.payments.length() == 0 {
    error(draft, "MISSING_PAYMENT", 1, 1, "至少需要一个付款节点", "补一行：付款 \"签约启动\" 比例 100% 第 0天")
  }
  if draft.deliverables.length() > MAX_LINE_COUNT ||
    draft.payments.length() > MAX_LINE_COUNT ||
    draft.payouts.length() > MAX_LINE_COUNT {
    error(
      draft,
      "TOO_MANY_LINES",
      1,
      1,
      "同一类条款超过 " + MAX_LINE_COUNT.to_string() + " 行",
      "拆分文稿，使交付物、付款、支出各自不超过上限",
    )
  }
  let mut ratio_total = 0
  let mut ratio_overflow = false
  let mut last_day = -1
  for payment in draft.payments {
    if ratio_total > 2147483647 - payment.ratio_bps {
      ratio_overflow = true
    } else {
      ratio_total = ratio_total + payment.ratio_bps
    }
    if payment.day < last_day {
      error(draft, "PAYMENT_DATE_REVERSED", payment.line, field_column("付款", "付款"), "付款日期早于上一个节点", "按开工后天数从小到大排列付款节点")
    }
    last_day = payment.day
  }
  if ratio_overflow {
    error(draft, "PAYMENT_RATIO_OVERFLOW", 1, 1, "付款比例合计超出可表示范围", "检查每个比例都不超过 100%，合计恰好为 100%")
  } else if draft.payments.length() > 0 && ratio_total != BPS_TOTAL {
    let line = draft.payments[draft.payments.length() - 1].line
    error(draft, "PAYMENT_RATIO_NOT_100", line, 1, "付款比例合计为 " + format_bps(ratio_total) + "，必须等于 100%", "调整各节点比例，使合计恰好为 100%")
  }
  let mut price_total = 0L
  let mut deliverable_outsource = 0L
  let mut amount_overflow = false
  let mut day_total = 0
  let mut day_overflow = false
  for item in draft.deliverables {
    if day_total > MAX_DAY - item.days {
      day_overflow = true
    } else {
      day_total = day_total + item.days
    }
    match add_fen(price_total, item.price_fen) {
      Some(total) => price_total = total
      None => amount_overflow = true
    }
    match add_fen(deliverable_outsource, item.outsource_fen) {
      Some(total) => deliverable_outsource = total
      None => amount_overflow = true
    }
  }
  if amount_overflow {
    error(draft, "AMOUNT_OVERFLOW", 1, 1, "交付物金额合计超过 " + format_yuan(MAX_FEN), "单笔和合计金额都不能超过 1 亿元")
  }
  if day_overflow {
    error(draft, "DAY_OVERFLOW", 1, 1, "工期合计超过 " + MAX_DAY.to_string() + " 天", "缩短工期，合计不超过 100 年")
  }
  let mut payout_total = 0L
  let mut payout_overflow = false
  for payout in draft.payouts {
    match add_fen(payout_total, payout.amount_fen) {
      Some(total) => payout_total = total
      None => payout_overflow = true
    }
  }
  if payout_overflow {
    error(draft, "AMOUNT_OVERFLOW", draft.payouts[0].line, 1, "支出金额合计超过 " + format_yuan(MAX_FEN), "支出只分配已有外包成本，合计不能超过 1 亿元")
  } else if draft.payouts.length() > 0 && !amount_overflow && payout_total != deliverable_outsource {
    let line = draft.payouts[0].line
    error(draft, "OUTSOURCE_PAYOUT_MISMATCH", line, 1, "支出合计 " + format_yuan(payout_total) + " 与交付物外包合计 " + format_yuan(deliverable_outsource) + " 不一致", "让支出金额合计恰好等于全部交付物的外包金额；支出只安排支付日期，不新增成本")
  } else if draft.payouts.length() == 0 && deliverable_outsource > 0L {
    warning(draft, "OUTSOURCE_SCHEDULE_MISSING", draft.deliverables[0].line, 1, "有外包成本但没有支出计划", "补充支出行分配支付日期；未补充时按第 0 天一次性垫付全部外包")
  }
  match draft.daily_cost_fen {
    Some(daily) =>
      if !day_overflow && day_total > 0 && daily > MAX_FEN / day_total.to_int64() {
        error(draft, "LABOR_COST_OVERFLOW", draft.daily_line, 1, "自有日成本乘以总工期超过 " + format_yuan(MAX_FEN), "降低日成本或缩短工期，使人工成本不超过 1 亿元")
      }
    None => ()
  }
  match draft.tax_bps {
    Some(rate) =>
      if rate > 10000 {
        error(draft, "TAX_RATE_INVALID", draft.tax_line, 1, "税率不能超过 100%", "写成如 6% 或 13%")
      }
    None => ()
  }
}

fn parse_line(draft : Draft, line_no : Int32, raw : String) -> Unit {
  let line = raw.trim().to_owned()
  if line == "" || line.has_prefix("#") {
    ()
  } else {
    let (keyword, after_keyword) = read_token(line, 0)
    let cursor = skip_space(line, after_keyword)
    match keyword {
      "项目" | "客户" | "版本" =>
        match read_quoted(line, cursor) {
          Err(reason) => error(draft, "QUOTED_TEXT_INVALID", line_no, cursor + 1, keyword + reason, "写成：" + keyword + " \"内容\"")
          Ok((value, next)) =>
            if skip_space(line, next) != line.length() {
              error(draft, "TRAILING_TEXT", line_no, next + 1, "这一行有多余内容", "删除引号后的多余文字")
            } else if value.trim() == "" {
              error(draft, "EMPTY_TEXT", line_no, cursor + 1, keyword + "不能为空", "填入实际名称")
            } else {
              match keyword {
                "项目" =>
                  match draft.project {
                    Some(_) => error(draft, "DUPLICATE_FIELD", line_no, 1, "项目重复声明", "只保留一行项目")
                    None => { draft.project = Some(value); draft.project_line = line_no }
                  }
                "客户" =>
                  match draft.client {
                    Some(_) => error(draft, "DUPLICATE_FIELD", line_no, 1, "客户重复声明", "只保留一行客户")
                    None => { draft.client = Some(value); draft.client_line = line_no }
                  }
                _ =>
                  match draft.version {
                    Some(_) => error(draft, "DUPLICATE_FIELD", line_no, 1, "版本重复声明", "只保留一行版本")
                    None => { draft.version = Some(value); draft.version_line = line_no }
                  }
              }
            }
        }
      "币种" => {
        let (token, next) = read_token(line, cursor)
        if token == "" || skip_space(line, next) != line.length() {
          error(draft, "CURRENCY_INVALID", line_no, cursor + 1, "币种格式不正确", "写：币种 CNY")
        } else if draft.currency_line != 0 {
          error(draft, "DUPLICATE_FIELD", line_no, 1, "币种重复声明", "只保留一行币种")
        } else if token != "CNY" {
          error(draft, "CURRENCY_UNSUPPORTED", line_no, cursor + 1, "只支持人民币 CNY，不能使用 " + token, "写：币种 CNY")
        } else {
          draft.currency = token
          draft.currency_line = line_no
        }
      }
      "税率" => {
        let (rate_token, rate_next) = read_token(line, cursor)
        let mode_cursor = skip_space(line, rate_next)
        let (mode_token, mode_next) = read_token(line, mode_cursor)
        match (parse_percent_token(rate_token), mode_token) {
          (Some(rate), "含税") | (Some(rate), "未税") =>
            if skip_space(line, mode_next) != line.length() {
              error(draft, "TRAILING_TEXT", line_no, mode_next + 1, "税率行有多余内容", "只保留税率和含税/未税")
            } else if draft.tax_line != 0 {
              error(draft, "DUPLICATE_FIELD", line_no, 1, "税率重复声明", "只保留一行税率")
            } else {
              draft.tax_bps = Some(rate)
              draft.tax_mode = Some(if mode_token == "含税" { Inclusive } else { Exclusive })
              draft.tax_line = line_no
            }
          _ => error(draft, "TAX_INVALID", line_no, cursor + 1, "税率格式不正确", "写：税率 6% 含税")
        }
      }
      "目标毛利率" => {
        let (token, next) = read_token(line, cursor)
        match parse_percent_token(token) {
          Some(rate) =>
            if skip_space(line, next) != line.length() {
              error(draft, "TRAILING_TEXT", line_no, next + 1, "目标毛利率行有多余内容", "只保留一个百分数")
            } else if rate > 10000 {
              error(draft, "TARGET_MARGIN_INVALID", line_no, cursor + 1, "目标毛利率不能超过 100%", "写成如 45%")
            } else if draft.margin_line != 0 {
              error(draft, "DUPLICATE_FIELD", line_no, 1, "目标毛利率重复声明", "只保留一行目标毛利率")
            } else {
              draft.target_margin_bps = Some(rate)
              draft.margin_line = line_no
            }
          None => error(draft, "TARGET_MARGIN_INVALID", line_no, cursor + 1, "目标毛利率格式不正确", "写：目标毛利率 45%")
        }
      }
      "自有日成本" => {
        let (token, next) = read_token(line, cursor)
        match parse_money_yuan(token) {
          Some(amount) =>
            if skip_space(line, next) != line.length() {
              error(draft, "TRAILING_TEXT", line_no, next + 1, "自有日成本行有多余内容", "只保留一个金额")
            } else if draft.daily_line != 0 {
              error(draft, "DUPLICATE_FIELD", line_no, 1, "自有日成本重复声明", "只保留一行自有日成本")
            } else {
              draft.daily_cost_fen = Some(amount)
              draft.daily_line = line_no
            }
          None => error(draft, "DAILY_COST_INVALID", line_no, cursor + 1, "自有日成本不是合法金额", "写：自有日成本 1200")
        }
      }
      "折扣" => {
        let (token, next) = read_token(line, cursor)
        match parse_percent_token(token) {
          Some(rate) =>
            if skip_space(line, next) != line.length() {
              error(draft, "TRAILING_TEXT", line_no, next + 1, "折扣行有多余内容", "写：折扣 95%")
            } else if rate <= 0 || rate > 10000 {
              error(draft, "DISCOUNT_INVALID", line_no, cursor + 1, "折扣必须大于 0 且不超过 100%", "写：折扣 95%")
            } else if draft.adjustment_line != 0 {
              error(draft, "DUPLICATE_ADJUSTMENT", line_no, 1, "折扣和固定减免只能声明一项", "删除另一项调整")
            } else {
              draft.adjustment = Percent(rate)
              draft.adjustment_line = line_no
            }
          None => error(draft, "DISCOUNT_INVALID", line_no, cursor + 1, "折扣格式不正确", "写：折扣 95%")
        }
      }
      "固定减免" => {
        let (token, next) = read_token(line, cursor)
        match parse_money_yuan(token) {
          Some(amount) =>
            if skip_space(line, next) != line.length() {
              error(draft, "TRAILING_TEXT", line_no, next + 1, "固定减免行有多余内容", "只保留一个金额")
            } else if draft.adjustment_line != 0 {
              error(draft, "DUPLICATE_ADJUSTMENT", line_no, 1, "折扣和固定减免只能声明一项", "删除另一项调整")
            } else {
              draft.adjustment = FixedFen(amount)
              draft.adjustment_line = line_no
            }
          None => error(draft, "FIXED_REDUCTION_INVALID", line_no, cursor + 1, "固定减免不是合法金额", "写：固定减免 2000")
        }
      }
      "交付物" =>
        match read_quoted(line, cursor) {
          Err(reason) => error(draft, "QUOTED_TEXT_INVALID", line_no, cursor + 1, "交付物" + reason, "写：交付物 \"名称\" 工期 3天 单价 6000 外包 0")
          Ok((name, name_next)) => {
            let name_at = cursor + 1
            let mut cursor = skip_space(line, name_next)
            let mut days : Int32? = None
            let mut price : Int64? = None
            let mut outsource : Int64? = None
            let mut seen_days = false
            let mut seen_price = false
            let mut seen_outsource = false
            let mut failed = false
            while cursor < line.length() && !failed {
              let (key, key_next) = read_token(line, cursor)
              let value_cursor = skip_space(line, key_next)
              let (value, value_next) = read_token(line, value_cursor)
              match key {
                "工期" =>
                  if seen_days {
                    error(draft, "DUPLICATE_FIELD", line_no, cursor + 1, "交付物“" + name + "”的工期重复", "同一交付物只写一次工期")
                    failed = true
                  } else {
                    seen_days = true
                  match parse_positive_days(value) {
                    Some(parsed) => days = Some(parsed)
                    None => { error(draft, "DURATION_INVALID", line_no, value_cursor + 1, "工期必须是正整数天", "写：工期 3天"); failed = true }
                  }
                  }
                "单价" =>
                  if seen_price {
                    error(draft, "DUPLICATE_FIELD", line_no, cursor + 1, "交付物“" + name + "”的单价重复", "同一交付物只写一次单价")
                    failed = true
                  } else {
                    seen_price = true
                  match parse_money_yuan(value) {
                    Some(parsed) => price = Some(parsed)
                    None => { error(draft, "PRICE_INVALID", line_no, value_cursor + 1, "单价不是合法金额", "写：单价 6000"); failed = true }
                  }
                  }
                "外包" =>
                  if seen_outsource {
                    error(draft, "DUPLICATE_FIELD", line_no, cursor + 1, "交付物“" + name + "”的外包重复", "同一交付物只写一次外包")
                    failed = true
                  } else {
                    seen_outsource = true
                  match parse_money_yuan(value) {
                    Some(parsed) => outsource = Some(parsed)
                    None => { error(draft, "OUTSOURCE_INVALID", line_no, value_cursor + 1, "外包不是合法金额", "写：外包 0"); failed = true }
                  }
                  }
                _ => { error(draft, "DELIVERABLE_FIELD_INVALID", line_no, cursor + 1, "无法识别交付物字段 " + key, "只使用工期、单价、外包三个字段"); failed = true }
              }
              cursor = skip_space(line, value_next)
            }
            if !failed {
              match (days, price, outsource) {
                (Some(parsed_days), Some(parsed_price), Some(parsed_outsource)) =>
                  if name.trim() == "" {
                    error(draft, "EMPTY_TEXT", line_no, cursor + 1, "交付物名称不能为空", "填入交付物名称")
                  } else {
                    let names : Array[String] = []
                    for item in draft.deliverables {
                      names.push(item.name)
                    }
                    if duplicate_name(names, name) {
                      error(draft, "DUPLICATE_NAME", line_no, name_at, "交付物“" + name + "”名称重复", "同一份报价里每项交付物使用不同名称")
                    } else {
                      draft.deliverables.push({ name, days: parsed_days, price_fen: parsed_price, outsource_fen: parsed_outsource, line: line_no })
                    }
                  }
                _ => error(draft, "DELIVERABLE_INCOMPLETE", line_no, 1, "交付物缺少工期、单价或外包", "按“工期 3天 单价 6000 外包 0”补全")
              }
            }
          }
        }
      "付款" =>
        match read_quoted(line, cursor) {
          Err(reason) => error(draft, "QUOTED_TEXT_INVALID", line_no, cursor + 1, "付款" + reason, "写：付款 \"签约启动\" 比例 40% 第 0天")
          Ok((name, name_next)) => {
            let name_at = cursor + 1
            let ratio_key_at = skip_space(line, name_next)
            let (ratio_key, ratio_key_next) = read_token(line, ratio_key_at)
            let ratio_at = skip_space(line, ratio_key_next)
            let (ratio_token, ratio_next) = read_token(line, ratio_at)
            let day_key_at = skip_space(line, ratio_next)
            let (day_key, day_key_next) = read_token(line, day_key_at)
            let (day, day_next) = read_ordinal_day(line, day_key, day_key_next)
            match (ratio_key, parse_percent_token(ratio_token), day) {
              ("比例", Some(ratio), Some(parsed_day)) =>
                if skip_space(line, day_next) != line.length() {
                  error(draft, "TRAILING_TEXT", line_no, day_next + 1, "付款行有多余内容", "只保留比例和天数")
                } else if ratio <= 0 {
                  error(draft, "PAYMENT_RATIO_INVALID", line_no, ratio_at + 1, "付款比例必须大于 0", "写：比例 40%")
                } else if name.trim() == "" {
                  error(draft, "EMPTY_TEXT", line_no, name_at, "付款名称不能为空", "填入付款节点名称")
                } else {
                  let names : Array[String] = []
                  for item in draft.payments {
                    names.push(item.name)
                  }
                  if duplicate_name(names, name) {
                    error(draft, "DUPLICATE_NAME", line_no, name_at, "付款“" + name + "”名称重复", "同一份报价里每个付款节点使用不同名称")
                  } else {
                    draft.payments.push({ name, ratio_bps: ratio, day: parsed_day, line: line_no })
                  }
                }
              _ => error(draft, "PAYMENT_INVALID", line_no, ratio_key_at + 1, "付款格式不正确", "写：付款 \"签约启动\" 比例 40% 第 0天")
            }
          }
        }
      "支出" =>
        match read_quoted(line, cursor) {
          Err(reason) => error(draft, "QUOTED_TEXT_INVALID", line_no, cursor + 1, "支出" + reason, "写：支出 \"视觉外包首款\" 金额 4000 第 4天")
          Ok((name, name_next)) => {
            let name_at = cursor + 1
            let amount_key_at = skip_space(line, name_next)
            let (amount_key, amount_key_next) = read_token(line, amount_key_at)
            let amount_at = skip_space(line, amount_key_next)
            let (amount_token, amount_next) = read_token(line, amount_at)
            let day_key_at = skip_space(line, amount_next)
            let (day_key, day_key_next) = read_token(line, day_key_at)
            let (day, day_next) = read_ordinal_day(line, day_key, day_key_next)
            match (amount_key, parse_money_yuan(amount_token), day) {
              ("金额", Some(amount), Some(parsed_day)) =>
                if skip_space(line, day_next) != line.length() {
                  error(draft, "TRAILING_TEXT", line_no, day_next + 1, "支出行有多余内容", "只保留金额和天数")
                } else if name.trim() == "" {
                  error(draft, "EMPTY_TEXT", line_no, name_at, "支出名称不能为空", "填入支出名称")
                } else {
                  let names : Array[String] = []
                  for item in draft.payouts {
                    names.push(item.name)
                  }
                  if duplicate_name(names, name) {
                    error(draft, "DUPLICATE_NAME", line_no, name_at, "支出“" + name + "”名称重复", "同一份报价里每笔支出使用不同名称")
                  } else {
                    draft.payouts.push({ name, amount_fen: amount, day: parsed_day, line: line_no })
                  }
                }
              _ => error(draft, "PAYOUT_INVALID", line_no, amount_key_at + 1, "支出格式不正确", "写：支出 \"视觉外包首款\" 金额 4000 第 4天")
            }
          }
        }
      _ => error(draft, "UNKNOWN_KEYWORD", line_no, 1, "无法识别关键字“" + keyword + "”", "使用项目、客户、版本、税率、交付物、付款或支出")
    }
  }
}

///|
pub fn parse_deal(source : String) -> (Deal?, Array[Diagnostic]) {
  let draft = Draft::new()
  let lines = source.split("\n")
  let mut line_no = 1
  for line in lines {
    parse_line(draft, line_no, line.to_owned())
    line_no = line_no + 1
  }
  let header_ok = require_header(draft)
  validate_business(draft)
  let mut has_error = false
  for item in draft.diagnostics {
    if item.severity is Error {
      has_error = true
    }
  }
  if !header_ok || has_error {
    (None, draft.diagnostics)
  } else {
    let header : Header = {
      project: draft.project.unwrap(),
      client: draft.client.unwrap(),
      version: draft.version.unwrap(),
      currency: draft.currency,
      tax_bps: draft.tax_bps.unwrap(),
      tax_mode: draft.tax_mode.unwrap(),
      target_margin_bps: draft.target_margin_bps.unwrap(),
      daily_cost_fen: draft.daily_cost_fen.unwrap(),
      adjustment: draft.adjustment,
    }
    (Some({ header, deliverables: draft.deliverables, payments: draft.payments, payouts: draft.payouts }), draft.diagnostics)
  }
}
