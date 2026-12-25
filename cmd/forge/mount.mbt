///|
fn mount_example(book : @core.Catalog) -> Unit raise {
  let doc : Json = {
    "format": 1,
    "seed": 7,
    "assets": [
      {
        "id": "curve",
        "source": "forge/sweep@1",
        "params": {
          "path": [[0, 0, 0], [0, 0.3, 1], [0.6, 0.1, 2], [1, 0.8, 3]],
          "bezier": true,
        },
      },
      {
        "id": "tip",
        "source": "forge/block@1",
        "params": { "size": [0.12, 0.32, 0.12] },
      },
    ],
    "scene": [
      { "id": "spine", "asset": "curve" },
      {
        "id": "fin",
        "asset": "tip",
        "mount": "spine",
        "at": 0.4,
        "orient": "path",
        "offset": [0, 0.05, 0],
      },
      { "id": "post", "asset": "tip", "mount": "spine", "at": 0.9 },
    ],
  }
  ignore(@recipe.build(doc, book))
  println(doc.stringify(escape_slash=false))
}

///|
fn read_frames(
  book : @core.Catalog,
  file : String,
  id : String,
  args : ArrayView[String],
) -> Unit raise {
  let fractions = []
  for value in args {
    fractions.push(@core.number(@json.parse(value), "fraction", 0, 1))
  }
  let scene = @recipe.build(load_recipe(file), book)
  println(scene.frames(id, fractions).stringify(escape_slash=false))
}

///|
fn mount_help() -> Unit {
  let card : Json = {
    "start": "forge mount --example > a.json && forge build a.json model",
    "shape": "curve.params.path 四点三次曲线，折线设 bezier=false。profiles.main 逆时针截面，steps 控制采样",
    "align": "spine 加 align=start，position 即路径起点，填首个坐标可原位造型",
    "attach": "fin.mount 引同层 spine，at 按弧长 0..1，orient 选 path 或 upright。offset 沿截面与切线，lift 沿父 Y",
    "batch": "用 stations 替换 at，等距写 {\"count\":12}，自定写 [{\"key\":\"main\",\"at\":0.51}]，定位 fin/main",
    "pin": "悬挂时给 fin 加 \"pin\":\"top\"，顶面中心自动对齐，换高度无需改 lift",
    "save": "forge method-save a.json rig@1 --about '{\"tags\":[\"沿线部件\"]}'",
    "adjust": "forge method-use rig@1 b '{\"scene\":{\"fin\":{\"at\":0.7}}}'",
    "edit": "forge locate b/result.json --id fin --save pick && forge try-edit pick '{\"color\":[170,50,20]}' work && forge accept work b/pack.json final",
    "follow": "forge rebuild final/record.json next.json live --follow-mount",
  }
  println(card.stringify(escape_slash=false))
}
