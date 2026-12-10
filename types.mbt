///|
/// Lines/columns are one-based; offsets are zero-based UTF-16 code units.
#derive(Eq, @debug.Debug, ToJson)
pub(all) struct Position {
  line : Int32
  column : Int32
  offset : Int32
}

///|
/// Parsed context. End positions are exclusive. IDs index Document.flat_tokens.
#derive(@debug.Debug)
pub(all) struct Token {
  id : Int32
  parent_id : Int32
  kind : String
  text : String
  start : Position
  end : Position
  children : Array[Token]
}

///|
/// Immutable syntax snapshot; callers must not mutate the shared token arrays.
#derive(@debug.Debug)
pub(all) struct Document {
  source : String
  lines : Array[String]
  line_offsets : Array[Int32]
  tokens : Array[Token]
  flat_tokens : Array[Token]
  front_matter_lines : Array[String]
}

///|
/// A one-line fix. delete_count=-1 removes the complete line and its newline.
#derive(Eq, @debug.Debug, ToJson)
pub(all) struct Fix {
  line : Int32
  column : Int32
  delete_count : Int32
  insert_text : String
}

///|
/// Rule findings retain upstream IDs; a zero length means no explicit range.
#derive(Eq, @debug.Debug, ToJson)
pub(all) struct Finding {
  rule : String
  line : Int32
  column : Int32
  length : Int32
  detail : String?
  context : String?
  fix : Fix?
}

///|
#derive(Eq, @debug.Debug, ToJson)
pub(all) struct RuleInfo {
  id : String
  aliases : Array[String]
  tags : Array[String]
  description : String
}

///|
pub(all) struct Rule {
  info : RuleInfo
  check : (Document, @json.Json) -> Array[Finding]
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum LintError {
  InvalidConfig(String)
  InvalidInput(String)
  InvalidFinding(String)
  InvalidFix(String)
  Conflict(String)
}

///|
#derive(Eq, @debug.Debug, ToJson)
pub(all) struct TextEdit {
  offset : Int32
  length : Int32
  content : String
}

///|
#derive(@debug.Debug)
pub(all) struct FixResult {
  source : String
  edits : Array[TextEdit]
  applied : Int32
  skipped : Int32
}

///|
#derive(@debug.Debug, ToJson)
pub(all) struct LintReport {
  findings : Array[Finding]
  severities : Map[String, String]
}
