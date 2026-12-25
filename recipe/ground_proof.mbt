///|
/// Store evidence only for the edited paths. The input to sample_plan is
/// the same source as world_plan, before terrain or zone-local translation.
pub fn Project::ground_facts(
  self : Project,
  snapshots : Array[Json],
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  let facts : Obj = Map([])
  guard input is Object(doc) && doc.contains("land") else {
    return Json::object(facts)
  }
  let targets : Map[String, Array[String]] = Map([])
  for snapshot in snapshots {
    for change in validate_preservation(obj(snapshot, "snapshot", "")) {
      let id = str(obj(change, "change", ""), "id", "change")
      let root = id.split("/").take(2).collect().join("/")
      let group = targets.get_or_default(root, [])
      group.push(id)
      targets[root] = group
    }
  }
  let sample = self.sample_plan(input, book)
  guard sample.land is Some(field) else {
    raise @forge.Invalid("expected terrain")
  }
  let absolute = field.names("absolute", sample.calls)
  let surface = field.surface
  // Capture the selected pose before adding height. Subtracting the
  // sampled height again would lose precision on non-zero offsets.
  let selected : Array[RoutedSlot] = []
  ignore(
    field.place(sample.items, sample.calls, capture=row => {
      if targets.contains(row.batch + "/" + row.item.key) {
        selected.push(row)
      }
    }),
  )
  for input in selected {
    let root = input.batch + "/" + input.item.key
    guard targets.get(root) is Some(ids) &&
      !absolute.contains(input.batch) &&
      !sample.calls[input.batch].contains("follow") else {
      continue
    }
    let p = input.item.pose.position
    let evidence : Json = {
      "anchor": {
        "method": "land-triangles@1",
        "root": root,
        "asset": input.asset,
        "seed": input.branch,
        "pose": transform_json(input.item.pose),
        "move": value(field.moves, root),
        "origin": surface.origin.to_json(),
        "extent": [surface.width, surface.depth],
        "cells": [surface.nx, surface.nz],
      },
      "height": surface.height(p.x, p.z),
    }
    for id in ids {
      facts[id] = evidence
    }
  }
  Json::object(facts)
}

///|
/// Derive a working copy. Immutable adoption rounds keep their original
/// witnesses. The separately sealed baseline travels with the new record.
pub fn align_ground(
  snapshots : Array[Json],
  facts : Json,
  require_all~ : Bool = true,
) -> (Array[Json], Array[Json]) raise {
  let active = obj(facts, "ground baseline", "")
  let evidence = []
  let adjusted = []
  let seen = Map([])
  for snapshot in snapshots {
    let copy = obj(snapshot, "snapshot", "").copy()
    let original = params(copy, "ground", "snapshot")
    let changes = []
    for change in validate_preservation(copy) {
      let row = obj(change, "change", "").copy()
      let id = str(row, "id", "change")
      if !require_all && !active.contains(id) {
        changes.push(change)
        continue
      }
      guard original.get(id) is Some(Object(old)) &&
        active.get(id) is Some(Object(next)) else {
        raise @forge.Invalid(
          id +
          ": --follow-ground needs recorded automatic grounding on a leader in both plans (no absolute or follow)",
        )
      }
      guard old.get("anchor") is Some(Object(anchor)) &&
        old.get("anchor") == next.get("anchor") &&
        anchor.get("method") == Some("land-triangles@1") &&
        anchor.get("pose") is Some(Object(pose)) &&
        anchor.get("root") ==
        Some(Json::string(id.split("/").take(2).collect().join("/"))) else {
        raise @forge.Invalid(
          id +
          ": changed pre-ground pose, binding, seed, correction or terrain grid",
        )
      }
      let p = @forge.vector(value(pose, "position"), id, -1.0e12, 1.0e12)
      let a = @forge.number(value(old, "height"), id, -1.0e12, 1.0e12)
      let b = @forge.number(value(next, "height"), id, -1.0e12, 1.0e12)
      let before = params(row, "before", id).copy()
      let poses = arr(before, "poses", id)
      let items = read_slots(poses, "ground.poses")
      let root = items[items.length() - 1].pose.position
      if (p.x - root.x).abs() > 1.0e-6 ||
        (p.z - root.z).abs() > 1.0e-6 ||
        (p.y + a - root.y).abs() > 1.0e-6 {
        raise @forge.Invalid(
          id + ": ground proof does not match recorded position",
        )
      }
      let shifted : Array[Json] = []
      for i, item in items {
        let point = item.pose.position
        let transformed = obj(poses[i], "pose", "").copy()
        transformed["position"] = [point.x, point.y + (b - a), point.z]
        shifted.push(Json::object(transformed))
      }
      before["poses"] = Json::array(shifted)
      row["before"] = Json::object(before)
      changes.push(Json::object(row))
      if !seen.contains(id) {
        seen[id] = true
        let proof : Json = {
          "id": id,
          "xz": [p.x, p.z],
          "offset": p.y,
          "oldGround": a,
          "newGround": b,
          "oldY": items[0].pose.position.y,
          "newY": items[0].pose.position.y + (b - a),
          "deltaY": b - a,
        }
        evidence.push(proof)
      }
    }
    copy["changes"] = Json::array(changes)
    let effective = original.copy()
    for id, _ in original {
      if active.get(id) is Some(fact) {
        effective[id] = fact
      }
    }
    copy["ground"] = Json::object(effective)
    adjusted.push(Json::object(copy))
  }
  if seen.length() != active.length() {
    raise @forge.Invalid("unmatched ground baseline")
  }
  (adjusted, evidence)
}
