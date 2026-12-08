/// Single amount, line total, and aggregate ceiling: 100,000,000.00 yuan.
/// Engine code must reject anything above this instead of wrapping.
pub const MAX_FEN : Int64 = 10000000000L

///|
pub const MAX_LINE_COUNT : Int32 = 1000

///|
pub const MAX_DAY : Int32 = 36500

///|
pub const BPS_TOTAL : Int32 = 10000

///|
pub fn abs64(value : Int64) -> Int64 {
  if value < 0L && value != @int64.MIN_VALUE {
    -value
  } else {
    value
  }
}

fn big_nonneg(value : Int64) -> @bigint.BigInt {
  @bigint.BigInt::from_uint64(value.reinterpret_as_uint64())
}

fn div_round_nonneg(numerator : @bigint.BigInt, denominator : Int64) -> Int64 {
  let d = big_nonneg(denominator)
  let rounded = numerator.add(d.div(@bigint.BigInt::from_int(2)))
  let magnitude = rounded.div(d)
  if magnitude.compare_int64(@int64.MAX_VALUE) > 0 {
    abort("rounded quotient exceeds Int64")
  }
  magnitude.to_int64()
}

///|
pub fn div_round(numerator : Int64, denominator : Int64) -> Int64 {
  if denominator == 0L ||
    numerator == @int64.MIN_VALUE ||
    denominator == @int64.MIN_VALUE {
    abort("div_round: zero denominator or unrepresentable value")
  } else {
    let negative = (numerator < 0L) != (denominator < 0L)
    let n = abs64(numerator)
    let d = abs64(denominator)
    let magnitude = div_round_nonneg(big_nonneg(n), d)
    if negative {
      -magnitude
    } else {
      magnitude
    }
  }
}

///|
pub fn mul_div_round(value : Int64, numerator : Int64, denominator : Int64) -> Int64 {
  if denominator == 0L ||
    value == @int64.MIN_VALUE ||
    numerator == @int64.MIN_VALUE ||
    denominator == @int64.MIN_VALUE {
    abort("mul_div_round: zero denominator or unrepresentable value")
  } else {
    let negative = ((value < 0L) != (numerator < 0L)) != (denominator < 0L)
    let v = abs64(value)
    let n = abs64(numerator)
    let d = abs64(denominator)
    let magnitude = div_round_nonneg(big_nonneg(v).mul(big_nonneg(n)), d)
    if negative {
      -magnitude
    } else {
      magnitude
    }
  }
}

///|
pub fn split_by_bps(total : Int64, ratios : Array[Int32]) -> Array[Int64] {
  let count = ratios.length()
  if count == 0 {
    []
  } else if total < 0L {
    abort("split_by_bps: negative total")
  } else {
    let mut ratio_total = 0
    for ratio in ratios {
      if ratio < 0 {
        abort("split_by_bps: negative ratio")
      }
      ratio_total = ratio_total + ratio
    }
    if ratio_total != BPS_TOTAL {
      abort("split_by_bps: ratios must total 10000 bps")
    }
    let base : Array[Int64] = []
    let remainder : Array[Int64] = []
    let mut assigned = 0L
    for ratio in ratios {
      let product = big_nonneg(total).mul(big_nonneg(ratio.to_int64()))
      let scale = big_nonneg(BPS_TOTAL.to_int64())
      let part = product.div(scale).to_int64()
      base.push(part)
      remainder.push(product.mod(scale).to_int64())
      assigned = assigned + part
    }
    let mut leftover = total - assigned
    while leftover > 0L {
      let mut best = 0
      for i = 1; i < count; i = i + 1 {
        if remainder[i] > remainder[best] {
          best = i
        }
      }
      base[best] = base[best] + 1L
      remainder[best] = -1L
      leftover = leftover - 1L
    }
    base
  }
}

fn group3(digits : String) -> String {
  let length = digits.length()
  if length <= 3 {
    digits
  } else {
    let mut result = ""
    let mut index = length
    while index > 0 {
      let start = if index > 3 { index - 3 } else { 0 }
      let piece = digits[start:index].to_owned()
      result = if result == "" { piece } else { piece + "," + result }
      index = start
    }
    result
  }
}

///|
pub fn format_fen(value : Int64) -> String {
  let negative = value < 0L
  let amount = abs64(value)
  let yuan = amount / 100L
  let cents = amount % 100L
  let cents_text = if cents < 10L {
    "0" + cents.to_string()
  } else {
    cents.to_string()
  }
  let body = group3(yuan.to_string()) + "." + cents_text
  if negative {
    "-" + body
  } else {
    body
  }
}

///|
pub fn format_yuan(value : Int64) -> String {
  "¥" + format_fen(value)
}

///|
pub fn format_bps(value : Int32) -> String {
  let negative = value < 0
  let magnitude = if negative { -value } else { value }
  let whole = magnitude / 100
  let fraction = magnitude % 100
  let fraction_text = if fraction < 10 {
    "0" + fraction.to_string()
  } else {
    fraction.to_string()
  }
  let body = whole.to_string() + "." + fraction_text + "%"
  if negative {
    "-" + body
  } else {
    body
  }
}

///|
pub fn format_signed_fen(value : Int64) -> String {
  if value > 0L {
    "+" + format_yuan(value)
  } else if value < 0L {
    "-" + format_yuan(-value)
  } else {
    format_yuan(0L)
  }
}

///|
pub fn format_signed_bps(value : Int32) -> String {
  if value > 0 {
    "+" + format_bps(value)
  } else {
    format_bps(value)
  }
}

///|
pub fn chinese_amount(value : Int64) -> String {
  if value < 0L {
    "负" + chinese_amount(-value)
  } else if value > MAX_FEN {
    "金额超过1亿元"
  } else if value == 0L {
    "零元整"
  } else {
    let digits = ["零", "壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖"]
    let units = ["", "拾", "佰", "仟"]
    let groups = ["", "万", "亿", "兆"]
    let yuan = value / 100L
    let jiao = ((value % 100L) / 10L).to_int()
    let fen = (value % 10L).to_int()
    let mut text = ""
    if yuan == 0L {
      text = "零"
    } else {
      let source = yuan.to_string()
      let mut group_index = 0
      let mut cursor = source.length()
      let mut pending_zero = false
      while cursor > 0 {
        let start = if cursor > 4 { cursor - 4 } else { 0 }
        let chunk = source[start:cursor].to_owned()
        let mut chunk_text = ""
        let mut zero_run = false
        let mut nonzero = false
        for i = 0; i < chunk.length(); i = i + 1 {
          let digit = chunk.unsafe_get(i).to_int() - '0'.to_int()
          let unit_index = chunk.length() - i - 1
          if digit == 0 {
            zero_run = nonzero
          } else {
            if zero_run {
              chunk_text = chunk_text + digits[0]
            }
            chunk_text = chunk_text + digits[digit] + units[unit_index]
            nonzero = true
            zero_run = false
          }
        }
        if nonzero {
          if pending_zero && !text.has_prefix(digits[0]) {
            text = digits[0] + text
          }
          text = chunk_text + groups[group_index] + text
          pending_zero = chunk.unsafe_get(0) == '0'.to_int().to_uint16()
        } else if text != "" {
          pending_zero = true
        }
        cursor = start
        group_index = group_index + 1
      }
    }
    text = text + "元"
    if jiao == 0 && fen == 0 {
      text + "整"
    } else {
      if jiao == 0 {
        text = text + "零"
      } else {
        text = text + digits[jiao] + "角"
      }
      if fen != 0 {
        text = text + digits[fen] + "分"
      }
      text
    }
  }
}
