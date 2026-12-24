///|
/// Shared source document for the historical yard command and new instances.
fn yard_doc(args : @f.Params) -> Json raise {
  @courtyard.recipe(@f.num(args, "width"))
}

///|
pub fn yard_recipe(book : @f.Catalog, width : Double) -> Json raise {
  let entry = @f.lookup(book, "studio/yard@1", "yard")
  yard_doc(entry.resolve({ "width": width }, "yard"))
}

///|
fn yard(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let plan = yard_doc(p)
  let children = @recipe.legacy_parts(c, plan)
  guard children.iter().find_first(n => n.path == c.path + "/base")
    is Some(floor) else {
    raise @f.Invalid("missing ground")
  }
  let size = floor.bounds.box_size()
  let center = floor.pose.position
  let shift = @f.at(-center.x, size.y, -center.z)
  let local_parts = []
  for child in children {
    local_parts.push(child.place(shift.compose(child.pose)))
  }
  c.part(
    @f.footprint(size=@f.vec(size.x, size.y + 3, size.z)),
    children=local_parts,
    sockets={ "gate": @f.at(0, size.y, size.z / 2) },
    spaces={ "ground": Rect({ width: size.x, depth: size.z, }) },
  )
}

///|
fn register_yard(book : @f.Catalog) -> Unit raise {
  @f.register(book, {
    id: "studio/yard@1",
    purpose: "含瓦棚和植被的参数化小院",
    tags: ["庭院", "小院", "地基"],
    contract: "底面中心，地面以上预留 3 米，连接点 gate，依赖 courtyard.recipe 和原版生成器",
    fields: { "width": @f.field(Numeric(5.76, 12), 6.24, "院宽（米）") },
    algorithm: Component("project/yard.mbt#yard", yard),
  })
}
