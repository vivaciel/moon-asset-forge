///|
pub fn export_obj(mesh : @forge.Mesh) -> String raise {
  if mesh.faces.is_empty() {
    raise @forge.Invalid("empty mesh: no OBJ written")
  }
  let out = StringBuilder()
  out.write_string("# MoonAssetForge | metres | Y up | vertex RGB\n")
  for i, v in mesh.vertices {
    let c = mesh.colors[i].times(1.0 / 255)
    out.write_string("v \{v.x} \{v.y} \{v.z} \{c.x} \{c.y} \{c.z}\n")
  }
  for f in mesh.faces {
    let (a, b, c) = f
    out.write_string("f \{a+1} \{b+1} \{c+1}\n")
  }
  out.to_string()
}

///|
pub fn bounds(mesh : @forge.Mesh) -> Json {
  if mesh.vertices.is_empty() {
    return Json::null()
  }
  let mut lo = mesh.vertices[0]
  let mut hi = lo
  for v in mesh.vertices {
    lo = @forge.vec(lo.x.min(v.x), lo.y.min(v.y), lo.z.min(v.z))
    hi = @forge.vec(hi.x.max(v.x), hi.y.max(v.y), hi.z.max(v.z))
  }
  [lo.to_json(), hi.to_json()]
}
