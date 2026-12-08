fn swapped_name(source : String, name : String) -> String {
  let before = "需求梳理与信息架构"
  match source.find(before) {
    None => source
    Some(index) => source[:index].to_owned() + name + source[index + before.length():].to_owned()
  }
}

fn row_with(text : String, mark : String) -> String {
  let mut row = ""
  for line in text.split("\n") {
    if line.contains(mark) {
      row = line.to_owned()
    }
  }
  row
}

test "table cells escape backslashes before pipes" {
  let (markdown, _) = export_markdown(swapped_name(studio_v1(), "A\\\\|B"), Scenario::identity())
  match markdown {
    None => @test.fail("export should succeed")
    Some(text) => @test.assert_eq(row_with(text, "A"), "| A\\\\\\|B | 3天 | ¥6,000.00 |")
  }
  let (kept, _) = export_markdown(swapped_name(studio_v1(), "A|B\\\\方案"), Scenario::identity())
  match kept {
    None => @test.fail("export should succeed")
    Some(text) => @test.assert_eq(row_with(text, "方案"), "| A\\|B\\\\方案 | 3天 | ¥6,000.00 |")
  }
}
