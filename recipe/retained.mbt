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
  self.check_fields(snapshots, input, book, plan, [])
}

///|
fn Project::check_fields(
  self : Project,
  snapshots : Array[Json],
  input : Json,
  book : @forge.Catalog,
  plan : WorldPlan?,
  checkpoints : Array[Map[String, Int32]],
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
  fn missing(id : String) -> Unit {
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
      // Check the actual value once. A newer matching write supersedes
      // only older writes to this exact (instance, child rule, option).
      if !checkpoints.is_empty() {
        let mut matched = 0
        for item in values {
          if witness_change(item.baseline, actual) is Some(_) {
            break
          }
          if item.state == got {
            matched = item.round
          }
        }
        for item in values {
          if item.round <= matched {
            checkpoints[item.round - 1][field.address(id)] = matched
          }
        }
      }
      let item = values[values.length() - 1]
      let drift = witness_change(item.baseline, actual)
      let state = item.state
      if drift is Some(_) || got != state {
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
  {
    "ok": issues.is_empty(),
    "verified": verified,
    "issues": issues,
    "targets": expected.length(),
  }
}

///|
fn PreservedField::address(self : PreservedField, id : String) -> String {
  let path : Json = [id, self.child, self.key]
  path.stringify()
}

///|
/// Produce a transient delta containing only outstanding writes. Never
/// mutate stored snapshots or change the final verification target.
fn outstanding(
  snapshot : Json,
  matched : Map[String, Int32],
) -> (Json, Array[Json]) raise {
  let result = obj(snapshot, "snapshot", "").copy()
  let remaining = []
  let checked : Array[Json] = []
  for change in validate_preservation(result) {
    let row = obj(change, "change", "").copy()
    let id = str(row, "id", "change")
    let old = params(row, "before", id)
    let adopted = params(row, "adopted", id).copy()
    let before = params(old, "edit", id)
    let patch = params(adopted, "edit", id).copy()
    let effective = params(adopted, "params", id).copy()
    for f in changed_fields(before, patch) {
      if matched.get(f.address(id)) is Some(round) {
        checked.push({
          "id": id,
          "child": f.child,
          "field": f.key,
          "matchedRound": round,
        })
        f.put(patch, before)
        f.put(effective, params(old, "params", id))
      }
    }
    if patch != before {
      adopted["params"] = Json::object(effective)
      adopted["edit"] = Json::object(patch)
      row["adopted"] = Json::object(adopted)
      remaining.push(Json::object(row))
    }
  }
  result["changes"] = Json::array(remaining)
  result["targets"] = Json::number(remaining.length().to_double())
  (Json::object(result), checked)
}

///|
/// Compute checkpoints from the unmodified input, including when zones
/// were regenerated independently. Recheck every retained field at the end.
pub fn Project::replay_edits(
  self : Project,
  snapshots : Array[Json],
  source : Json,
  book : @forge.Catalog,
  world~ : Bool,
) -> (Json, WorldPlan?, @forge.Params) raise {
  guard !snapshots.is_empty() else { raise @forge.Invalid("no snapshots") }
  let format = if world { "world-preserve@1" } else { "recipe-preserve@1" }
  for snapshot in snapshots {
    guard snapshot is Object(m) &&
      m.get("format") == Some(Json::string(format)) &&
      m.get("issues") == Some([]) &&
      m.get("changes") is Some(Array([_, ..])) else {
      raise @forge.Invalid("expected nonempty valid " + format)
    }
  }
  let mut input = source
  let mut plan = None
  let reports : Array[Json] = []
  let mut conflicts = 0
  let mut prefix = 0
  let matched = snapshots.map(_ => Map([]))
  if snapshots.length() > 1 {
    if world {
      plan = Some(self.world_plan(input, book))
    }
    ignore(self.check_fields(snapshots, input, book, plan, matched))
  }
  for i, snapshot in snapshots {
    let (pending, checked) = outstanding(snapshot, matched[i])
    if pending is Object(m) && m.get("targets") == Some(0) {
      if i == prefix {
        prefix += 1
      }
      reports.push({
        "status": "checkpoint",
        "matched": checked,
        "applied": 0,
        "conflicts": 0,
      })
      continue
    }
    let report = if world {
      let replay = self.preserve_world(pending, input, book)
      input = replay.input
      plan = Some(replay.plan)
      replay.report
    } else {
      let (next, result) = self.preserve_recipe(pending, input, book)
      input = next
      result
    }
    guard report is Object(r) && r.get("conflicts") is Some(Number(n, ..)) else {
      raise @forge.Invalid("invalid replay result")
    }
    r["matched"] = Json::array(checked)
    reports.push(report)
    conflicts += n.to_int()
  }
  let retained = self.verify_retained(snapshots, input, book, plan?)
  guard retained is Object(check) &&
    check.get("issues") is Some(Array(problems)) else {
    raise @forge.Invalid("invalid record verification")
  }
  if conflicts == 0 {
    conflicts = problems.length()
  }
  (
    input,
    plan,
    {
      "matchedRounds": prefix,
      "verifiedFields": check["verified"],
      "conflicts": conflicts,
      "rounds": reports,
      "verification": retained,
    },
  )
}
