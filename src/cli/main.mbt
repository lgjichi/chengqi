extern "js" fn read_text(path : String) -> String =
  #| function(path) {
  #|   try {
  #|     const text = require("fs").readFileSync(path, "utf8");
  #|     return typeof text === "string" ? text : "";
  #|   } catch (error) {
  #|     const detail = error && error.message ? String(error.message) : String(error);
  #|     return "\u0000" + detail;
  #|   }
  #| }

extern "js" fn file_exists(path : String) -> Bool =
  #| function(path) {
  #|   try {
  #|     return require("fs").existsSync(path);
  #|   } catch (error) {
  #|     return false;
  #|   }
  #| }

fn usage() -> Unit {
  println("澄契 ChengQi · MoonBit 确定性报价核验")
  println("用法:")
  println("  moon run src/cli --target js -- check <文件.deal>")
  println("  moon run src/cli --target js -- diff <基线.deal> <对照.deal>")
  println("  moon run src/cli --target js -- export <文件.deal>")
  println("  moon run src/cli --target js -- samples")
  println("check、diff、export 都在本地完成，不调用大模型，也不需要密钥。")
}

fn command_at(args : Array[String]) -> Int32 {
  let mut index = -1
  for i = 0; i < args.length(); i = i + 1 {
    let token = args[i]
    if index < 0 && (token == "check" || token == "diff" || token == "export" || token == "samples") {
      index = i
    }
  }
  index
}

fn read_deal(path : String) -> String? {
  if !file_exists(path) {
    println("找不到文件：" + path)
    None
  } else {
    let text = read_text(path)
    if text.length() > 0 && text[0] == '\u{0000}' {
      println("读取文件失败：" + path)
      println(text.substring(start=1))
      None
    } else {
      Some(text)
    }
  }
}

fn read_required(path : String) -> String? {
  match read_deal(path) {
    None => None
    Some(source) =>
      if source == "" {
        println("文件为空：" + path)
        None
      } else {
        Some(source)
      }
  }
}

fn print_diagnostics(title : String, items : Array[@core.Diagnostic]) -> Unit {
  if items.length() == 0 {
    println(title + "：无")
  } else {
    println(title + "：")
    for item in items {
      let level = match item.severity {
        Error => "错误"
        Warning => "警告"
      }
      println("  " + level + " " + item.code + " 第" + item.line.to_string() + "行第" + item.column.to_string() + "列 " + item.message)
      println("    建议：" + item.suggestion)
    }
  }
}

fn print_ledger(ledger : @core.Ledger) -> Unit {
  println("客户含税总价  " + @core.format_yuan(ledger.quote_fen))
  println("未税收入      " + @core.format_yuan(ledger.untaxed_fen))
  println("税费          " + @core.format_yuan(ledger.tax_fen))
  println("自有人工      " + @core.format_yuan(ledger.labor_fen) + "（只进损益，不进外部现金流）")
  println("外包成本      " + @core.format_yuan(ledger.outsource_fen) + "（只计交付物外包一次）")
  println("预计净利润    " + @core.format_yuan(ledger.profit_fen))
  println("真实毛利率    " + @core.format_bps(ledger.margin_bps) + "，目标 " + @core.format_bps(ledger.target_margin_bps))
  println("最大垫资缺口  " + @core.format_yuan(ledger.max_gap_fen))
  println("期末净现金流  " + @core.format_yuan(ledger.terminal_cash_fen))
  if ledger.risks.length() == 0 {
    println("风控：账目结构健康，未发现垫资与毛利红线冲突")
  } else {
    println("风控：")
    for risk in ledger.risks {
      println("  " + risk.message)
    }
  }
}

fn run_check(path : String) -> Int32 {
  match read_required(path) {
    None => 1
    Some(source) => {
      let result = @core.evaluate_source(source, @core.Scenario::identity())
      print_diagnostics("诊断", result.diagnostics)
      match result.ledger {
        None => 1
        Some(ledger) => { print_ledger(ledger); 0 }
      }
    }
  }
}

fn run_diff(left_path : String, right_path : String) -> Int32 {
  match (read_required(left_path), read_required(right_path)) {
    (Some(left), Some(right)) => {
      let outcome = @core.diff_sources(left, right)
      print_diagnostics("基线诊断", outcome.left_diagnostics)
      print_diagnostics("对照诊断", outcome.right_diagnostics)
      match (outcome.quote_delta_fen, outcome.profit_delta_fen, outcome.margin_delta_bps, outcome.gap_delta_fen) {
        (Some(quote), Some(profit), Some(margin), Some(gap)) => {
          println("总报价变化    " + @core.format_signed_fen(quote))
          println("净利润变化    " + @core.format_signed_fen(profit))
          println("毛利率变化    " + @core.format_signed_bps(margin))
          println("垫资缺口变化  " + @core.format_signed_fen(gap))
          if outcome.changes.length() == 0 {
            println("条款没有语义差异")
          }
          for change in outcome.changes {
            let verb = match change.kind {
              Added => "新增"
              Removed => "删减"
              Changed => "调整"
            }
            println(verb + " " + change.group + " / " + change.label)
            if change.before != "" {
              println("  原值：" + change.before)
            }
            if change.after != "" {
              println("  新值：" + change.after)
            }
          }
          0
        }
        _ => 1
      }
    }
    _ => 1
  }
}

fn run_export(path : String) -> Int32 {
  match read_required(path) {
    None => 1
    Some(source) => {
      let (markdown, diagnostics) = @core.export_markdown(source, @core.Scenario::identity())
      print_diagnostics("诊断", diagnostics)
      match markdown {
        None => 1
        Some(text) => { println(text); 0 }
      }
    }
  }
}

fn run_samples() -> Int32 {
  for sample in @core.builtin_samples() {
    println(sample.id + "  " + sample.title)
  }
  println("样例正文已内置在 MoonBit 核心。Web 通过 samples 操作读取，不单独请求网络。")
  0
}

fn main {
  let args = @env.args()
  let index = command_at(args)
  let code = if index < 0 {
    usage()
    1
  } else {
    match args[index] {
      "check" =>
        if index + 1 >= args.length() {
          usage()
          1
        } else {
          run_check(args[index + 1])
        }
      "diff" =>
        if index + 2 >= args.length() {
          usage()
          1
        } else {
          run_diff(args[index + 1], args[index + 2])
        }
      "export" =>
        if index + 1 >= args.length() {
          usage()
          1
        } else {
          run_export(args[index + 1])
        }
      _ => run_samples()
    }
  }
  if code != 0 {
    @env.exit(code)
  }
}
