///|
/// Carry only explicit edits across two independently generated recipes.
/// Validate the final tree too: a parent override can move or replace a
/// child. Ambiguous existing overrides are never overwritten.
pub fn Scene::reapply(
  self : Scene,
  regenerated : Scene,
  raw : Json,
) -> Json raise {
  if self.overrides.is_empty() {
    raise @forge.Invalid("no edits to reapply")
  }
  let changes : Array[Json] = []
  let targets : Map[String, Node] = Map([])
  for n in regenerated.nodes {
    targets[n.id] = n
  }
  for n in self.nodes {
    guard self.overrides.get(n.id) is Some(patch) else { continue }
    guard targets.get(n.id) is Some(candidate) else {
      raise @forge.Invalid(n.id + ": stale target in regenerated scene")
    }
    if n.asset != candidate.asset ||
      n.parent != candidate.parent ||
      self.mount_chain(n.id) != regenerated.mount_chain(n.id) ||
      self.node_source(n) != regenerated.node_source(candidate) {
      raise @forge.Invalid(n.id + ": target changed in regenerated scene")
    }
    if regenerated.overrides.get(n.id) is Some(other) && patch != other {
      raise @forge.Invalid(
        n.id + ": conflicting explicit edits, merge manually",
      )
    }
    changes.push({ "id": n.id, "asset": n.asset, "params": Json::object(patch) })
  }
  merge_edits(raw, changes)
}

///|
pub fn Scene::check_reapplied(self : Scene, next : Scene) -> Unit raise {
  let targets : Map[String, Node] = Map([])
  for n in next.nodes {
    targets[n.id] = n
  }
  for n in self.nodes {
    guard self.overrides.get(n.id) is Some(patch) else { continue }
    guard targets.get(n.id) is Some(candidate) &&
      candidate.asset == n.asset &&
      candidate.parent == n.parent &&
      self.mount_chain(n.id) == next.mount_chain(n.id) &&
      candidate.world == n.world &&
      candidate.pose == n.pose &&
      candidate.seed == n.seed &&
      self.node_source(n) == next.node_source(candidate) &&
      next.overrides.get(n.id) == Some(patch) else {
      raise @forge.Invalid(
        n.id +
        ": placement, seed or binding changed, verify manually with find --id",
      )
    }
  }
}

///|
fn Scene::mount_chain(self : Scene, id : String) -> Array[Json] {
  let out = []
  let mut path = id
  while true {
    if self.mounts.get(path) is Some(row) {
      out.push(row)
    }
    guard path.rev_before("/") is Some(p) else { break }
    path = p.to_owned()
  }
  out
}
