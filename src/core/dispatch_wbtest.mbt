test "json escape roundtrips controls, quotes, backslash, and emoji" {
  let mut value = ""
  for code = 0; code <= 0x1F; code = code + 1 {
    value = value + code.unsafe_to_char().to_string()
  }
  value = value + "\"报价\\中文😀"
  let encoded = j_string(value)
  for code = 0; code <= 0x1F; code = code + 1 {
    @test.assert_eq(encoded.contains(code.unsafe_to_char().to_string()), false)
  }
  try {
    let parsed = @json.parse(encoded)
    guard parsed is String(decoded) else { @test.fail("not a JSON string") }
    @test.assert_eq(decoded, value)
  } catch {
    _ => @test.fail("escaped JSON did not parse")
  }
}
