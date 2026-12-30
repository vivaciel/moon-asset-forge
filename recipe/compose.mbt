///|
/// Import into the author's ordinary recipe, never into a resolved layout.
/// Reserve both sets of names before assigning suffixes. No order-dependent
/// rebinding of an incoming sibling called e.g. group-2.
fn import_names(
  original : Obj,
  incoming : Obj,
  field : String,
  shared : Map[String, Bool],
) -> Map[String, String] raise {
  let used : Map[String, Bool] = Map([])
  let taken : Map[String, Bool] = Map([])
  if original.get(field) is Some(Array(rows)) {
    for row in rows {
      let key = identifier(obj(row, field, ""), field)
      used[key] = true
      if !shared.contains(key) {
        taken[key] = true
      }
    }
  }
  if incoming.get(field) is Some(Array(rows)) {
    for row in rows {
      used[identifier(obj(row, field, ""), field)] = true
    }
  }
  let renamed : Map[String, String] = Map([])
  if incoming.get(field) is Some(Array(rows)) {
    for row in rows {
      let name = identifier(obj(row, field, ""), field)
      if !taken.contains(name) {
        continue
      }
      let mut i = 2
      while used.contains(name + "-" + i.to_string()) {
        i += 1
      }
      let key = name + "-" + i.to_string()
      used[key] = true
      renamed[name] = key
    }
  }
  renamed
}

///|
fn remap_field(row : Obj, field : String, names : Map[String, String]) -> Unit {
  if row.get(field) is Some(String(key)) && names.get(key) is Some(other) {
    row[field] = Json::string(other)
  }
}

///|
/// Only grammar-defined references are rewritten. Arbitrary generator
/// parameters, absolute project references and nested local IDs stay intact.
fn remap_call(row : Obj, assets : Map[String, String]) -> Unit raise {
  remap_field(row, "asset", assets)
  if row.get("mix") is Some(Array(choices)) {
    for item in choices {
      remap_field(obj(item, "mix", ""), "asset", assets)
    }
  }
}

///|
fn translate_field(row : Obj, key : String, delta : @forge.Vec) -> Unit raise {
  if delta != @forge.vec(0, 0, 0) {
    let initial = @forge.vector(
      row.get_or_default(key, [0, 0, 0]),
      key,
      -1.0e12,
      1.0e12,
    )
    row[key] = initial.plus(delta).to_json()
  }
}

///|
/// Reuse matching definition graphs. A type-wide refinement in either
/// recipe would also affect the other scene if its proxy were shared.
fn shareable_assets(base : Obj, incoming : Obj) -> Map[String, Bool] raise {
  let existing : Obj = Map([])
  for item in arr(base, "assets", "base") {
    existing[identifier(obj(item, "asset", ""), "asset")] = item
  }
  for doc in [base, incoming] {
    if doc.get("refine") is Some(Array(rows)) {
      for row in rows {
        if row is Object(r) &&
          !r.contains("id") &&
          r.get("asset") is Some(String(name)) {
          existing.remove(name)
        }
      }
    }
  }
  let shared : Map[String, Bool] = Map([])
  let parents : Map[String, Array[String]] = Map([])
  let different : Array[String] = []
  let about = params(base, "about", "base")
  let incoming_about = params(incoming, "about", "incoming")
  for item in arr(incoming, "assets", "incoming") {
    let def = obj(item, "asset", "")
    let key = identifier(def, "asset")
    if existing.get(key) == Some(item) &&
      (
        !incoming_about.contains(key) ||
        about.get(key) == incoming_about.get(key)
      ) {
      shared[key] = true
      for child in child_assets(def) {
        if !parents.contains(child) {
          parents[child] = []
        }
        parents[child].push(key)
      }
    } else {
      different.push(key)
    }
  }
  while different.pop() is Some(name) {
    if parents.get(name) is Some(ids) {
      for id in ids {
        if shared.contains(id) {
          shared.remove(id)
          different.push(id)
        }
      }
    }
  }
  shared
}

///|
fn Scene::check_addition(self : Scene, after : Scene) -> Unit raise {
  let nodes : Map[String, Node] = Map([])
  for n in after.nodes {
    nodes[n.id] = n
  }
  for prev in self.nodes {
    guard nodes.get(prev.id) is Some(n) &&
      self.same_instance(prev, after, n) &&
      self.refinements.original.get(n.id) ==
      after.refinements.original.get(n.id) else {
      raise @forge.Invalid(
        prev.id + ": existing placement changed during import",
      )
    }
  }
}

///|
/// Add a scene, sample or rule at an optional world offset. Preserve the
/// destination seed and namespaces. Newly added rules run in that scene,
/// so they intentionally get its per-ID random stream, never baked meshes.
pub fn Project::append_scene(
  self : Project,
  base : Json,
  addition : Json,
  book : @forge.Catalog,
  offset~ : @forge.Vec = @forge.vec(0, 0, 0),
  attach? : String,
) -> Json raise {
  let original_base = base
  let incoming_source = addition
  let base = self.drawing(base, book)
  let addition = self.drawing(addition, book)
  // 只在显式指定连接面时，把未排布的多件草稿整体贴上去。
  // 单件若有自己的绘图对齐方式，也留在组内，避免与外层 at 冲突。
  let addition = if attach is Some(_) &&
    incoming_source is Object(sketch) &&
    sketch.contains("parts") &&
    !sketch.contains("repeat") &&
    addition is Object(doc) &&
    doc.get("scene") is Some(Array(rows)) &&
    (rows.length() > 1 || (rows is [Object(one)] && one.contains("align"))) {
    self.group_drawing(doc, book)
  } else {
    addition
  }
  let dest = obj(copy_example(base), "base", "")
  let src = obj(copy_example(addition), "incoming", "")
  if dest.contains("zones") || src.contains("zones") {
    raise @forge.Invalid(
      "请传入普通场景配方，分区项目请选具体区的配方",
    )
  }
  let before = self.expand(base)
  let original = build(before, book)
  let incoming = build(self.expand(addition), book)
  if arr(src, "scene", "incoming").is_empty() {
    raise @forge.Invalid(
      "没有可加入的摆位。请选定资产或提供场景配方",
    )
  }
  if attach is Some(target) {
    guard arr(src, "scene", "incoming") is [Object(row)] &&
      !["mount", "at", "rule", "slots", "follow", "align"].any(k => {
        row.contains(k)
      }) &&
      !src.contains("refine") &&
      offset == @forge.vec(0, 0, 0) else {
      raise @forge.Invalid(target + ": 相对摆放请使用一件独立物件")
    }
    let (host, _) = contact_key(target)
    guard original.siblings.contains(host) else {
      raise @forge.Invalid(target + ": 未找到目标单件 " + host)
    }
  }
  let shared = shareable_assets(dest, src)
  let assets = import_names(dest, src, "assets", shared)
  let spaces = import_names(dest, src, "spaces", Map([]))
  let calls = import_names(dest, src, "scene", Map([]))
  let about = params(dest, "about", "base")
  for name, meta in params(src, "about", "incoming") {
    about[assets.get(name).unwrap_or(name)] = meta
  }
  if !about.is_empty() {
    dest["about"] = Json::object(about)
  }
  let sdk_edits : Map[String, Bool] = Map([])
  for n in incoming.nodes {
    if n.invocation is None {
      sdk_edits[n.id] = true
    }
  }
  for field in ["assets", "spaces", "scene", "refine", "edits"] {
    guard src.get(field) is Some(Array(rows)) else { continue }
    let out : Array[Json] = if dest.contains(field) {
      arr(dest, field, "base")
    } else {
      []
    }
    for item in rows {
      let row = obj(item, field, "")
      match field {
        "assets" => {
          if shared.contains(identifier(row, field)) {
            continue
          }
          remap_field(row, "id", assets)
          if row.get("children") is Some(Array(children)) {
            for child in children {
              remap_call(obj(child, "child", ""), assets)
            }
          }
          for _, patch in params(row, "childDefaults", "asset") {
            remap_field(obj(patch, "childDefaults", ""), "asset", assets)
          }
        }
        "spaces" => {
          remap_field(row, "id", spaces)
          translate_field(row, "position", offset)
        }
        "scene" => {
          remap_call(row, assets)
          remap_field(row, "space", spaces)
          for key in ["id", "follow", "mount"] {
            remap_field(row, key, calls)
          }
          if attach is Some(target) {
            row["at"] = Json::string(target)
            row.remove("position")
          } else if !row.contains("mount") &&
            row.get("at") is Some(String(target)) {
            let (host, face) = contact_key(target)
            row["at"] = Json::string(
              calls.get(host).unwrap_or(host) + "." + face,
            )
          } else if !row.contains("space") &&
            !row.contains("follow") &&
            !row.contains("mount") {
            translate_field(row, "position", offset)
          }
        }
        _ => {
          if field == "refine" {
            remap_field(row, "use", assets)
            if row.contains("at") {
              translate_field(row, "at", offset)
            }
            if row.get("within") is Some(Object(area)) {
              translate_field(area, "center", offset)
            }
          }
          if row.get("id") is Some(String(id)) {
            let root = id.before("/").map(v => v.to_owned()).unwrap_or(id)
            if calls.get(root) is Some(name) {
              row["id"] = Json::string(rebase_key(name, relative_key(root, id)))
            }
            if field == "edits" && sdk_edits.contains(id) {
              out.push(item)
              continue
            }
          }
          remap_field(row, "asset", assets)
        }
      }
      out.push(item)
    }
    dest[field] = Json::array(out)
  }
  let result = Json::object(dest)
  let expanded = self.expand(result)
  let combined = build(expanded, book)
  original.check_addition(combined)
  if combined.count() == original.count() && incoming.count() > 0 {
    raise @forge.Invalid(
      "目标场景中没有新增实例，请调整空间或排布参数",
    )
  }
  if dest.get("refine") is Some(Array([_, ..])) {
    build(before, book, draft=true).check_addition(
      build(expanded, book, draft=true),
    )
  }
  // Preserve one editable definition only when the *authored* shapes
  // agree and the importer proved that the entire dependency graph matches.
  // Keep the remapped batch IDs, spaces and individual edits from the merge.
  if original_base is Object(a) &&
    incoming_source is Object(b) &&
    a.contains("parts") &&
    a.get("parts") == b.get("parts") &&
    a.get("repeat") is Some(left) &&
    b.get("repeat") is Some(right) &&
    base is Object(previous) &&
    previous.get("assets") == dest.get("assets") {
    let batches = repeat_rows(left)
    batches.append(repeat_rows(right))
    let calls = arr(dest, "scene", "merged")
    let rows : Array[Json] = []
    let mut saved_defaults = false
    for i, call in calls {
      let row = obj(call, "merged", "").copy()
      row.remove("asset")
      if !saved_defaults &&
        batches[i] is Object(authored) &&
        authored.get("edits") is Some(patch) {
        row["edits"] = patch
        saved_defaults = true
      }
      rows.push(Json::object(row))
    }
    let short = a.copy()
    short["repeat"] = Json::array(rows)
    for field in ["spaces", "edits"] {
      if dest.get(field) is Some(value) {
        short[field] = value
      }
    }
    let candidate = copy_example(Json::object(short))
    if (self.drawing(candidate, book) catch { _ => Json::null() }) == result {
      return candidate
    }
  }
  result
}
