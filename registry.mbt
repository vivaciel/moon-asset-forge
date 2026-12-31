///|
#derive(Debug)
pub(all) suberror Invalid {
  Invalid(String)
}

///|
pub type Params = Map[String, Json]

///|
pub(all) enum Kind {
  Numeric(Double, Double)
  Count(Int32, Int32)
  Flag
  RGB
  Structured(String, (Json, String) -> Unit raise)
}

///|
pub(all) struct Field {
  kind : Kind
  fallback : Json
  help : String
  appearance : Bool
}

///|
pub fn field(
  kind : Kind,
  fallback : Json,
  help : String,
  appearance~ : Bool = false,
) -> Field {
  { kind, fallback, help, appearance, }
}

///|
pub fn number(
  value : Json,
  path : String,
  low : Double,
  high : Double,
) -> Double raise {
  match value {
    Number(n, ..) if n.is_finite() && n >= low && n <= high => n
    _ => raise Invalid("\{path}: expected number in [\{low}, \{high}]")
  }
}

///|
pub fn vector(
  value : Json,
  path : String,
  low : Double,
  high : Double,
) -> Vec raise {
  match value {
    Array([a, b, c]) =>
      vec(
        number(a, path + "[0]", low, high),
        number(b, path + "[1]", low, high),
        number(c, path + "[2]", low, high),
      )
    _ => raise Invalid("\{path}: expected three numbers")
  }
}

///|
pub fn num(p : Params, key : String) -> Double {
  match p.get(key) {
    Some(Number(n, ..)) => n
    _ => abort("missing numeric field " + key)
  }
}

///|
pub fn color(p : Params, key : String) -> Vec {
  match p.get(key) {
    Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) => vec(r, g, b)
    _ => abort("missing RGB field " + key)
  }
}

///|
pub(all) struct Footprint {
  size : Vec?
  radius : Double?
  // Optional geometric envelope above a circular base, along anchored +Y.
  // It is independent of horizontal rule spacing and strict slot identity.
  cylinder_height : Double?
  anchor : Vec
}

///|
pub fn footprint(
  size? : Vec,
  radius? : Double,
  cylinder_height? : Double,
  anchor~ : Vec = vec(0, 0, 0),
) -> Footprint {
  { size, radius, cylinder_height, anchor, }
}

///|
pub(all) struct Area {
  width : Double
  depth : Double
}

///|
pub(all) struct Placement {
  key : String
  pose : Transform
}

///|
pub(all) struct Plan {
  placements : Array[Placement]
  warnings : Array[String]
}

///|
pub(all) enum Algorithm {
  Component(String, (Call, Params) -> Part raise)
  Spatial(String, Json, (Space, Footprint, Params, Int32) -> Plan raise)
  Generator((Params) -> Footprint raise, (Params, Int32) -> Mesh raise)
  Rule((Area, Footprint, Params, Int32) -> Plan raise)
}

///|
pub(all) struct Entry {
  id : String
  purpose : String
  tags : Array[String]
  contract : String
  fields : Map[String, Field]
  algorithm : Algorithm
}

///|
pub type Catalog = Map[String, Entry]

///|
pub fn register(book : Catalog, entry : Entry) -> Unit raise {
  if book.contains(entry.id) {
    raise Invalid("duplicate entry: " + entry.id)
  }
  ignore(entry.resolve({}, entry.id))
  book[entry.id] = entry
}

///|
pub fn lookup(book : Catalog, id : String, path : String) -> Entry raise {
  guard book.get(id) is Some(entry) else {
    raise Invalid("\{path}: missing exact version \{id}")
  }
  entry
}

///|
/// Only fields declared RGB accept a swatch. Leave asset names, tags and
/// arbitrary structured generator inputs alone. The runtime always gets RGB.
fn swatch(text : String, path : String) -> Json raise {
  let start = if text.has_prefix("#") { 1 } else { 0 }
  let hint = path + ": 颜色用 [R,G,B] 或六位色值 #RRGGBB"
  guard text.length() == start + 6 else { raise Invalid(hint) }
  fn digit(i : Int32) -> Int32 raise {
    let c = text[start + i].to_int()
    match c {
      48..<=57 => c - 48
      65..<=70 => c - 55
      97..<=102 => c - 87
      _ => raise Invalid(hint)
    }
  }
  Json::array(
    Array::makei(3, i => {
      Json::number((digit(i * 2) * 16 + digit(i * 2 + 1)).to_double())
    }),
  )
}

///|
pub fn Entry::resolve(
  self : Entry,
  input : Params,
  path : String,
  override_only~ : Bool = false,
) -> Params raise {
  let result : Params = Map([])
  for key, v in self.fields {
    if !override_only {
      // Optional numbers, counts and flags stay absent during replay.
      // Explicit values, including null, still pass through validation.
      if !(v.fallback is Null &&
        (v.kind is Numeric(_, _) || v.kind is Count(_, _) || v.kind is Flag)) {
        result[key] = v.fallback
      }
    }
  }
  for key, value in input {
    result[key] = value
  }
  for key, value in result {
    let at = path + "." + key
    guard self.fields.get(key) is Some(spec) else {
      raise Invalid(at + ": unknown field for " + self.id)
    }
    if override_only && !spec.appearance {
      raise Invalid(at + ": cannot override layout parameter")
    }
    match spec.kind {
      Numeric(lo, hi) => ignore(number(value, at, lo, hi))
      Count(lo, hi) => {
        let n = number(value, at, lo.to_double(), hi.to_double())
        if n != n.floor() {
          raise Invalid(at + ": expected integer")
        }
      }
      RGB =>
        if value is String(text) {
          result[key] = swatch(text, at)
        } else {
          ignore(vector(value, at, 0, 255))
        }
      Structured(_, validate) => validate(value, at)
      Flag =>
        if !(value is True || value is False) {
          raise Invalid(at + ": expected boolean")
        }
    }
  }
  result
}

///|
pub fn Entry::describe(self : Entry, full~ : Bool = false) -> Json {
  let kind = match self.algorithm {
    Component(_, _) => "component"
    Spatial(_, _, _) => "rule"
    Generator(_, _) => "generator"
    Rule(_) => "rule"
  }
  let info : Params = {
    "id": self.id,
    "kind": kind,
    "purpose": self.purpose,
    "tags": self.tags,
    "contract": self.contract,
  }
  if full {
    match self.algorithm {
      Component(origin, _) | Spatial(origin, _, _) =>
        info["implementation"] = Json::string(origin)
      _ => ()
    }
    let specs : Params = Map([])
    for name, spec in self.fields {
      let t = match spec.kind {
        Numeric(a, b) => "number [\{a}, \{b}]"
        Count(a, b) => "integer [\{a}, \{b}]"
        Flag => "boolean"
        RGB => "RGB [0, 255] or #RRGGBB"
        Structured(label, _) => label
      }
      specs[name] = {
        "type": t,
        "default": spec.fallback,
        "help": spec.help,
        "overridable": spec.appearance,
        "instanceEdit": match self.algorithm {
          Generator(_, _) =>
            if spec.appearance {
              "appearance"
            } else {
              "requires unchanged footprint and anchor"
            }
          Component(_, _) => "rebuild component and check slot"
          Rule(_) | Spatial(_, _, _) => "rule parameter"
        },
      }
    }
    info["params"] = Json::object(specs)
    info["example"] = match self.algorithm {
      Component(_, _) =>
        {
          "format": 1,
          "seed": 42,
          "assets": [{ "id": "unit", "source": self.id }],
          "scene": [{ "id": "sample", "asset": "unit" }],
        }
      Generator(_, _) => { "id": "unit", "source": self.id }
      Spatial(_, example, _) => example
      Rule(_) =>
        {
          "id": "group",
          "asset": "unit",
          "rule": self.id,
          "width": 1,
          "depth": 1,
        }
    }
  }
  Json::object(info)
}

///|
/// v1: FNV-style UTF-16 fold followed by a 32-bit avalanche.
pub fn derive_seed(seed : Int32, key : String) -> Int32 {
  let mut h = seed ^ 0x12345678
  for i in 0..<key.length() {
    h = (h ^ key[i].to_int()) * 16777619
  }
  h = (h ^ (h >> 16)) * 0x45d9f3b
  h = (h ^ (h >> 16)) * 0x45d9f3b
  (h ^ (h >> 16)) & 0x7fffffff
}

///|
pub fn sample(seed : Int32, key : String) -> Double {
  derive_seed(seed, key).to_double() / 2147483648.0
}

///|
/// Validate the complete candidate, then recompute its layout contract.
/// Shape changes are legal only if every layout input stays identical.
pub fn Entry::refine(
  self : Entry,
  base : Params,
  patch : Params,
  path : String,
  expected : Footprint,
) -> Params raise {
  self.refine_measured(base, patch, path, expected).0
}

///|
/// Return the exact envelope from validating the edited instance. A cylinder's
/// height can change while its horizontal layout radius remains unchanged.
pub fn Entry::refine_measured(
  self : Entry,
  base : Params,
  patch : Params,
  path : String,
  expected : Footprint,
) -> (Params, Footprint) raise {
  if patch.is_empty() {
    return (base, expected)
  }
  let config = base.copy()
  for k, v in patch {
    config[k] = v
  }
  let next = self.resolve(config, path)
  guard self.algorithm is Generator(describe, _) else {
    raise Invalid(path + ": expected generator")
  }
  let actual = describe(next) catch {
    Invalid(msg) => raise Invalid(path + ": " + msg)
    e => raise e
  }
  actual.check(path)
  if actual.size != expected.size ||
    actual.radius != expected.radius ||
    actual.anchor != expected.anchor {
    // A patch may combine several inherited edits and new values. Only
    // name a single input when it is unambiguous. Always report the actual
    // layout differences, independent of parameter names and map order.
    let at = if patch.length() == 1 {
      path + "." + patch.keys().next().unwrap()
    } else {
      path
    }
    let differences : Array[String] = []
    if actual.radius != expected.radius {
      fn radius(b : Footprint) -> String {
        b.radius.map(r => r.to_string()).unwrap_or("none")
      }
      differences.push("radius " + radius(expected) + " -> " + radius(actual))
    }
    if actual.size != expected.size {
      fn size(b : Footprint) -> String {
        b.size.map(v => v.to_json().stringify()).unwrap_or("none")
      }
      differences.push("size " + size(expected) + " -> " + size(actual))
    }
    if actual.anchor != expected.anchor {
      differences.push(
        "anchor " +
        expected.anchor.to_json().stringify() +
        " -> " +
        actual.anchor.to_json().stringify(),
      )
    }
    raise Invalid(
      at +
      ": changes footprint or anchor (" +
      differences.join(", ") +
      "). Keep the original footprint or use a separately placed asset.",
    )
  }
  (next, actual)
}
