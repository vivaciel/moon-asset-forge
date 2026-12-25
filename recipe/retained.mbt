///|
priv struct RetainedValue {
  round : Int32
  field : PreservedField
  state : Json
  baseline : Obj
}

///|
/// Check the last accepted value of *each* field in the actual final tree.
/// A later parent edit must not silently invalidate a previous descendant.
pub fn Project::verify_retained(
  self : Project,
  snapshots : Array[Json],
  input : Json,
  book : @forge.Catalog,
  plan? : WorldPlan,
) -> Json raise {
  let expected : Map[String, Map[String, Array[RetainedValue]]] = Map([])
  for i, snapshot in snapshots {
    let record = obj(snapshot, "snapshot", "")
    for change in validate_preservation(record) {
      let row = obj(change, "change", "")
      let id = str(row, "id", "change")
      let before = params(row, "before", id)
      let after = params(row, "adopted", id)
      let fields = expected.get_or_default(id, Map([]))
      for
        f in changed_fields(
          params(before, "edit", id),
          params(after, "edit", id),
        ) {
        let path : Json = [f.child, f.key]
        let key = path.stringify()
        let values = fields.get_or_default(key, [])
        values.push({
          round: i + 1,
          field: f,
          state: f.state(after),
          baseline: before,
        })
        fields[key] = values
      }
      expected[id] = fields
    }
  }
  let sources = preservation_sources(input)
  let issues : Array[Json] = []
  // A field applies from the round that wrote it up to its next write.
  // Mark intervals of mismatches in one pass over the actual scene. Never
  // infer a checkpoint from one matching field or from the input filename.
  let end = snapshots.length() + 1
  let blocked = FixedArray::make(end + 1, 0)
  fn block(start : Int32, stop : Int32) -> Unit {
    blocked[start] += 1
    blocked[stop] -= 1
  }
  fn missing(id : String) -> Unit {
    for _, values in expected[id] {
      block(values[0].round, end)
    }
    issues.push({ "kind": "missing", "id": id })
  }
  let mut verified = 0
  fn check(id : String, view : Evidence) -> Unit raise {
    guard view.nodes.get(id) is Some(node) else {
      missing(id)
      return
    }
    let actual = view.witness(node, sources)
    for _, values in expected[id] {
      let field = values[0].field
      let got = field.state(actual)
      for i, item in values {
        let drift = witness_change(item.baseline, actual)
        let state = item.state
        let mismatch = drift is Some(_) || got != state
        if mismatch {
          block(
            item.round,
            if i + 1 < values.length() {
              values[i + 1].round
            } else {
              end
            },
          )
        }
        guard i + 1 == values.length() else { continue }
        if mismatch {
          issues.push({
            "kind": drift.unwrap_or("field"),
            "id": id,
            "field": field.key,
            "child": field.child,
            "expected": state,
            "actual": got,
          })
        } else {
          verified += 1
        }
      }
    }
  }
  if plan is Some(p) {
    let owners = plan_index(p)
    let zones : Map[String, Array[String]] = Map([])
    for id, _ in expected {
      guard id.split("/").take(2).collect() is [a, b] &&
        owners.get(a.to_owned() + "/" + b.to_owned()) is Some(zone) else {
        missing(id)
        continue
      }
      let group = zones.get_or_default(zone, [])
      group.push(id)
      zones[zone] = group
    }
    for zone in World::new(p.world).zones {
      guard zones.get(zone.id) is Some(ids) else { continue }
      let scene = audit_zone(
        zone,
        Map([]),
        name => {
          guard p.recipes.get(name) is Some(raw) else {
            raise @forge.Invalid("missing planned template " + name)
          }
          (raw, self.expand(raw))
        },
        book,
      ).evidence()
      for id in ids {
        check(id, scene)
      }
    }
  } else {
    let scene = self.edit_evidence(input, book)
    for id, _ in expected {
      check(id, scene)
    }
  }
  let mut prefix = 0
  let mut failures = 0
  for round in 1..<end {
    failures += blocked[round]
    if failures == 0 {
      prefix = round
    }
  }
  {
    "matchedRounds": prefix,
    "ok": issues.is_empty(),
    "verified": verified,
    "issues": issues,
    "targets": expected.length(),
  }
}
