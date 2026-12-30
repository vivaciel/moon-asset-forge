///|
/// 只借登记示例中的空间。示例里的混排、预留、颜色覆盖等设置属于原对象，
/// 不能带到用户选中的资产上。路径要保留真实折线，矩形只需要宽和深。
fn example_space(entry : @forge.Entry) -> Obj raise {
  let at = entry.id + ".example"
  match entry.algorithm {
    Rule(_) =>
      obj(value(obj(entry.describe(full=true), at, ""), "example"), at, "")
    Spatial(_, example, _) => {
      let doc = obj(example, at, "")
      for item in arr(doc, "scene", at) {
        let call = obj(item, at, "")
        guard call.get("rule") == Some(Json::string(entry.id)) else { continue }
        if !call.contains("space") {
          return call
        }
        let key = str(call, "space", at)
        for row in arr(doc, "spaces", at) {
          let space = obj(row, at, "")
          if space.get("id") == Some(Json::string(key)) {
            return space
          }
        }
        raise @forge.Invalid(at + ": missing space " + key)
      }
      raise @forge.Invalid(at + ": missing placement for this rule")
    }
    _ => raise @forge.Invalid(entry.id + ": expected a placement rule")
  }
}

///|
/// 默认空间不足时才估算。带数量的排布按单元外接圆直径留出
/// 近方形的排布范围和一列余量，是否放得下仍由登记规则判断。
fn example_rect(
  entry : @forge.Entry,
  base : @forge.Area,
  unit : @forge.Footprint,
) -> (Double, Double) {
  let (x, z, diameter) = match (unit.radius, unit.size) {
    (Some(r), _) => (2.0 * r, 2.0 * r, 2.0 * r)
    (_, Some(s)) => (s.x, s.z, (s.x * s.x + s.z * s.z).sqrt())
    _ => return (base.width, base.depth)
  }
  let span = if entry.fields.get("count") is Some(field) &&
    field.fallback is Number(n, ..) &&
    n > 1 {
    diameter * (n.sqrt().ceil() + 1)
  } else {
    0.0
  }
  let width = base.width.max(x).max(span)
  // 有的矩形规则将第二个量用作高度。环排等按数量布置的规则只看底面。
  let vertical = if span == 0 && unit.size is Some(s) { s.y } else { 0.0 }
  let depth = base.depth.max(z).max(vertical).max(span)
  (width, depth)
}

///|
/// SDK users can edit points and parameters in place. Keep those changes out
/// of the registered sample and the caller's source definition.
fn copy_example(value : Json) -> Json {
  match value {
    Array(rows) => Json::array(rows.map(copy_example))
    Object(m) => Json::object(m.map((_, item) => copy_example(item)))
    _ => value
  }
}

///|
/// A named definition keeps its dependencies and live refs. A single placed
/// piece with overrides instead reuses focus and adopt's relative defaults.
/// Its world position belongs to the old scene, not to the new scatter.
fn Project::placement_unit(
  self : Project,
  source : Json,
  selected : String?,
  book : @forge.Catalog,
) -> (String, Array[Json], Obj) raise {
  let source = self.drawing(source, book)
  let empty : Obj = Map([])
  if source is Object(doc) && (doc.contains("assets") || doc.contains("scene")) {
    if doc.contains("format") && doc.get("format") != Some(1) {
      raise @forge.Invalid("expected recipe format 1")
    }
    if selected is Some(name) {
      let (defs, about) = selected_definitions(doc, [name])
      return (name, defs, about)
    }
    guard !doc.contains("zones") &&
      doc.get("scene") is Some(Array([Object(call)])) &&
      call.get("asset") is Some(String(name)) &&
      !call.contains("rule") &&
      !call.contains("slots") &&
      !call.contains("mount") else {
      if doc.get("scene") is Some(Array([Object(batch)])) &&
        batch.get("asset") is Some(String(key)) &&
        (batch.contains("rule") || batch.contains("slots")) {
        raise @forge.Invalid(
          "expected one asset definition. 已有排布。复用原型加 --asset " +
          key +
          "，原排布的单件修改不会带入。",
        )
      }
      let choices : Array[String] = []
      if doc.get("assets") is Some(Array(items)) {
        for item in items {
          if item is Object(m) && m.get("id") is Some(String(key)) {
            choices.push(key)
            if choices.length() == 3 {
              break
            }
          }
        }
      }
      raise @forge.Invalid(
        "expected one asset definition. 完整配方有多个目标或含排布。加 --group 名称 合成一件，或加 --asset 选择 assets 中的定义" +
        (if choices.is_empty() {
          ""
        } else {
          "，例如 " + choices.join("、")
        }),
      )
    }
    let pristine = !call.contains("override") &&
      !(doc.get("edits") is Some(Array([_, ..])))
    if pristine && !(doc.get("refine") is Some(Array([_, ..]))) {
      let (defs, about) = selected_definitions(doc, [name])
      return (name, defs, about)
    }
    let expanded = self.expand(source)
    let scene = build(expanded, book)
    let id = identifier(call, "scene")
    if pristine {
      // A paired draft already names the final asset. Retain the live ref.
      let real = scene.node(id).asset
      let (defs, about) = selected_definitions(doc, [real])
      return (real, defs, about)
    }
    let spec = obj(scene.focus(expanded, id), "focus", "")
    let key = str(spec, "asset", "focus")
    let defs = arr(spec, "assets", "focus").copy()
    let edits = rebase_edits(arr(spec, "edits", "focus"), id, "unit")
    for i, item in defs {
      if item is Object(raw) && raw.get("id") == Some(Json::string(key)) {
        let root = raw.copy()
        promote_defaults(root, { "edits": edits }, { "override": spec["patch"] })
        defs[i] = Json::object(root)
      }
    }
    return (key, defs, empty)
  }
  if selected is Some(_) {
    raise @forge.Invalid("--asset needs --with @recipe.json")
  }
  let unit : Json = match source {
    String(id) if id.contains(":") => { "id": "unit", "ref": id }
    String(id) => { "id": "unit", "source": id }
    Object(_) => source
    _ => raise @forge.Invalid("expected exact asset ID or one asset definition")
  }
  (identifier(obj(unit, "asset", ""), "asset"), [unit], empty)
}

///|
/// A single part keeps its original slot IDs. Only a multi-part drawing
/// implies a group. An arbitrary scene still needs an explicit selection.
fn Project::drawing_unit(
  self : Project,
  prototype : Json,
  book : @forge.Catalog,
) -> (String, Array[Json], Obj) raise {
  let source = obj(prototype, "sketch", "")
  if arr(source, "scene", "sketch") is [_] {
    return self.placement_unit(prototype, None, book)
  }
  let group = self.group_drawing(source, book)
  self.placement_unit(group, None, book)
}

///|
/// 整稿排布和贴到另一件上共用同一套命名、占地和依附检查。
fn Project::group_drawing(
  self : Project,
  source : Obj,
  book : @forge.Catalog,
) -> Json raise {
  let renamed = import_names(
    source,
    { "assets": [{ "id": "原型" }] },
    "assets",
    Map([]),
  )
  let name = renamed.get("原型").unwrap_or("原型")
  self.group_piece(Json::object(source), name, book)
}

///|
/// Select a local asset plus dependencies for a standalone placement.
pub fn Project::piece_example(
  self : Project,
  source : Json,
  book : @forge.Catalog,
  selected? : String,
) -> Json raise {
  let (name, defs, about) = self.placement_unit(source, selected, book)
  let doc : Obj = {
    "format": 1,
    "seed": 42,
    "assets": defs,
    "scene": [{ "id": "sample", "asset": name }],
  }
  if !about.is_empty() {
    doc["about"] = Json::object(about)
  }
  let result = Json::object(doc)
  ignore(build(self.expand(result), book))
  copy_example(result)
}

///|
/// Reuse a named asset, a generator, a definition or a recipe piece, never the
/// example's default object. Return live references after layout validation.
/// For rectangular rules size is (width, depth), with depth as wall height.
pub fn Project::example_with(
  self : Project,
  rule : String,
  asset : Json,
  book : @forge.Catalog,
  size? : (Double, Double),
  selected? : String,
) -> Json raise {
  let entry = @forge.lookup(book, rule, "show")
  let space = example_space(entry)
  let mut sketch = None
  let (name, defs, about) = if selected is None &&
    asset is Object(raw) &&
    raw.contains("parts") &&
    !raw.contains("repeat") {
    sketch = Some(raw)
    self.drawing_unit(recipe_source(asset), book)
  } else {
    self.placement_unit(asset, selected, book)
  }
  let batch : Obj = { "id": "group", "asset": name, "rule": rule }
  let doc : Obj = {
    "format": 1,
    "seed": 42,
    "assets": defs,
    "scene": [Json::object(batch)],
  }
  if !about.is_empty() {
    doc["about"] = Json::object(about)
  }
  let draft = Json::object(doc)
  fn output() -> Json {
    guard sketch is Some(raw) else { return copy_example(draft) }
    let short = raw.copy()
    let repeat = batch.copy()
    repeat.remove("asset")
    repeat.remove("id")
    // 把已有数量参数留在可编辑短稿中，省去另查规则默认值。
    if entry.fields.get("count") is Some(field) && field.kind is Count(_, _) {
      repeat["params"] = { "count": field.fallback }
    }
    if raw.get("edits") is Some(edits) {
      short.remove("edits")
      repeat["edits"] = edits
    }
    short["repeat"] = Json::object(repeat)
    if doc.get("spaces") is Some(spaces) {
      short["spaces"] = spaces
    }
    copy_example(Json::object(short))
  }
  if sketch is Some(raw) {
    doc["seed"] = raw.get_or_default("seed", 42)
  }
  fn rectangle(width : Double, depth : Double) -> Unit {
    batch["width"] = Json::number(width)
    batch["depth"] = Json::number(depth)
  }
  if space.contains("points") {
    if size is Some(_) {
      raise @forge.Invalid(
        rule +
        ": size only applies to rectangles. Edit spaces[].points for a path",
      )
    }
    doc["spaces"] = [Json::object(space)]
    batch["space"] = value(space, "id")
  } else if size is Some((w, d)) {
    rectangle(w, d)
  } else {
    let base = area(space, rule)
    rectangle(base.width, base.depth)
    // 先走真实布局，保留可用的原始尺寸和种子。只为无尺寸请求放大一次，
    // 仍用同一资产与规则重验，不能退回示例物件或放宽占地和预算。
    let fits = try {
      let scene = build(self.expand(draft), book)
      scene.count() > 0 && scene.warnings.is_empty()
    } catch {
      @forge.Invalid(_) => false
      err => raise err
    }
    if fits {
      return output()
    }
    let probe = doc.copy()
    probe["scene"] = []
    let measured = build(self.expand(Json::object(probe)), book)
    let bounds = asset_at(measured.assets, name, "asset").bounds
    let (w, d) = example_rect(entry, base, bounds)
    rectangle(w, d)
  }
  let layout = build(self.expand(draft), book)
  if layout.count() == 0 {
    raise @forge.Invalid(
      rule +
      ": no placements for " +
      name +
      "; check footprint and available space",
    )
  }
  output()
}
