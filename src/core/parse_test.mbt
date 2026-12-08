fn base_source() -> String {
  (
    #|项目 "重复检查"
    #|客户 "甲"
    #|版本 "V1"
    #|币种 CNY
    #|税率 0% 含税
    #|目标毛利率 0%
    #|自有日成本 0
    #|交付物 "一项" 工期 1天 单价 6000 外包 0
    #|付款 "全款" 比例 100% 第 0天
  ).to_string()
}

fn has_message(diagnostics : Array[Diagnostic], code : String, message : String) -> Bool {
  let mut found = false
  for item in diagnostics {
    if item.code == code && item.message == message {
      found = true
    }
  }
  found
}

test "repeated deliverable price is rejected instead of overwriting the quote" {
  let source = (
    #|项目 "重复检查"
    #|客户 "甲"
    #|版本 "V1"
    #|币种 CNY
    #|税率 0% 含税
    #|目标毛利率 0%
    #|自有日成本 0
    #|交付物 "一项" 工期 1天 单价 6000 单价 1 外包 0
    #|付款 "全款" 比例 100% 第 0天
  ).to_string()
  let result = evaluate_source(source, Scenario::identity())
  @test.assert_eq(result.ledger is None, true)
  @test.assert_eq(has_message(result.diagnostics, "DUPLICATE_FIELD", "交付物“一项”的单价重复"), true)
}

test "duplicate names are rejected within each clause category" {
  let source = (
    #|项目 "重复检查"
    #|客户 "甲"
    #|版本 "V1"
    #|币种 CNY
    #|税率 0% 含税
    #|目标毛利率 0%
    #|自有日成本 0
    #|交付物 "同名" 工期 1天 单价 100 外包 40
    #|交付物 "同名" 工期 1天 单价 100 外包 40
    #|付款 "节点" 比例 50% 第 0天
    #|付款 "节点" 比例 50% 第 1天
    #|支出 "款项" 金额 40 第 0天
    #|支出 "款项" 金额 40 第 1天
  ).to_string()
  let result = evaluate_source(source, Scenario::identity())
  @test.assert_eq(result.ledger is None, true)
  @test.assert_eq(has_message(result.diagnostics, "DUPLICATE_NAME", "交付物“同名”名称重复"), true)
  @test.assert_eq(has_message(result.diagnostics, "DUPLICATE_NAME", "付款“节点”名称重复"), true)
  @test.assert_eq(has_message(result.diagnostics, "DUPLICATE_NAME", "支出“款项”名称重复"), true)
}

test "same name may appear in different clause categories" {
  let source = (
    #|项目 "重复检查"
    #|客户 "甲"
    #|版本 "V1"
    #|币种 CNY
    #|税率 0% 含税
    #|目标毛利率 0%
    #|自有日成本 0
    #|交付物 "视觉" 工期 1天 单价 100 外包 40
    #|付款 "视觉" 比例 100% 第 0天
    #|支出 "视觉" 金额 40 第 0天
  ).to_string()
  let result = evaluate_source(source, Scenario::identity())
  @test.assert_eq(result.ledger is Some(_), true)
}

test "builtin sample pairs still evaluate" {
  for sample in [studio_v1(), studio_v2(), tool_v1(), tool_v2(), advisory_v1(), advisory_v2()] {
    let result = evaluate_source(sample, Scenario::identity())
    @test.assert_eq(result.ledger is Some(_), true)
  }
  @test.assert_eq(evaluate_source(base_source(), Scenario::identity()).ledger is Some(_), true)
}

fn replaced(source : String, before : String, after : String) -> String {
  match source.find(before) {
    None => source
    Some(index) =>
      source[:index].to_owned() + after + source[index + before.length():].to_owned()
  }
}

test "numeric tokens only accept nonempty ascii decimals" {
  let illegal = [
    ("单价 6000", "单价 0x10", "PRICE_INVALID"),
    ("单价 6000", "单价 6000.+5", "PRICE_INVALID"),
    ("单价 6000", "单价 6_000", "PRICE_INVALID"),
    ("税率 0%", "税率 +6%", "TAX_INVALID"),
    ("税率 0%", "税率 6.+5%", "TAX_INVALID"),
    ("工期 1天", "工期 +3天", "DURATION_INVALID"),
    ("第 0天", "第 -0天", "PAYMENT_INVALID"),
    ("第 0天", "第 +0天", "PAYMENT_INVALID"),
  ]
  for item in illegal {
    let (before, after, code) = item
    let result = evaluate_source(replaced(base_source(), before, after), Scenario::identity())
    @test.assert_eq(result.ledger is None, true)
    @test.assert_eq(has_code_only(result.diagnostics, code), true)
  }
  let legal = [("单价 6000", "单价 0"), ("单价 6000", "单价 6000.5"), ("单价 6000", "单价 6000.05"), ("税率 0%", "税率 6%"), ("税率 0%", "税率 6.5%"), ("税率 0%", "税率 0.05%"), ("工期 1天", "工期 3天")]
  for item in legal {
    let (before, after) = item
    let result = evaluate_source(replaced(base_source(), before, after), Scenario::identity())
    @test.assert_eq(result.ledger is Some(_), true)
  }
}

fn has_code_only(diagnostics : Array[Diagnostic], code : String) -> Bool {
  let mut found = false
  for item in diagnostics {
    if item.code == code {
      found = true
    }
  }
  found
}
