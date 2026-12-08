fn codes(diagnostics : Array[Diagnostic]) -> Array[String] {
  let result : Array[String] = []
  for item in diagnostics {
    result.push(item.code)
  }
  result
}

fn contains_code(diagnostics : Array[Diagnostic], code : String) -> Bool {
  let mut found = false
  for item in diagnostics {
    if item.code == code {
      found = true
    }
  }
  found
}

test "studio quote counts outsource once and closes the cash identity" {
  let result = evaluate_source(studio_v1(), Scenario::identity())
  @test.assert_eq(contains_code(result.diagnostics, "OUTSOURCE_PAYOUT_MISMATCH"), false)
  match result.ledger {
    None => @test.fail("studio v1 should produce a ledger")
    Some(ledger) => {
      let untaxed = mul_div_round(4600000L, 10000L, 10600L)
      @test.assert_eq(ledger.quote_fen, 4600000L)
      @test.assert_eq(ledger.untaxed_fen, untaxed)
      @test.assert_eq(ledger.tax_fen, 4600000L - untaxed)
      @test.assert_eq(ledger.labor_fen, 17L * 120000L)
      @test.assert_eq(ledger.outsource_fen, 600000L)
      @test.assert_eq(ledger.total_cost_fen, ledger.labor_fen + ledger.outsource_fen)
      @test.assert_eq(ledger.profit_fen, ledger.untaxed_fen - ledger.labor_fen - ledger.outsource_fen)
      @test.assert_eq(sum_receipts(ledger.events), ledger.quote_fen)
      @test.assert_eq(sum_taxes(ledger.events), ledger.tax_fen)
      @test.assert_eq(sum_outsources(ledger.events), ledger.outsource_fen)
      @test.assert_eq(ledger.terminal_cash_fen, ledger.untaxed_fen - ledger.outsource_fen)
      @test.assert_eq(ledger.terminal_cash_fen, ledger.profit_fen + ledger.labor_fen)
            @test.assert_eq(ledger.max_gap_fen, 0L)
      @test.assert_eq(ledger.effective_daily_fen, div_round(ledger.untaxed_fen, 17L))
      @test.assert_eq(result.lines[0].price_fen, 600000L)
      @test.assert_eq(result.lines[1].price_fen, 2200000L)
      @test.assert_eq(result.lines[2].price_fen, 1800000L)
      let mut line_untaxed = 0L
      let mut line_labor = 0L
      let mut line_share = 0
      for line in result.lines {
        line_untaxed = line_untaxed + line.profit_fen + line.labor_fen + line.outsource_fen
        line_labor = line_labor + line.labor_fen
        line_share = line_share + line.share_bps
        @test.assert_eq(line.labor_fen, line.days.to_int64() * 120000L)
      }
      @test.assert_eq(line_untaxed, ledger.untaxed_fen)
      @test.assert_eq(line_labor, ledger.labor_fen)
      @test.assert_eq(line_share, 10000)
    }
  }
}

test "missing payout schedule is only a warning and is paid on day zero" {
  let source = (
    #|项目 "无支出计划"
    #|客户 "甲"
    #|版本 "V1"
    #|币种 CNY
    #|税率 0% 含税
    #|目标毛利率 10%
    #|自有日成本 0
    #|交付物 "一项" 工期 1天 单价 100 外包 40
    #|付款 "全款" 比例 100% 第 0天
  ).to_string()
  let result = evaluate_source(source, Scenario::identity())
  @test.assert_eq(contains_code(result.diagnostics, "OUTSOURCE_SCHEDULE_MISSING"), true)
  match result.ledger {
    None => @test.fail("warning must still produce a ledger")
    Some(ledger) => {
      @test.assert_eq(ledger.outsource_fen, 4000L)
      @test.assert_eq(ledger.profit_fen, 10000L - 4000L)
      @test.assert_eq(ledger.events[0].kind is Receipt, true)
      @test.assert_eq(ledger.events[1].day, 0)
      @test.assert_eq(ledger.events[1].kind is Outsource, true)
      @test.assert_eq(ledger.terminal_cash_fen, 6000L)
    }
  }
}

test "payout mismatch rejects the ledger instead of double counting" {
  let source = (
    #|项目 "错账"
    #|客户 "甲"
    #|版本 "V1"
    #|币种 CNY
    #|税率 0% 含税
    #|目标毛利率 10%
    #|自有日成本 0
    #|交付物 "一项" 工期 1天 单价 100 外包 40
    #|付款 "全款" 比例 100% 第 0天
    #|支出 "多付" 金额 1 第 0天
  ).to_string()
  let result = evaluate_source(source, Scenario::identity())
  @test.assert_eq(result.ledger is None, true)
  @test.assert_eq(contains_code(result.diagnostics, "OUTSOURCE_PAYOUT_MISMATCH"), true)
}

test "two fen receipts stay nonnegative" {
  let source = (
    #|项目 "分摊"
    #|客户 "甲"
    #|版本 "V1"
    #|币种 CNY
    #|税率 0% 含税
    #|目标毛利率 0%
    #|自有日成本 0
    #|交付物 "甲" 工期 1天 单价 0.02 外包 0
    #|付款 "a" 比例 34% 第 0天
    #|付款 "b" 比例 33% 第 1天
    #|付款 "c" 比例 32% 第 2天
    #|付款 "d" 比例 1% 第 3天
  ).to_string()
  let result = evaluate_source(source, Scenario::identity())
  match result.ledger {
    None => @test.fail(codes(result.diagnostics).to_string())
    Some(ledger) => {
      @test.assert_eq(ledger.quote_fen, 2L)
      @test.assert_eq(sum_receipts(ledger.events), 2L)
      let amounts : Array[Int64] = []
      for event in ledger.events {
        if event.kind is Receipt {
          amounts.push(event.amount_fen)
        }
      }
      @test.assert_eq(amounts, [1L, 1L])
    }
  }
}

test "client markdown hides internal cost profit and risk" {
  let (markdown, _) = export_markdown(studio_v1(), Scenario::identity())
  match markdown {
    None => @test.fail("export should succeed")
    Some(text) => {
      @test.assert_eq(text.contains("清禾茶室"), true)
      @test.assert_eq(text.contains("签约启动"), true)
      @test.assert_eq(text.contains("含税总价"), true)
      let banned = ["自有日成本", "外包", "净利润", "毛利率", "垫资", "风险", "1200", "4000", "2000"]
      for word in banned {
        @test.assert_eq(text.contains(word), false)
      }
    }
  }
}

test "version diff reports the removed deliverable and lower profit" {
  let outcome = diff_sources(studio_v1(), studio_v2())
  @test.assert_eq(outcome.left_ok && outcome.right_ok, true)
  let mut removed = false
  for change in outcome.changes {
    if change.kind is Removed && change.label == "静态站开发与上线联调" {
      removed = true
    }
  }
  @test.assert_eq(removed, true)
  match outcome.profit_delta_fen {
    None => @test.fail("delta missing")
    Some(delta) => @test.assert_eq(delta < 0L, true)
  }
  match outcome.gap_delta_fen {
    None => @test.fail("gap delta missing")
    Some(delta) => @test.assert_eq(delta > 0L, true)
  }
}

test "what-if discount does not change the source until it is applied" {
  let scenario = Scenario::trial(9000, Some(3000), Some(100000L))
  let original = evaluate_source(studio_v1(), Scenario::identity())
  let trial = evaluate_source(studio_v1(), scenario)
  match (original.ledger, trial.ledger) {
    (Some(before), Some(after)) => {
      @test.assert_eq(after.quote_fen < before.quote_fen, true)
      @test.assert_eq(after.labor_fen, 17L * 100000L)
    }
    _ => @test.fail("scenario should still calculate")
  }
  let (rewritten, _) = apply_scenario_source(studio_v1(), scenario)
  match rewritten {
    None => @test.fail("apply should rewrite")
    Some(text) => {
      @test.assert_eq(text.contains("折扣"), false)
      let again = evaluate_source(text, Scenario::identity())
      match (trial.ledger, again.ledger) {
        (Some(first), Some(second)) => {
          @test.assert_eq(second.quote_fen, first.quote_fen)
          @test.assert_eq(second.profit_fen, first.profit_fen)
          @test.assert_eq(second.max_gap_fen, first.max_gap_fen)
        }
        _ => @test.fail("rewritten deal should parse")
      }
    }
  }
}

fn json_quote(value : String) -> String {
  let mut out = "\""
  for ch in value {
    if ch == '\\' {
      out = out + "\\\\"
    } else if ch == '"' {
      out = out + "\\\""
    } else if ch == '\n' {
      out = out + "\\n"
    } else {
      out = out + ch.to_string()
    }
  }
  out + "\""
}

test "dispatch evaluate returns integer fen and no ledger for syntax errors" {
  let ok = dispatch_json("{\"op\":\"evaluate\",\"source\":" + json_quote(studio_v1()) + "}")
  @test.assert_eq(ok.contains("\"ok\":true"), true)
  @test.assert_eq(ok.contains("\"quote_fen\":4600000"), true)
  let bad = dispatch_json("{\"op\":\"evaluate\",\"source\":\"税率\"}")
  @test.assert_eq(bad.contains("\"ok\":false"), true)
  @test.assert_eq(bad.contains("\"ledger\":null"), true)
  @test.assert_eq(bad.contains("\"line\""), true)
}
