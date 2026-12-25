///|
/// One road with a blocked centre. No project-specific files are needed.
fn land_example() -> Json {
  {
    "format": 1,
    "seed": 320,
    "zones": { "width": 32, "depth": 16, "rows": 2, "columns": 2 },
    "land": {
      "terrain": "hills",
      "step": 2,
      "blocks": [[14, 6, 18, 10]],
      "roads": [{ "id": "link", "points": [[1, 7], [31, 7]] }],
      "protect": ["avenue"],
      "gap": 0.25,
    },
    "assets": [{ "id": "pine", "source": "forge/tree@1.0.0" }],
    "scene": [
      {
        "id": "west",
        "asset": "pine",
        "rule": "forge/field@1",
        "width": 16,
        "depth": 16,
      },
      {
        "id": "east",
        "asset": "pine",
        "rule": "forge/field@1",
        "width": 16,
        "depth": 16,
        "position": [16, 0, 0],
        "override": { "crownColor": [201, 143, 77] },
      },
      {
        "id": "avenue",
        "asset": "pine",
        "slots": [{ "key": "gate", "position": [16, 0, 14] }],
      },
    ],
  }
}

///|
fn land_flags(args : ArrayView[String]) -> Json raise {
  let flags : @core.Params = Map([])
  let mut i = 0
  while i < args.length() {
    let flag = args[i]
    guard flag.has_prefix("--") else {
      raise @core.Invalid("unexpected land argument " + flag)
    }
    let key = flag[2:].to_owned()
    if flags.contains(key) {
      raise @core.Invalid("duplicate option " + flag)
    }
    i += 1
    let count = match key {
      "skipped" => 0
      "road" | "id" | "batch" | "status" | "offset" | "limit" => 1
      "point" => 2
      "near" => 3
      _ => raise @core.Invalid("unknown land option " + flag)
    }
    guard i + count <= args.length() else {
      raise @core.Invalid("missing value for " + flag)
    }
    flags[key] = match key {
      "skipped" => true
      "road" | "id" | "batch" | "status" => Json::string(args[i])
      "offset" | "limit" => @json.parse(args[i])
      _ => Json::array(args[i:i + count].to_owned().map(v => @json.parse(v)))
    }
    i += count
  }
  Json::object(flags)
}
