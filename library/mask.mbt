///|
/// Structured validation runs for ordinary parameters and nested rules
/// overrides, even if no instances are ultimately placed.
fn check_grid(grid : Json, path : String) -> Unit raise {
  guard grid is Array(rows) && rows.length() >= 1 && rows.length() <= 128 else {
    raise @forge.Invalid(path + ": expected 1..128 rows")
  }
  let mut columns = 0
  for r, row in rows {
    let at = "\{path}[\{r}]"
    guard row is Array(cells) && cells.length() >= 1 && cells.length() <= 128 else {
      raise @forge.Invalid(at + ": expected 1..128 columns")
    }
    if r == 0 {
      columns = cells.length()
    } else if cells.length() != columns {
      raise @forge.Invalid(at + ": expected \{columns} columns")
    }
    for c, cell in cells {
      guard cell is Number(n, ..) && n >= 0 && n <= 255 && n == n.floor() else {
        raise @forge.Invalid("\{at}[\{c}]: expected integer in [0, 255]")
      }
    }
  }
}

///|
fn mask(
  space : @forge.Space,
  unit : @forge.Footprint,
  p : @forge.Params,
  seed : Int32,
) -> @forge.Plan raise {
  guard space is Rect(area) && area.width > 0 && area.depth > 0 else {
    raise @forge.Invalid(
      "mask: expected rectangle with positive width and depth",
    )
  }
  let (width, depth) = match (unit.size, unit.radius) {
    (Some(s), None) => (s.x, s.z)
    (None, Some(r)) => (2 * r, 2 * r)
    _ => raise @forge.Invalid("mask: expected exactly one of size or radius")
  }
  guard p.get("grid") is Some(Array(rows)) &&
    !rows.is_empty() &&
    rows[0] is Array(first) &&
    !first.is_empty() else {
    raise @forge.Invalid("mask: expected grid")
  }
  let dx = area.width / first.length().to_double()
  let dz = area.depth / rows.length().to_double()
  // Allow only roundoff from dividing the area, e.g. 0.3 m / 3.
  if width > dx * (1 + 1.0e-12) || depth > dz * (1 + 1.0e-12) {
    raise @forge.Invalid(
      "mask: footprint [\{width},\{depth}] exceeds cell [\{dx},\{dz}] (X,Z). Use a coarser grid or a larger area.",
    )
  }
  let placements : Array[@forge.Placement] = []
  for r, row in rows {
    guard row is Array(cells) else {
      raise @forge.Invalid("mask: expected row")
    }
    for c, cell in cells {
      guard cell is Number(n, ..) else {
        raise @forge.Invalid("mask: expected gray value")
      }
      if n == 0 {
        continue
      }
      let key = "r\{r}c\{c}"
      if n == 255 || @forge.sample(seed, "mask/" + key) < n / 255 {
        placements.push({
          key,
          pose: @forge.at(
            (c.to_double() + 0.5) * dx,
            0,
            (r.to_double() + 0.5) * dz,
          ),
        })
      }
    }
  }
  { placements, warnings: [], }
}

///|
fn register_mask(book : @forge.Catalog) -> Unit raise {
  let id = "forge/mask@1"
  let example : Json = {
    "format": 1,
    "seed": 42,
    "assets": [{ "id": "tile", "source": "forge/brick@1.0.0" }],
    "scene": [
      {
        "id": "pattern",
        "asset": "tile",
        "rule": id,
        "width": 0.72,
        "depth": 0.24,
        "params": { "grid": [[255, 128, 0], [0, 255, 255]] },
      },
    ],
  }
  @forge.register(book, {
    id,
    purpose: "灰度遮罩按格中心布置，逐格独立取样",
    tags: ["mask", "蒙版", "灰度", "遮罩", "密度", "网格"],
    contract: "矩形宽深须为正。左上角为局部原点，列向 +X，行向 +Z。矩形底面或圆直径须放入一格。键从 r0c0 开始",
    fields: {
      "grid": @forge.field(
        Structured("1..128 × 1..128 integer [0, 255]", check_grid),
        [[255]],
        "按行给等长数组。0 禁放，255 必放，其余按灰度值 / 255 的概率放置",
      ),
    },
    algorithm: Spatial("library/mask.mbt#mask", example, mask),
  })
}
