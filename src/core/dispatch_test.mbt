test "dispatch returns parseable JSON for a project containing U+0001" {
  let project = "品牌" + '\u{0001}'.to_string() + "官网"
  let source = "项目 \"" +
  project +
  "\"\n客户 \"甲\"\n版本 \"V1\"\n币种 CNY\n税率 0% 含税\n目标毛利率 0%\n自有日成本 0\n交付物 \"一项\" 工期 1天 单价 100 外包 0\n付款 \"全款\" 比例 100% 第 0天\n"
  let response = dispatch_json(
    "{\"op\":\"evaluate\",\"source\":" + Json::string(source).stringify() + "}",
  )
  @test.assert_eq(response.contains('\u{0001}'.to_string()), false)
  try {
    let parsed = @json.parse(response)
    guard parsed is Object(root) else { @test.fail("response is not an object") }
    guard root.get("ok") is Some(True) else { @test.fail(response) }
    guard root.get("deal") is Some(Object(deal)) else { @test.fail("deal missing") }
    guard deal.get("header") is Some(Object(header)) else { @test.fail("header missing") }
    guard header.get("project") is Some(String(decoded)) else { @test.fail("project missing") }
    @test.assert_eq(decoded, project)
  } catch {
    _ => @test.fail("dispatch response is not JSON")
  }
  @test.assert_eq(response.contains("\"quote_fen\":10000"), true)
}
