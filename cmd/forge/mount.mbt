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
