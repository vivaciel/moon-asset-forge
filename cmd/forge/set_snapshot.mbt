///|
/// JSON equality ignores object insertion order, but array order includes
/// layout traversal and the complete ordered match list. Preserve it.
fn set_ordered(value : Json) -> Json {
  match value {
    Object(fields) => {
      let keys = fields.keys().collect()
      keys.sort()
      let out : @core.Params = Map([])
      for key in keys {
        out[key] = set_ordered(fields[key])
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(set_ordered))
    _ => value
  }
}

///|
fn snapshot_digest(value : Json) -> String {
  let data = @utf8.encode(set_ordered(value).stringify(escape_slash=false))
  @crypto.bytes_to_hex_string(@crypto.sha256(data))
}

///|
/// Fingerprint the same full v1 evidence rebuilt by locate_request. Keep
/// editable source files separate; sets are disposable stale-input guards.
fn compact_set(full : Json) -> Json raise {
  guard full is Object(fields) else {
    raise @core.Invalid("expected a set snapshot")
  }
  let digest = snapshot_digest(full)
  let saved : Json = {
    "format": 2,
    "file": fields["file"],
    "query": fields["query"],
    "labels": fields["labels"],
    "ids": fields["ids"],
    "sha256": digest,
  }
  if saved is Object(m) && fields.get("zone") is Some(key) {
    m["zone"] = key
  }
  saved
}

///|
test "set keys are order independent, but traversal order and actual scene state are pinned" {
  let full : @core.Params = {
    "file": "scene.json",
    "query": { "text": "seat" },
    "labels": Json::null(),
    "ids": ["a", "b"],
    "layout": [{ "id": "a", "seed": 1 }, { "id": "b", "seed": 2 }],
  }
  let expected = compact_set(Json::object(full))
  full["layout"] = [{ "seed": 1, "id": "a" }, { "seed": 2, "id": "b" }]
  assert_true(compact_set(Json::object(full)) == expected)
  full["layout"] = [{ "id": "b", "seed": 2 }, { "id": "a", "seed": 1 }]
  assert_true(compact_set(Json::object(full)) != expected)
  full["layout"] = [{ "id": "a", "seed": 1 }, { "id": "b", "seed": 3 }]
  assert_true(compact_set(Json::object(full)) != expected)
}
