///|
/// Fixed loading line and clustered sample cache share the same crates.
/// Coordinates, reservations and palette belong to this installation.
fn survey(c : @f.Call, p : @f.Params) -> @f.Part raise {
  let candidates = [
    (c.bind("studio/case@1", args={ "segments": 1 }), 1.0),
    (
      c.bind("forge/rounded-box@1", args={
        "width": 0.92,
        "height": 0.5,
        "depth": 0.72,
        "bevel": 0.045,
      }),
      2.0,
    ),
  ]
  let reserve = @f.footprint(size=@f.vec(1.5, 1, 1.1))
  let route = @f.Polyline::new([@f.vec(-10, 0, 0), @f.vec(10, 0, 0)])
  let row = c.mix(
    "line",
    "studio/along@1",
    Path(route),
    candidates,
    reserve~,
    params={ "spacing": 2.5, "start": 1.25 },
    vary=(_, _, _) => (1.0, { "color": [55, 105, 125] }),
  )
  let low = @f.num(p, "minScale")
  let high = @f.num(p, "maxScale")
  if low > high {
    raise @f.Invalid("minScale exceeds maxScale")
  }
  let field = c.mix(
    "field",
    "forge/cluster@1",
    Rect({ width: 20, depth: 12, }),
    candidates,
    reserve~,
    frame=@f.at(-10, 0, -6),
    params={
      "count": p["count"],
      "groups": 3,
      "spread": p["spread"],
      "gap": 0.15,
    },
    keep=@library.avoid(row.items, gap=0.25),
    vary=(_, _, seed) => {
      let k = low + (high - low) * @f.sample(seed, "scale")
      let color = if @f.sample(seed, "paint") < 0.5 {
        p["primary"]
      } else {
        p["accent"]
      }
      (k, { "color": color })
    },
  )
  let children = row.items.copy()
  children.append(field.items)
  c.part(@f.footprint(size=@f.vec(20, 1, 12)), children~, spaces={
    "route": Path(route),
  })
}

///|
fn register_survey(book : @f.Catalog) -> Unit raise {
  @f.register(book, {
    id: "studio/survey@1",
    purpose: "科考样箱的等距装运线与成团堆场，混排、分层避让、独立取样",
    tags: ["混排", "等距", "成团", "避让", "配色", "尺度", "科考"],
    contract: "20 × 12 米，底面中心。line 固定尺度和配色，field 避让装运线实物，跳过冲突槽。依赖 studio/case@1、forge/rounded-box@1、studio/along@1、forge/cluster@1",
    fields: {
      "count": @f.field(Count(0, 100), 14, "堆场避让前的目标数"),
      "spread": @f.field(
        Numeric(0, 20),
        4,
        "距各团中心最远距离（米）",
      ),
      "minScale": @f.field(Numeric(0.1, 1.2), 0.7, "堆场最小缩放"),
      "maxScale": @f.field(
        Numeric(0.1, 1.2),
        1.15,
        "堆场最大缩放，与最小值相等则固定",
      ),
      "primary": @f.field(RGB, [219, 134, 55], "堆场主色"),
      "accent": @f.field(
        RGB,
        [108, 135, 87],
        "堆场副色，与主色相等则固定",
      ),
    },
    algorithm: Component("project/survey.mbt#survey", survey),
  })
}
