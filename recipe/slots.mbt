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
    let m = obj(row, at, "key position yaw pitch rotation scale")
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
      guard !m.contains("yaw") && !m.contains("pitch") else {
        raise @forge.Invalid(at + ": use rotation or yaw/pitch")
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
