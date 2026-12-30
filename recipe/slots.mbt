///|
/// Materialized poses may already include an inverse zone transform. Keep
/// the scalar scale and XYZW quaternion without Euler conversion.
fn checked_slots(items : Array[@forge.Placement], path : String) -> Unit raise {
  let plan : @forge.Plan = { placements: items, warnings: [], }
  plan.validate(path)
  for item in items {
    let key = item.key
    if key == "." || key == ".." || key.contains("\u0000") {
      raise @forge.Invalid(path + ": reserved slot key " + key)
    }
    let t = item.pose
    let p = t.position
    if p.x.abs().max(p.y.abs()).max(p.z.abs()) > 1.0e12 ||
      t.scale < 1.0e-8 ||
      t.scale > 1.0e8 {
      raise @forge.Invalid(path + "/" + key + ": slot transform out of range")
    }
  }
}

///|
/// Convert a plan from any MoonBit function into inline recipe slots.
/// Arrays are independent of the caller's mutable placements.
pub fn slots_json(items : Array[@forge.Placement]) -> Json raise {
  checked_slots(items, "slots")
  let slots = []
  for item in items {
    let row = obj(transform_json(item.pose), "slot", "")
    row["key"] = Json::string(item.key)
    slots.push(Json::object(row))
  }
  Json::array(slots)
}

///|
fn read_slots(
  rows : Array[Json],
  path : String,
) -> Array[@forge.Placement] raise {
  if rows.length() > 20000 {
    raise @forge.Invalid(path + ": placement budget exceeded")
  }
  let items : Array[@forge.Placement] = []
  for i, row in rows {
    let at = "\{path}[\{i}]"
    let m = obj(row, at, "key position yaw pitch roll rotation scale")
    let key = str(m, "key", at)
    let position = @forge.vector(
      value(m, "position"),
      at + ".position",
      -1.0e12,
      1.0e12,
    )
    let scale = @forge.number(
      m.get_or_default("scale", 1),
      at + ".scale",
      1.0e-8,
      1.0e8,
    )
    let pose : @forge.Transform = if m.contains("rotation") {
      guard !m.contains("yaw") && !m.contains("pitch") && !m.contains("roll") else {
        raise @forge.Invalid(at + ": use rotation or yaw/pitch/roll")
      }
      let arr = arr(m, "rotation", at)
      guard arr.length() == 4 else {
        raise @forge.Invalid(at + ".rotation: expected XYZW quaternion")
      }
      fn q(j : Int32) -> Double raise {
        @forge.number(arr[j], "\{at}.rotation[\{j}]", -1.00000001, 1.00000001)
      }
      { position, axis: @forge.vec(q(0), q(1), q(2)), w: q(3), scale, }
    } else {
      @forge.transform(
        position,
        yaw=@forge.number(m.get_or_default("yaw", 0), at + ".yaw", -360, 360),
        roll=@forge.number(m.get_or_default("roll", 0), at + ".roll", -360, 360),
        pitch=@forge.number(
          m.get_or_default("pitch", 0),
          at + ".pitch",
          -360,
          360,
        ),
        scale~,
      )
    }
    items.push({ key, pose, })
  }
  checked_slots(items, path)
  items
}

///|
/// Fold the full space and placement frame into the poses once. Keep
/// asset choices, seed, overrides and reservations on the original call.
fn slot_call(source : Obj, items : Array[@forge.Placement]) -> Json raise {
  let call = source.copy()
  for
    key in [
      "position", "yaw", "pitch", "roll", "scale", "rule", "params", "space", "width",
      "depth", "pivot",
    ] {
    call.remove(key)
  }
  call["slots"] = slots_json(items)
  Json::object(call)
}

///|
/// Return an editable copy of one top-level rule in a recipe or global plan.
/// Capture its evaluated poses before refinement, including an empty plan.
/// Do not expand references or freeze the other rules in the returned source.
pub fn Project::materialize_slots(
  self : Project,
  input : Json,
  batch : String,
  book : @forge.Catalog,
) -> Json raise {
  let source = obj(input, "slots", "").copy()
  let scene = match source.get("repeat") {
    Some(value) => repeat_rows(value)
    None => arr(source, "scene", "slots").copy()
  }
  let mut found = false
  let names : Array[String] = []
  fn capture(name : String, plan : SharedSlots) -> Unit raise {
    names.push(name)
    if found || (batch != "" && name != batch) {
      return
    }
    for i, row in scene {
      if row is Object(call) &&
        call.get_or_default("id", "group") == Json::string(name) {
        scene[i] = slot_call(
          call,
          plan.slots.map(item => {
            ..item,
            pose: plan.frame.compose(item.pose),
          }),
        )
        found = true
        return
      }
    }
  }
  if source.contains("zones") {
    ignore(self.plan_with_capture(input, book, capture~))
  } else {
    ignore(assemble(self.expand(self.drawing(input, book)), book, capture~))
  }
  if !found || (batch == "" && names.length() != 1) {
    let hint = if names.is_empty() {
      "未找到规则。已是 slots 时可直接改点位数组"
    } else {
      "用 slots FILE 批次名 选一组，例如 " +
      names[:names.length().min(3)].to_owned().join("、")
    }
    raise @forge.Invalid(
      "slots: expected a top-level rule id, got " + batch + "。" + hint,
    )
  }
  match source.get("repeat") {
    Some(Array(_)) => source["repeat"] = Json::array(scene)
    Some(_) => source["repeat"] = scene[0]
    None => source["scene"] = Json::array(scene)
  }
  Json::object(source)
}

///|
/// Edit one authored position, including an entire repeated assembly. Never
/// convert a live rule or an attached row into fixed positions implicitly.
fn pose_copy(doc : Obj, id : String, change : Obj) -> Json? raise {
  let repeat = doc.get("repeat")
  let rows = match repeat {
    Some(value) => repeat_rows(value)
    None if doc.contains("scene") => arr(doc, "scene", "recipe").copy()
    _ => return None
  }
  for i, item in rows {
    let call = obj(item, "placement", "")
    guard call.get_or_default("id", "group") is String(name) else { continue }
    if call.get("slots") is Some(Array(entries)) &&
      id.strip_prefix(name + "/") is Some(key) {
      let slots = entries.copy()
      for j, slot in entries {
        guard slot is Object(pose) &&
          pose.get("key") == Some(Json::string(key.to_owned())) else {
          continue
        }
        let updated = merge(pose, change)
        if change.contains("rotation") &&
          !["yaw", "pitch", "roll"].any(k => change.contains(k)) {
          for axis in ["yaw", "pitch", "roll"] {
            updated.remove(axis)
          }
        } else if pose.contains("rotation") &&
          ["yaw", "pitch", "roll"].any(k => change.contains(k)) {
          raise @forge.Invalid(
            id +
            ": 此处使用四元数，请给 rotation [x,y,z,w] 或在原稿改用 yaw/pitch/roll",
          )
        }
        slots[j] = Json::object(updated)
        rows[i] = Json::object(merge(call, { "slots": Json::array(slots) }))
        let out = doc.copy()
        if repeat is Some(Array(_)) {
          out["repeat"] = Json::array(rows)
        } else if repeat is Some(_) {
          out["repeat"] = rows[i]
        } else {
          out["scene"] = Json::array(rows)
        }
        return Some(Json::object(out))
      }
    } else if repeat is None &&
      name == id &&
      !["slots", "rule", "mount", "follow", "reserve"].any(k => call.contains(k)) {
      rows[i] = Json::object(merge(call, change))
      return Some(Json::object(merge(doc, { "scene": Json::array(rows) })))
    }
  }
  None
}
