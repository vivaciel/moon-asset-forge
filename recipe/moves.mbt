///|
/// Resolve sparse corrections after the rule (including mix and seed)
/// has run once. Followers carry the same world translation as the leader.
fn apply_moves(
  source : Obj,
  items : Array[RoutedSlot],
  calls : Map[String, Obj],
  edits : Array[Json],
  warnings : Array[String],
) -> Obj raise {
  let moves : Obj = Map([])
  guard source.contains("moves") else { return moves }
  for entry in arr(source, "moves", "plan") {
    let change = obj(entry, "move", "id position offset")
    let id = str(change, "id", "move")
    guard id.split("/").collect() is [batch, key] &&
      key != "" &&
      calls.get(batch.to_owned()) is Some(call) &&
      !call.contains("follow") else {
      raise @forge.Invalid("moves: expected a leader BATCH/KEY, got " + id)
    }
    guard !moves.contains(id) &&
      change.contains("position") != change.contains("offset") else {
      raise @forge.Invalid(
        id + ": expected one unique move with exactly one position or offset",
      )
    }
    moves[id] = entry
  }
  let shifts = Map([])
  for i, input in items {
    let { batch, item, .. } = input
    let leader = if calls[batch].get("follow") is Some(String(name)) {
      name
    } else {
      batch
    }
    let id = leader + "/" + item.key
    guard moves.get(id) is Some(Object(row)) else { continue }
    let p = item.pose.position
    let target = if leader == batch {
      let position = if row.get("position") is Some(to) {
        @forge.vector(to, id + ".position", -1.0e12, 1.0e12)
      } else {
        p.plus(@forge.vector(row["offset"], id + ".offset", -1.0e12, 1.0e12))
      }
      shifts[id] = position.plus(p.times(-1))
      position
    } else {
      p.plus(shifts[id])
    }
    let pose = { ..item.pose, position: target, }
    items[i] = { ..input, item: { ..item, pose, }, }
  }
  for id, _ in moves {
    if !shifts.contains(id) {
      raise @forge.Invalid("moves: missing leader " + id)
    }
  }
  for edit in edits {
    let id = str(obj(edit, "edit", ""), "id", "edit")
    guard id.split("/").take(2).collect() is [batch, key] &&
      calls.get(batch.to_owned()) is Some(call) else {
      continue
    }
    let leader = if call.get("follow") is Some(String(name)) {
      name
    } else {
      batch.to_owned()
    }
    let root = leader + "/" + key.to_owned()
    if moves.contains(root) {
      warnings.push(
        "moves: existing edit " +
        id +
        " follows correction " +
        root +
        ", verify in world space",
      )
    }
  }
  moves
}
