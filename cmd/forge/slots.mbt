///|
/// A small standalone input that can be piped to the author's own script.
fn slots_example(book : @core.Catalog) -> Unit raise {
  let data : Json = {
    "format": 1,
    "seed": 17,
    "assets": [
      { "id": "tree", "source": "forge/tree@1.0.0" },
      { "id": "grass", "source": "forge/grass@1.0.0" },
    ],
    "scene": [
      {
        "id": "ridge",
        "asset": "tree",
        "reserve": 0.8,
        "slots": [
          { "key": "a3", "position": [1, 0.2, 2], "yaw": 30 },
          { "key": "b9", "position": [7, 1.5, 4], "scale": 0.9 },
        ],
      },
      {
        "id": "edge",
        "follow": "ridge",
        "asset": "grass",
        "position": [0.65, 0, 0],
      },
    ],
    "edits": [
      { "id": "ridge/b9", "asset": "tree", "params": { "height": 1.9 } },
    ],
  }
  ignore(@recipe.build(data, book))
  println(data.stringify(escape_slash=false))
}
