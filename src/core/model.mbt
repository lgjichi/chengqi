///|
pub struct Span {
  line : Int32
  column : Int32
}

///|
pub fn Span::new(line : Int32, column : Int32) -> Span {
  { line, column }
}

///|
pub enum Severity {
  Error
  Warning
}

///|
pub struct Diagnostic {
  code : String
  severity : Severity
  line : Int32
  column : Int32
  message : String
  suggestion : String
}

///|
pub enum TaxMode {
  Inclusive
  Exclusive
}

///|
pub enum Adjustment {
  None
  Percent(Int32)
  FixedFen(Int64)
}

///|
pub struct Header {
  project : String
  client : String
  version : String
  currency : String
  tax_bps : Int32
  tax_mode : TaxMode
  target_margin_bps : Int32
  daily_cost_fen : Int64
  adjustment : Adjustment
}

///|
pub struct Deliverable {
  name : String
  days : Int32
  price_fen : Int64
  outsource_fen : Int64
  line : Int32
}

///|
pub struct Payment {
  name : String
  ratio_bps : Int32
  day : Int32
  line : Int32
}

///|
pub struct Payout {
  name : String
  amount_fen : Int64
  day : Int32
  line : Int32
}

///|
pub struct Deal {
  header : Header
  deliverables : Array[Deliverable]
  payments : Array[Payment]
  payouts : Array[Payout]
}

///|
pub struct Scenario {
  discount_bps : Int32
  tax_mode : TaxMode?
  upfront_bps : Int32?
  daily_cost_fen : Int64?
}

///|
pub fn Scenario::identity() -> Scenario {
  { discount_bps: 10000, tax_mode: None, upfront_bps: None, daily_cost_fen: None }
}

///|
pub enum CashKind {
  Receipt
  Outsource
  Tax
}

///|
pub struct CashEvent {
  day : Int32
  label : String
  kind : CashKind
  amount_fen : Int64
  balance_fen : Int64
}

///|
pub struct Risk {
  code : String
  severity : Severity
  message : String
}

///|
pub struct Ledger {
  quote_fen : Int64
  untaxed_fen : Int64
  tax_fen : Int64
  labor_fen : Int64
  outsource_fen : Int64
  total_cost_fen : Int64
  profit_fen : Int64
  margin_bps : Int32
  target_margin_bps : Int32
  total_days : Int32
  effective_daily_fen : Int64
  max_gap_fen : Int64
  terminal_cash_fen : Int64
  events : Array[CashEvent]
  risks : Array[Risk]
}

///|
pub struct EngineResult {
  diagnostics : Array[Diagnostic]
  deal : Deal?
  ledger : Ledger?
}

///|
pub enum ChangeKind {
  Added
  Removed
  Changed
}

///|
pub struct Change {
  group : String
  kind : ChangeKind
  label : String
  before : String
  after : String
}

///|
pub struct DiffReport {
  changes : Array[Change]
  quote_delta_fen : Int64
  profit_delta_fen : Int64
  margin_delta_bps : Int32
  gap_delta_fen : Int64
}
