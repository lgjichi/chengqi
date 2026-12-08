fn change_text(outcome : DiffOutcome, group : String, label : String) -> String {
  let mut text = ""
  for change in outcome.changes {
    if change.group == group && change.label == label {
      text = change.before + " -> " + change.after
    }
  }
  text
}

fn deliverable_change_count(outcome : DiffOutcome) -> Int32 {
  let mut count = 0
  for change in outcome.changes {
    if change.group == "交付物" {
      count = count + 1
    }
  }
  count
}

test "advisory discount stays a header adjustment and does not reprice deliverables" {
  let outcome = diff_sources(advisory_v1(), advisory_v2())
  @test.assert_eq(outcome.left_ok && outcome.right_ok, true)
  @test.assert_eq(outcome.quote_delta_fen, Some(-190000L))
  @test.assert_eq(change_text(outcome, "基础条款", "价格调整"), "无 -> 折扣 95.00%")
  @test.assert_eq(deliverable_change_count(outcome), 0)
}

fn priced(name : String, price : String) -> String {
  "交付物 \"" + name + "\" 工期 1天 单价 " + price + " 外包 0\n"
}

fn adjusted_source(adjustment : String, first : String, second : String) -> String {
  let mut text = (
    #|项目 "调整比对"
    #|客户 "甲"
    #|版本 "V1"
    #|币种 CNY
    #|税率 0% 含税
    #|目标毛利率 0%
    #|自有日成本 0
  ).to_string()
  if adjustment != "" {
    text = text + "\n" + adjustment
  }
  text + "\n\n" + priced("甲", first) + priced("乙", second) + "付款 \"全款\" 比例 100% 第 0天\n"
}

test "fixed reduction and mixed price edits stay on their own clauses" {
  let plain = adjusted_source("", "100", "100")
  let fixed = adjusted_source("固定减免 20", "100", "100")
  let discount = adjusted_source("折扣 90%", "100", "100")
  let mixed = adjusted_source("折扣 90%", "80", "100")
  let to_fixed = diff_sources(plain, fixed)
  @test.assert_eq(to_fixed.left_ok && to_fixed.right_ok, true)
  @test.assert_eq(change_text(to_fixed, "基础条款", "价格调整"), "无 -> 固定减免 ¥20.00")
  @test.assert_eq(deliverable_change_count(to_fixed), 0)
  @test.assert_eq(to_fixed.quote_delta_fen, Some(-2000L))
  let to_discount = diff_sources(fixed, discount)
  @test.assert_eq(change_text(to_discount, "基础条款", "价格调整"), "固定减免 ¥20.00 -> 折扣 90.00%")
  @test.assert_eq(deliverable_change_count(to_discount), 0)
  let both = diff_sources(plain, mixed)
  @test.assert_eq(change_text(both, "基础条款", "价格调整"), "无 -> 折扣 90.00%")
  @test.assert_eq(deliverable_change_count(both), 1)
  @test.assert_eq(change_text(both, "交付物", "甲"), "1天，报价 ¥100.00，外包 ¥0.00 -> 1天，报价 ¥80.00，外包 ¥0.00")
}
