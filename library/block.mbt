///|
/// A single bottom-centred proxy. Size also reserves the space occupied by
/// a replacement, so laying out a street needs no finished meshes.
fn register_block(book : @forge.Catalog) -> Unit raise {
  @forge.register(book, {
    id: "forge/block@1",
    purpose: "白盒占位，用宽高深画关卡草稿，后续通过 refine 换成具体资产",
    tags: ["blockout", "草稿", "白盒", "占位", "体块"],
    contract: "米制 [宽,高,深]，底面中心，矩形占地",
    fields: {
      "size": @forge.field(
        Structured("[width,height,depth]", (v, at) => {
          ignore(@forge.vector(v, at, 0.001, 10000))
        }),
        [4, 6, 4],
        "宽、高、深（米）",
      ),
      "color": @forge.field(
        RGB,
        [198, 207, 218],
        "分区或用途颜色",
        appearance=true,
      ),
    },
    algorithm: Component("library/block.mbt", (c, p) => {
      let size = @forge.vector(p["size"], c.path + ".size", 0.001, 10000)
      let color = @forge.color(p, "color")
      c.part(@forge.footprint(size~), draw=() => box(size, color))
    }),
  })
}
