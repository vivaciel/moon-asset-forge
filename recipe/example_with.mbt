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
/// Reuse a named asset, a generator, or one asset definition, never the
/// example's default object. Return live references after layout validation.
/// For rectangular rules size is (width, depth), with depth as wall height.
pub fn Project::example_with(
  self : Project,
  rule : String,
  asset : Json,
  book : @forge.Catalog,
  size? : (Double, Double),
) -> Json raise {
  let entry = @forge.lookup(book, rule, "show")
  let space = example_space(entry)
  let unit : Json = match asset {
    String(id) if id.contains(":") => { "id": "unit", "ref": id }
    String(id) => { "id": "unit", "source": id }
    Object(m) if m.contains("assets") || m.contains("scene") =>
      raise @forge.Invalid(
        "expected one asset definition. 收到完整配方，请从 assets 数组只取所选一项（保留 id），或使用带版本的项目引用",
      )
    Object(_) => asset
    _ => raise @forge.Invalid("expected exact asset ID or one asset definition")
  }
  let name = identifier(obj(unit, "asset", ""), "asset")
  let batch : Obj = { "id": "group", "asset": name, "rule": rule }
  let doc : Obj = {
    "format": 1,
    "seed": 42,
    "assets": [unit],
    "scene": [Json::object(batch)],
  }
  let draft = Json::object(doc)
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
      return copy_example(draft)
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
  copy_example(draft)
}
