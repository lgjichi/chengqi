fn sample_deal() -> String {
  (
    #|项目 "品牌官网改版与前端交付"
    #|客户 "清禾茶室"
    #|版本 "V1 初版"
    #|币种 CNY
    #|税率 6% 含税
    #|目标毛利率 45%
    #|自有日成本 1200
    #|
    #|交付物 "需求梳理与信息架构" 工期 3天 单价 6000 外包 0
    #|交付物 "视觉规范与5页响应式界面" 工期 8天 单价 22000 外包 4000
    #|交付物 "静态站开发与上线联调" 工期 6天 单价 18000 外包 2000
    #|
    #|付款 "签约启动" 比例 40% 第 0天
    #|付款 "设计确认" 比例 30% 第 11天
    #|付款 "验收上线" 比例 30% 第 17天
    #|
    #|支出 "视觉外包首款" 金额 4000 第 4天
    #|支出 "联调外包尾款" 金额 2000 第 14天
  ).to_string()
}

fn has_code(diagnostics : Array[Diagnostic], code : String) -> Bool {
  let mut found = false
  for item in diagnostics {
    if item.code == code {
      found = true
    }
  }
  found
}

test "large products round without Int64 wrap" {
  @test.assert_eq(mul_div_round(MAX_FEN, 1L, 3L), 3333333333L)
  @test.assert_eq(mul_div_round(MAX_FEN, 6L, 106L), 566037736L)
  @test.assert_eq(div_round(5L, 2L), 3L)
  @test.assert_eq(div_round(1L, 2L), 1L)
}

test "split keeps every part nonnegative and conserves the total" {
  let parts = split_by_bps(2L, [3400, 3300, 3200, 100])
  @test.assert_eq(parts, [1L, 1L, 0L, 0L])
  let mut sum = 0L
  for part in parts {
    @test.assert_eq(part < 0L, false)
    sum = sum + part
  }
  @test.assert_eq(sum, 2L)
  let cents = split_by_bps(10000L, [3400, 3300, 3200, 100])
  @test.assert_eq(cents, [3400L, 3300L, 3200L, 100L])
}

test "chinese amount reports values above the safe ceiling" {
  @test.assert_eq(chinese_amount(12345L), "壹佰贰拾叁元肆角伍分")
  @test.assert_eq(chinese_amount(MAX_FEN), "壹亿元整")
  @test.assert_eq(chinese_amount(MAX_FEN + 1L), "金额超过1亿元")
}

test "contract sample parses payment and payout days" {
  let (deal, diagnostics) = parse_deal(sample_deal())
  @test.assert_eq(diagnostics.length(), 0)
  match deal {
    None => @test.fail("sample should parse")
    Some(parsed) => {
      @test.assert_eq(parsed.payments[0].day, 0)
      @test.assert_eq(parsed.payments[2].day, 17)
      @test.assert_eq(parsed.payouts[0].day, 4)
      @test.assert_eq(parsed.payouts[1].amount_fen, 200000L)
      let mut outsource = 0L
      for item in parsed.deliverables {
        outsource = outsource + item.outsource_fen
      }
      let mut payout = 0L
      for item in parsed.payouts {
        payout = payout + item.amount_fen
      }
      @test.assert_eq(payout, outsource)
    }
  }
}

test "diagnostics keep position and only accept CNY" {
  let source = (
    #|项目 "甲"
    #|客户 "乙"
    #|版本 "V1"
    #|币种 USD
    #|税率 6% 含税
    #|目标毛利率 45%
    #|自有日成本 1200
    #|交付物 "工作" 工期 1天 单价 1000 外包 0
    #|付款 "启动" 比例 100% 第 0天
  ).to_string()
  let (deal, diagnostics) = parse_deal(source)
  match deal {
    None => ()
    Some(_) => @test.fail("unsupported currency must not parse")
  }
  @test.assert_eq(has_code(diagnostics, "CURRENCY_UNSUPPORTED"), true)
  let item = diagnostics[0]
  @test.assert_eq(item.line, 4)
  @test.assert_eq(item.column > 0, true)
  @test.assert_eq(item.suggestion.contains("CNY"), true)
}

test "huge percent and aggregate amount do not wrap" {
  let source = (
    #|项目 "甲"
    #|客户 "乙"
    #|版本 "V1"
    #|币种 CNY
    #|税率 21474836.48% 含税
    #|目标毛利率 45%
    #|自有日成本 1200
    #|交付物 "甲" 工期 1天 单价 60000000 外包 0
    #|交付物 "乙" 工期 1天 单价 60000000 外包 0
    #|付款 "启动" 比例 100% 第 0天
  ).to_string()
  let (deal, diagnostics) = parse_deal(source)
  match deal {
    None => ()
    Some(_) => @test.fail("overflowing amounts must not parse")
  }
  @test.assert_eq(has_code(diagnostics, "AMOUNT_OVERFLOW"), true)
  @test.assert_eq(has_code(diagnostics, "TAX_INVALID"), true)
}
