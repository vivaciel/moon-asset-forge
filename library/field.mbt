///|
/// One stable candidate per cell. Reserve room for the largest allowed
/// instance before sampling. Density, colour and individual random
/// draws do not feed back into the other candidate positions.
fn field_plan(
  space : @forge.Space,
  unit : @forge.Footprint,
  p : @forge.Params,
  seed : Int32,
) -> @forge.Plan raise {
  guard space is Rect(area) else {
    raise @forge.Invalid("field: expected a rectangle")
  }
  let minimum = @forge.num(p, "minScale")
  let maximum = @forge.num(p, "maxScale")
  if maximum < minimum {
    raise @forge.Invalid("field: maxScale must be at least minScale")
  }
  guard p.get("grid") is Some(Array(grid)) &&
    !grid.is_empty() &&
    grid[0] is Array(first) &&
    !first.is_empty() else {
    raise @forge.Invalid("field: expected mask")
  }
  // The automatic spacing depends on the reserved unit, not on the
  // random draw. Snap counts to whole mask cells, never shrink a unit.
  let radius = ground_radius(unit)
  fn count(key : String, span : Double, divisions : Int32) -> Int32 {
    let n = @forge.num(p, key).to_int()
    if n != 0 {
      return n
    }
    let fit = (span / (6 * radius)).min(20001.0).floor().to_int()
    (fit / divisions).max(1) * divisions
  }
  let columns = count("columns", area.width, first.length())
  let rows = count("rows", area.depth, grid.length())
  if columns * rows > 20000 {
    raise @forge.Invalid(
      "field: at most 20000 cells per call. Set smaller columns and rows or split the area.",
    )
  }
  if rows % grid.length() != 0 || columns % first.length() != 0 {
    raise @forge.Invalid(
      "field: rows and columns must be multiples of the mask dimensions",
    )
  }
  let dx = area.width / columns.to_double()
  let dz = area.depth / rows.to_double()
  let jitter = if p.get("jitter") is Some(String("auto")) {
    (1.5 * radius).min((dx.min(dz) / 2 - radius * maximum).max(0.0))
  } else {
    @forge.num(p, "jitter")
  }
  let required = 2.0 * (radius * maximum + jitter)
  if required > dx + 1.0e-9 || required > dz + 1.0e-9 {
    raise @forge.Invalid(
      "field: need cell width and depth >= \{required} m, got [\{dx},\{dz}]. Reduce jitter, maxScale, columns or rows.",
    )
  }
  let density = @forge.num(p, "density")
  let turn = @forge.num(p, "turn")
  let placements : Array[@forge.Placement] = []
  for r in 0..<rows {
    guard grid[r / (rows / grid.length())] is Array(band) else {
      raise @forge.Invalid("field: expected mask row")
    }
    for c in 0..<columns {
      guard band[c / (columns / band.length())] is Number(weight, ..) else {
        raise @forge.Invalid("field: expected mask value")
      }
      let key = "r\{r}c\{c}"
      let probability = density * weight / 255
      if probability == 0 ||
        (probability < 1 && @forge.sample(seed, key + "/keep") >= probability) {
        continue
      }
      let x = (c.to_double() + 0.5) * dx +
        (2.0 * @forge.sample(seed, key + "/x") - 1) * jitter
      let z = (r.to_double() + 0.5) * dz +
        (2.0 * @forge.sample(seed, key + "/z") - 1) * jitter
      let yaw = (2.0 * @forge.sample(seed, key + "/turn") - 1) * turn
      let scale = minimum +
        (maximum - minimum) * @forge.sample(seed, key + "/size")
      placements.push({
        key,
        pose: @forge.transform(@forge.vec(x, 0, z), yaw~, scale~),
      })
    }
  }
  { placements, warnings: [], }
}

///|
fn register_field(book : @forge.Catalog) -> Unit raise {
  let id = "forge/field@1"
  let example : Json = {
    "format": 1,
    "seed": 320,
    "assets": [{ "id": "pine", "source": "forge/tree@1.0.0" }],
    "spaces": [
      { "id": "slope", "width": 24, "depth": 24 },
      { "id": "bank", "width": 24, "depth": 24, "position": [24, 0, 0] },
    ],
    "scene": [
      {
        "id": "highland",
        "asset": "pine",
        "space": "slope",
        "rule": id,
        "override": { "crownColor": [45, 109, 88], "height": 3.6 },
        "params": {
          "columns": 6,
          "rows": 6,
          "density": 0.85,
          "jitter": 1,
          "minScale": 0.85,
          "maxScale": 1.5,
          "grid": [[255, 0, 255], [255, 0, 255]],
        },
      },
      {
        "id": "riverside",
        "asset": "pine",
        "space": "bank",
        "rule": id,
        "override": { "crownColor": [212, 128, 42], "height": 2.4 },
        "params": {
          "columns": 6,
          "rows": 6,
          "density": 0.5,
          "jitter": 1.35,
          "minScale": 0.65,
          "maxScale": 1.05,
        },
      },
      {
        "id": "avenue",
        "asset": "pine",
        "override": { "crownColor": [111, 154, 71], "height": 2.1 },
        "slots": [
          { "key": "gate", "position": [6, 0, 28] },
          { "key": "library", "position": [12, 0, 28] },
          { "key": "square", "position": [24, 0, 28] },
        ],
      },
    ],
  }
  @forge.register(book, {
    id,
    purpose: "分区散布，按格独立随机位置、朝向和大小，遮罩可留空",
    tags: [
      "野外", "林地", "区域", "随机", "散布", "密度", "大小", "植被",
      "field",
    ],
    contract: "矩形内每格至多一件，默认按占地估算行列和偏移。改区域颜色用 override，指定空位用 slots。",
    fields: {
      "columns": @forge.field(
        Count(0, 20000),
        0,
        "沿 X 列数，0 按占地自动估算，行列乘积最多 20000",
      ),
      "rows": @forge.field(
        Count(0, 20000),
        0,
        "沿 Z 行数，0 按占地自动估算，行列乘积最多 20000",
      ),
      "density": @forge.field(
        Numeric(0, 1),
        0.75,
        "每格保留概率，再乘遮罩灰度比例",
      ),
      "grid": @forge.field(
        Structured("1..128 × 1..128 integer [0, 255]", check_grid),
        [[255]],
        "矩形灰度遮罩，0 禁放，255 不衰减。行列数须分别整除候选行列数",
      ),
      "minScale": @forge.field(Numeric(0.001, 100), 0.85, "最小等比缩放"),
      "maxScale": @forge.field(
        Numeric(0.001, 100),
        1.15,
        "最大等比缩放，不能小于 minScale",
      ),
      "jitter": @forge.field(
        Structured("auto | number [0, 10000]", (v, at) => {
          if v != "auto" {
            ignore(@forge.number(v, at, 0, 10000))
          }
        }),
        "auto",
        "离格心的随机偏移上限，每轴米数。auto 根据占地和剩余空间估算",
      ),
      "turn": @forge.field(
        Numeric(0, 180),
        180,
        "随机偏航角正负上限（度），0 保持朝向",
      ),
    },
    algorithm: Spatial("library/field.mbt#field_plan", example, field_plan),
  })
}
