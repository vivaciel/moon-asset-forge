///|
fn surface_example(book : @core.Catalog) -> Json raise {
  let name = "forge/surface@1"
  let fields = @core.lookup(book, name, "surface").resolve({}, "skin")
  let doc : Json = {
    "format": 1,
    "seed": 7,
    "assets": [
      { "id": "skin", "source": name, "params": Json::object(fields) },
      {
        "id": "tile",
        "source": "forge/tile@1.0.0",
        "params": {
          "width": 0.46,
          "depth": 0.46,
          "curve": 0,
          "thickness": 0.032,
          "color": [64, 115, 120],
        },
      },
      {
        "id": "lamp",
        "source": "forge/block@1",
        "params": { "size": [0.16, 0.36, 0.16], "color": [223, 97, 48] },
      },
    ],
    "scene": [
      { "id": "roof", "asset": "skin", "position": [0, 1, 0] },
      {
        "id": "tiles",
        "asset": "tile",
        "mount": "roof",
        "orient": "surface",
        "stations": {
          "count": [8, 4],
          "from": [0.0625, 0.125],
          "to": [0.9375, 0.875],
        },
      },
      {
        "id": "lamps",
        "asset": "lamp",
        "mount": "roof",
        "orient": "upright",
        "pin": "top",
        "stations": [
          { "key": "west", "at": [0.125, 1] },
          { "key": "east", "at": [0.875, 1] },
        ],
      },
    ],
  }
  ignore(@recipe.build(doc, book))
  doc
}

///|
fn surface_command(
  book : @core.Catalog,
  rest : ArrayView[String],
) -> Unit raise {
  let result : Json = match rest {
    [] | ["--help"] =>
      {
        "start": "forge surface --example > a.json && forge build a.json model",
        "shape": "forge show forge/surface@1",
        "sample": "forge surface a.json roof 0.875 1",
        "attach": "mount 指同层曲面，at=[u,v]。旋转体外壁用[周向比例,高度比例]。orient=surface 贴面，upright 沿共同父件 +Y 直立，pin=top 对齐顶面",
        "batch": "stations 替换 at，可用 {\"count\":[8,4]} 或 [{\"key\":\"east\",\"at\":[0.875,1]}]",
        "override": "命名站点可单独覆盖 orient、offset 或 lift。offset 沿切向 X、法向 Y、正交化的 Z，lift 沿共同父件 +Y",
        "detail": "示例保留瓦片时用 stepsU=16、stepsV=8 或两者的整数倍，让瓦心落在实际网格顶点上",
        "extend": "Surface::new + Call::part(surface=...)，用法见 docs/surface.md 和 tests/surface_test.mbt",
        "save": "forge method-save a.json panel@1",
        "adjust": "forge method-use panel@1 b '{\"assets\":{\"skin\":{\"params\":{\"lift\":0.9,\"span\":5}}}}'",
        "edit": "forge locate b/result.json --id lamps/east --save pick && forge try-edit pick '{\"color\":[36,161,170]}' work && forge accept work b/pack.json final",
        "follow": "forge rebuild final/record.json a.json live --follow-mount",
      }
    ["--example"] => surface_example(book)
    [file, id, .. args] => {
      guard args.length() > 0 && args.length() % 2 == 0 && args.length() <= 4096 else {
        raise @core.Invalid(id + ": expected 1..2048 pairs U V")
      }
      let points = []
      for i in 0..<(args.length() / 2) {
        points.push(
          (
            @core.number(@json.parse(args[2 * i]), id + ".u", 0, 1),
            @core.number(@json.parse(args[2 * i + 1]), id + ".v", 0, 1),
          ),
        )
      }
      @recipe.build(load_recipe(file), book).surface_frames(id, points)
    }
    _ => raise @core.Invalid("usage: surface FILE ID U V [U V ...]")
  }
  println(result.stringify(escape_slash=false))
}
