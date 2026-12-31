///|
/// Compare the authored fields before lowering a drawing. A radius change
/// must not replace a new position, control points or newly generated parts.
/// Leave explicit instance edits to Scene::reapply and its binding checks.
pub fn reapply_parts(
  base : Json,
  edited : Json,
  fresh : Json,
) -> (Json, Array[String]) raise {
  fn sketch(data : Json) -> Obj raise {
    guard data is Object(m) && m.get("parts") is Some(Object(_)) else {
      raise @forge.Invalid(
        "--base 需要原稿、精修稿和新稿都是 parts 草稿",
      )
    }
    m
  }
  let original = sketch(base)
  let retouched = sketch(edited)
  let output = sketch(fresh).copy()
  let ids = []
  if original.get("repeat") != retouched.get("repeat") {
    reapply_slots(original, retouched, output, ids)
  }
  for key, _ in merge(original, retouched) {
    if key != "parts" &&
      key != "repeat" &&
      key != "edits" &&
      original.get(key) != retouched.get(key) {
      raise @forge.Invalid(
        key + ": 精修稿还改了草稿外层，请先合并这项",
      )
    }
  }
  let before = params(original, "parts", "base")
  let after = params(retouched, "parts", "edited")
  let generated = params(output, "parts", "fresh")
  let parts = generated.copy()
  fn edits(doc : Obj) -> Obj raise {
    if doc.contains("edits") {
      edit_index(arr(doc, "edits", "sketch"))
    } else {
      Map([])
    }
  }
  let overrides = edits(output)
  let retained = edits(retouched)
  for id, prior in edits(original) {
    let patch = params(obj(prior, id, ""), "params", id)
    let kept = params(params(retained, id, "edited"), "params", id)
    for field in changed_fields(patch, kept) {
      if !field.patch(kept).contains(field.key) {
        raise @forge.Invalid(
          id +
          "." +
          field.key +
          ": 精修稿删除了实例覆盖，请在新稿中核对这项",
        )
      }
    }
  }
  fn identity(id : String, owners : Obj) -> Json raise {
    let raw = params(owners, id, "parts")
    let part = back_part(owners, id, raw)
    let fields = merge(params(part, "params", id), part)
    let link : Obj = Map([])
    if back_of(raw) is Some(front) {
      link["back"] = Json::string(front)
    }
    if part.contains("mount") && part.get("face") is Some(face) {
      link["face"] = face
    }
    for k in ["source", "asset", "ref", "mount", "at", "path"] {
      if fields.get(k) is Some(String(_) as v) {
        link[k] = v
      }
    }
    if !part.contains("ref") &&
      !part.contains("asset") &&
      !part.contains("source") {
      link["source"] = drawing_source(fields, id)
    }
    Json::object(link)
  }
  let slot_count = ids.length()
  for id, _ in merge(before, after) {
    if before.get(id) == after.get(id) {
      continue
    }
    guard before.get(id) is Some(Object(a)) && after.get(id) is Some(Object(b)) else {
      raise @forge.Invalid(
        id + ": 精修增删了整件，请先在生成稿中保留同名部件",
      )
    }
    guard parts.get(id) is Some(Object(c)) else {
      raise @forge.Invalid(id + ": 新稿找不到同名部件")
    }
    let current = identity(id, generated)
    if (current != identity(id, before) && current != identity(id, after)) ||
      original.contains("repeat") != output.contains("repeat") {
      raise @forge.Invalid(
        id +
        ": 新稿的造型来源、挂接或排布已变，请核对后单独修改",
      )
    }
    let masks = merge(
      params(params(overrides, id, "edits"), "params", id),
      params(params(retained, id, "edits"), "params", id),
    )
    fn apply(
      old : Obj,
      wanted : Obj,
      target : Obj,
      prefix : String,
    ) -> Obj raise {
      let result = target.copy()
      for field in changed_fields(old, wanted) {
        if field.key == "params" && prefix == "" {
          continue
        }
        let key = field.key
        let actual = field.patch(target).get(key)
        if (
            actual != field.patch(old).get(key) &&
            actual != field.patch(wanted).get(key)
          ) ||
          field.patch(masks).contains(key) ||
          (
            key == "rim" &&
            (overrides.contains(id + "/rim") || retained.contains(id + "/rim"))
          ) {
          raise @forge.Invalid(
            id +
            "." +
            prefix +
            key +
            ": 新稿有不同修改或实例覆盖，未写副本",
          )
        }
        field.put(result, wanted)
      }
      result
    }
    let part = apply(a, b, c, "")
    if a.get("params") != b.get("params") {
      let nested = apply(
        params(a, "params", id),
        params(b, "params", id),
        params(c, "params", id),
        "params.",
      )
      if nested.is_empty() {
        part.remove("params")
      } else {
        part["params"] = Json::object(nested)
      }
    }
    parts[id] = Json::object(part)
    ids.push(id)
  }
  // A back may sort before its front. Check only after both patches are in.
  for id in ids[slot_count:] {
    guard identity(id, parts) == identity(id, after) else {
      raise @forge.Invalid(id + ": 合并后造型或挂接改变，请核对")
    }
  }
  output["parts"] = Json::object(parts)
  (Json::object(output), ids)
}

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
    raise @forge.Invalid(
      "no edits to reapply · 直接改了 parts 时，在命令末尾加 --base 修改前的草稿.json",
    )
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
            "guide", "face", "at", "hostSeed", "hostPose", "pin", "offset", "lift",
            "orient", "adjust", "asset", "source", "align", "batch", "fit",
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

///|
/// Reapply only explicit pose edits on named slots, never array indices.
/// Fresh slots may move or be reordered, but a different frame is a conflict.
fn reapply_slots(
  base : Obj,
  edited : Obj,
  out : Obj,
  ids : Array[String],
) -> Unit raise {
  fn index(doc : Obj) -> (Obj, Obj) raise {
    let slots : Obj = Map([])
    let frames : Obj = Map([])
    for item in repeat_rows(value(doc, "repeat")) {
      let row = obj(item, "repeat", "").copy()
      let name = row.get_or_default("id", "group")
      guard name is String(batch) else { raise @forge.Invalid("repeat.id") }
      if row.get("slots") is Some(Array(entries)) {
        for entry in entries {
          let slot = obj(entry, "slot", "")
          slots[batch + "/" + str(slot, "key", "slot")] = entry
        }
        row.remove("slots")
      }
      frames[batch] = Json::object(row)
    }
    (frames, slots)
  }
  let (frames, a) = index(base)
  let (new_frames, b) = index(edited)
  // Index an independent copy once, even when a generator has thousands of slots.
  out["repeat"] = copy_example(value(out, "repeat"))
  let (fresh, c) = index(out)
  guard frames == new_frames && a.length() == b.length() else {
    raise @forge.Invalid("repeat: 精修改变了排布，请先合并这项")
  }
  for id, old in a {
    if b.get(id) == Some(old) {
      continue
    }
    let batch = id.before("/").unwrap().to_owned()
    guard b.contains(id) &&
      c.contains(id) &&
      frames.get(batch) == fresh.get(batch) else {
      raise @forge.Invalid(id + ": 摆位已换组、缺失或基准已变")
    }
    let prior = params(a, id, "slots")
    let wanted = params(b, id, "slots")
    let actual = params(c, id, "slots")
    for field in changed_fields(prior, wanted) {
      let key = field.key
      guard actual.get(key) == prior.get(key) ||
        actual.get(key) == wanted.get(key) else {
        raise @forge.Invalid(id + "." + key + ": 摆位冲突，未写副本")
      }
      if wanted.get(key) is Some(v) {
        actual[key] = v
      } else {
        actual.remove(key)
      }
    }
    ids.push(id)
  }
}
