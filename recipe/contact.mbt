///|
priv struct Contact {
  pin : String
  width : Double?
}

///|
fn contact_size(b : @forge.Footprint, path : String) -> @forge.Vec raise {
  guard measured_box(b) is Some(size) else {
    raise @forge.Invalid(
      path + ": 该部件未声明完整尺寸，请用连接点或 position",
    )
  }
  size
}

///|
fn opposite_face(face : String) -> String {
  match face {
    "front" => "back"
    "back" => "front"
    "frontTop" => "backTop"
    "backTop" => "frontTop"
    "frontBottom" => "backBottom"
    "backBottom" => "frontBottom"
    _ => face
  }
}

///|
/// Named sockets take priority. A face is measured in the same bottom-centred
/// frame as fits_slot. The second result names the mating face on the child.
fn contact_point(
  b : @forge.Footprint,
  face : String,
  path : String,
) -> (@forge.Vec, String) raise {
  if face == "origin" || face == "bottom" {
    return (@forge.vec(0, 0, 0), if face == "bottom" { "top" } else { "" })
  }
  let s = contact_size(b, path)
  match face {
    "top" => (@forge.vec(0, s.y, 0), "")
    "center" => (@forge.vec(0, s.y / 2, 0), "center")
    "left" => (@forge.vec(-s.x / 2, s.y / 2, 0), "right")
    "right" => (@forge.vec(s.x / 2, s.y / 2, 0), "left")
    "front" => (@forge.vec(0, s.y / 2, s.z / 2), opposite_face(face))
    "back" => (@forge.vec(0, s.y / 2, -s.z / 2), opposite_face(face))
    "frontTop" => (@forge.vec(0, s.y, s.z / 2), opposite_face(face))
    "frontBottom" => (@forge.vec(0, 0, s.z / 2), opposite_face(face))
    "backTop" => (@forge.vec(0, s.y, -s.z / 2), opposite_face(face))
    "backBottom" => (@forge.vec(0, 0, -s.z / 2), opposite_face(face))
    _ =>
      raise @forge.Invalid(
        path +
        ": 未找到连接点 " +
        face +
        "。也可用 top、bottom、front、back、left、right 或 center",
      )
  }
}

///|
fn contact_key(target : String) -> (String, String) raise {
  guard target.rev_before(".") is Some(id) &&
    target.rev_after(".") is Some(face) &&
    id != "" &&
    face != "" &&
    !id.contains("/") else {
    raise @forge.Invalid(
      target + ": at 请写同层部件名.连接点，例如 post.top",
    )
  }
  (id.to_owned(), face.to_owned())
}

///|
/// Resolve a previously placed sibling. A position here is an offset in
/// that socket's frame, never an additional translation of the whole group.
fn Scene::contact_pose(
  self : Scene,
  target : String,
  child : Child,
  parent : Node?,
  id : String,
) -> (@forge.Transform, Contact?) raise {
  let (name, face) = contact_key(target)
  let key = if parent is Some(n) { n.id + "/" + name } else { name }
  guard self.siblings.get(key) is Some(host) else {
    raise @forge.Invalid(
      id + ": 请先摆放同层单件 " + key + "，再连接到 " + target,
    )
  }
  let (frame, pin) = if host.part is Some(p) && p.sockets.contains(face) {
    (p.socket(face), "")
  } else {
    let (point, other) = contact_point(host.bounds, face, target)
    (host.pose.compose(@forge.transform(point)), other)
  }
  let pose = frame.compose(child.pose)
  pose.validate(id)
  let contact = child.pin.unwrap_or(pin)
  let width = if child.fit is Some(fraction) {
    Some(contact_size(host.bounds, id).x * fraction)
  } else {
    None
  }
  self.mounts[id] = {
    "guide": key,
    "asset": host.asset,
    "source": self.node_source(host),
    "at": face,
    "pin": contact,
    "fit": child.fit.map(v => Json::number(v)).unwrap_or(Json::null()),
    "hostPose": transform_json(host.pose),
    "hostSeed": host.seed,
    "adjust": transform_json(child.pose),
  }
  (pose, Some({ pin: contact, width, }))
}

///|
/// Use the resolved bounds on both sides. Apply scale before moving the pin.
fn contact_adjust(
  t : @forge.Transform,
  b : @forge.Footprint,
  link : Contact?,
  id : String,
) -> @forge.Transform raise {
  guard link is Some(contact) else { return t }
  let face = contact.pin
  let t = if contact.width is Some(width) {
    let scaled = { ..t, scale: t.scale * width / contact_size(b, id).x, }
    scaled.validate(id)
    scaled
  } else {
    t
  }
  if face == "" || face == "origin" || face == "bottom" {
    return t
  }
  let shift = contact_point(b, face, id).0.times(-1)
  let actual = t.compose(@forge.transform(shift))
  actual.validate(id)
  actual
}
