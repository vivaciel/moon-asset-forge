///|
/// Project geometry lives outside the registry. The returned document is
/// self-contained and can be rebuilt without calling this function.
pub fn recipe(width : Double) -> Json raise {
  let w = @forge.number(Json::number(width), "yard.width", 5.76, 12)
  let mid = w / 2
  let depth = 5.04
  let wing = mid - 0.72
  let brick = "forge/brick@1.0.0"
  let wall = "forge/wall@1.0.0"
  let scatter = "forge/scatter@1.0.0"
  let pave = "forge/pave@1.0.0"
  let assets : Array[Json] = [
    {
      "id": "blue",
      "source": brick,
      "params": { "color": [91, 110, 126], "variation": 15 },
    },
    { "id": "red", "source": brick, "params": { "color": [178, 83, 53] } },
    {
      "id": "old",
      "source": brick,
      "params": { "color": [157, 132, 98], "variation": 24 },
    },
    {
      "id": "pair",
      "size": [0.24, 0.06, 0.24],
      "children": [
        { "id": "a", "asset": "blue", "position": [0, 0, -0.06] },
        { "id": "b", "asset": "blue", "position": [0, 0, 0.06] },
      ],
    },
    {
      "id": "earth",
      "source": brick,
      "params": {
        "width": w,
        "depth": depth,
        "height": 0.12,
        "color": [116, 139, 79],
      },
    },
    {
      "id": "post",
      "source": brick,
      "params": {
        "width": 0.11,
        "height": 1.68,
        "depth": 0.11,
        "color": [110, 64, 40],
      },
    },
    {
      "id": "tall",
      "source": brick,
      "params": {
        "width": 0.11,
        "height": 2.02,
        "depth": 0.11,
        "color": [110, 64, 40],
      },
    },
    {
      "id": "beam",
      "source": brick,
      "params": {
        "width": 2.74,
        "height": 0.11,
        "depth": 0.12,
        "color": [98, 52, 31],
      },
    },
    { "id": "clay", "source": "forge/tile@1.0.0" },
    { "id": "grass", "source": "forge/grass@1.0.0" },
    { "id": "pine", "source": "forge/tree@1.0.0", "params": { "taper": 0.65 } },
    {
      "id": "maple",
      "source": "forge/tree@1.0.0",
      "params": { "height": 1.8, "taper": 0.13 },
    },
  ]
  let scene : Array[Json] = [
    { "id": "base", "asset": "earth", "position": [mid, -0.12, depth / 2] },
    {
      "id": "north",
      "rule": wall,
      "asset": "blue",
      "width": w,
      "depth": 0.96,
      "position": [0, 0, 0.06],
    },
    {
      "id": "west",
      "rule": wall,
      "asset": "blue",
      "width": depth - 0.24,
      "depth": 0.72,
      "position": [0.06, 0, 0.12],
      "yaw": -90,
    },
    {
      "id": "east",
      "rule": wall,
      "asset": "blue",
      "width": depth - 0.24,
      "depth": 0.72,
      "position": [w - 0.06, 0, 0.12],
      "yaw": -90,
    },
    {
      "id": "left",
      "rule": wall,
      "asset": "blue",
      "width": wing,
      "depth": 0.6,
      "position": [0, 0, depth - 0.06],
    },
    {
      "id": "right",
      "rule": wall,
      "asset": "blue",
      "width": wing,
      "depth": 0.6,
      "position": [mid + 0.72, 0, depth - 0.06],
    },
    {
      "id": "front",
      "rule": pave,
      "asset": "pair",
      "width": 1.2,
      "depth": 2.88,
      "params": { "alternate": true },
      "position": [mid - 0.6, 0, 2.16],
    },
    {
      "id": "rear",
      "rule": pave,
      "asset": "pair",
      "width": 1.2,
      "depth": 1.68,
      "params": { "alternate": true },
      "position": [mid + 0.6, 0, 2.16],
      "yaw": 180,
      "override": { "color": [178, 83, 53] },
    },
    {
      "id": "patio",
      "rule": pave,
      "asset": "old",
      "width": 2.16,
      "depth": 1.68,
      "position": [mid - 2.76, 0, 0.48],
    },
    {
      "id": "sill",
      "rule": pave,
      "asset": "red",
      "width": 1.2,
      "depth": 0.12,
      "position": [mid - 0.6, 0, 0.36],
    },
    { "id": "nw", "asset": "tall", "position": [mid - 2.61, 0, 0.54] },
    { "id": "ne", "asset": "tall", "position": [mid - 0.27, 0, 0.54] },
    { "id": "sw", "asset": "post", "position": [mid - 2.61, 0, 1.92] },
    { "id": "se", "asset": "post", "position": [mid - 0.27, 0, 1.92] },
    { "id": "ridge", "asset": "beam", "position": [mid - 1.44, 2.02, 0.54] },
    { "id": "eave", "asset": "beam", "position": [mid - 1.44, 1.68, 1.92] },
    {
      "id": "shed",
      "rule": "forge/roof@1.0.0",
      "asset": "clay",
      "width": 2.88,
      "depth": 2.07,
      "position": [mid - 2.88, 2.195, 0.28],
      "pitch": 14,
    },
    { "id": "gateTree", "asset": "maple", "position": [mid - 1.45, 0, 3.83] },
    {
      "id": "grove",
      "asset": "pine",
      "rule": scatter,
      "width": mid - 1.06,
      "depth": 4.5,
      "position": [mid + 0.82, 0, 0.22],
      "params": { "count": 3, "gap": 0.12 },
    },
    {
      "id": "lawn",
      "asset": "grass",
      "rule": scatter,
      "width": mid - 1.06,
      "depth": 4.5,
      "position": [mid + 0.82, 0, 0.22],
      "seed": 12,
      "params": { "count": 155 },
    },
    {
      "id": "garden",
      "asset": "grass",
      "rule": scatter,
      "width": mid - 1.06,
      "depth": 2.4,
      "position": [0.22, 0, 2.36],
      "params": { "count": 90 },
    },
  ]
  {
    "format": 1,
    "seed": 202612,
    "about": {
      "pine": {
        "purpose": "松树预设，可调树冠收窄比例",
        "tags": ["松树", "针叶树"],
      },
    },
    "assets": assets,
    "scene": scene,
    "edits": [
      {
        "id": "gateTree",
        "asset": "maple",
        "params": { "crownColor": [211, 109, 42] },
      },
    ],
  }
}
