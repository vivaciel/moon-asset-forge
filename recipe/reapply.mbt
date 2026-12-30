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
    let reason = self.replay_issue(
      n,
      regenerated,
      targets.get(n.id),
      after_merge=false,
    )
    if reason != "" {
      let label = if targets.contains(n.id) {
        "target changed"
      } else {
        "stale target"
      }
      raise @forge.Invalid(
        n.id + ": " + label + " in regenerated scene · " + reason,
      )
    }
    if regenerated.overrides.get(n.id) is Some(other) && patch != other {
      raise @forge.Invalid(
        n.id +
        ": conflicting explicit edits, merge manually · 新稿中已有不同的单件编辑，请对照两份 edits 后手动合并",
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
    let reason = self.replay_issue(n, next, targets.get(n.id), after_merge=true)
    if reason != "" || next.overrides.get(n.id) != Some(patch) {
      raise @forge.Invalid(
        n.id +
        ": placement, seed or binding changed, verify manually with find --id · " +
        (if reason != "" {
          reason
        } else {
          "单件编辑未保留，请核对新稿 edits"
        }),
      )
    }
  }
}

///|
/// Do not compare poses until every parent edit has been reapplied.
fn Scene::replay_issue(
  self : Scene,
  old : Node,
  next : Scene,
  target : Node?,
  after_merge~ : Bool,
) -> String {
  guard target is Some(node) else {
    return "新稿找不到此件，请用 locate 新稿 部件名 核对名称和批次，确认后手动迁移"
  }
  if old.asset != node.asset {
    return "定义从 " +
      old.asset +
      " 变为 " +
      node.asset +
      "，请核对 asset 或恢复原名"
  }
  if old.parent != node.parent {
    return "所属组合改变，请核对父件与批次 ID"
  }
  if self.node_source(old) != next.node_source(node) {
    return "生成来源改变，请核对 source 或 ref"
  }
  let before = self.mount_chain(old.id)
  let after = next.mount_chain(old.id)
  if before != after {
    for i, binding in before {
      if i >= after.length() {
        break
      }
      if binding is Object(a) && after[i] is Object(b) && binding != after[i] {
        let guide = a.get_or_default("guide", "").stringify()
        for
          field in [
            "guide", "at", "hostSeed", "hostPose", "pin", "offset", "lift", "orient",
            "adjust", "asset", "source", "align", "batch", "fit",
          ] {
          if a.get(field) != b.get(field) {
            return "挂点 " +
              guide +
              " 的 " +
              field +
              " 改变，请核对宿主与挂点，确认后在新稿单独修改"
          }
        }
      }
    }
    return "挂接关系改变，请核对 mount 或 at，确认后在新稿单独修改"
  }
  if after_merge {
    if old.seed != node.seed {
      return "种子从 " +
        old.seed.to_string() +
        " 变为 " +
        node.seed.to_string() +
        "，请恢复原 seed 或核对新变体"
    }
    if old.pose != node.pose {
      return "局部摆位改变，请核对该点位或挂件偏移"
    }
    if old.world != node.world {
      return "场景位置改变，请核对上级摆位"
    }
  }
  ""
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
