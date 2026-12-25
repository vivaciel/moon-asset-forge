///|
/// One road with a blocked centre. No project-specific files are needed.
fn land_example() -> Json {
  {
    "format": 1,
    "seed": 320,
    "zones": { "width": 32, "depth": 16, "rows": 2, "columns": 2 },
    "land": {
      "terrain": "hills",
      "step": 2,
      "blocks": [[14, 6, 18, 10]],
      "roads": [{ "id": "link", "points": [[1, 7], [31, 7]] }],
      "protect": ["avenue"],
      "gap": 0.25,
    },
    "assets": [{ "id": "pine", "source": "forge/tree@1.0.0" }],
    "scene": [
      {
        "id": "west",
        "asset": "pine",
        "rule": "forge/field@1",
        "width": 16,
        "depth": 16,
      },
      {
        "id": "east",
        "asset": "pine",
        "rule": "forge/field@1",
        "width": 16,
        "depth": 16,
        "position": [16, 0, 0],
        "override": { "crownColor": [201, 143, 77] },
      },
      {
        "id": "avenue",
        "asset": "pine",
        "slots": [{ "key": "gate", "position": [16, 0, 14] }],
      },
    ],
  }
}
