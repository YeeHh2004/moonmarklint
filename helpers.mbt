///|
fn tokens_of(doc : Document, types : Array[String]) -> Array[Token] {
  doc.flat_tokens.filter(t => types.contains(t.kind))
}

///|
fn parent_of_type(
  doc : Document,
  token : Token,
  types : Array[String],
) -> Token? {
  let mut id = token.parent_id
  for _ in 0..<1024 {
    if id < 0 || id >= doc.flat_tokens.length() {
      return None
    }
    let parent = doc.flat_tokens[id]
    if types.contains(parent.kind) {
      return Some(parent)
    }
    id = parent.parent_id
  }
  None
}

///|
fn option_bool(options : @json.Json, key : String, fallback : Bool) -> Bool {
  match options {
    Object(m) =>
      match m.get(key) {
        Some(True) => true
        Some(False) => false
        _ => fallback
      }
    _ => fallback
  }
}

///|
fn option_int(options : @json.Json, key : String, fallback : Int32) -> Int32 {
  match options {
    Object(m) =>
      match m.get(key) {
        Some(Number(n, ..)) => n.to_int()
        _ => fallback
      }
    _ => fallback
  }
}

///|
fn option_string(
  options : @json.Json,
  key : String,
  fallback : String,
) -> String {
  match options {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => s
        _ => fallback
      }
    _ => fallback
  }
}

///|
fn option_strings(options : @json.Json, key : String) -> Array[String] {
  match options {
    Object(m) =>
      match m.get(key) {
        Some(Array(items)) =>
          items.filter_map(v => {
            match v {
              String(s) => Some(s)
              _ => None
            }
          })
        _ => []
      }
    _ => []
  }
}
