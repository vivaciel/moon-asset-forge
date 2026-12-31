///|
/// Cut each corner at the tangent points. A line and a circular arc both
/// lower to the sweep's cubic chain so sockets, frames and mesh agree.
fn draw_bends(p : Obj, radius : Double) -> Unit raise {
  let rows = arr(p, "path", "--params")
  let n = rows.length()
  guard n >= 2 && n <= 257 else {
    raise @forge.Invalid("bend 需要 2 到 257 个 path 点")
  }
  let points = Array::makei(n, i => {
    @forge.vector(rows[i], "path[\{i}]", -10000, 10000)
  })
  guard points[0] != points[n - 1] else {
    raise @forge.Invalid(
      "bend 只用于开放折线，请去掉 path 末尾重复的首点",
    )
  }
  if n == 2 {
    if !p.contains("steps") {
      p["steps"] = 1
    }
    return
  }
  let edges = Array::makei(n - 1, i => {
    let d = points[i + 1].plus(points[i].times(-1))
    let length = (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
    guard length >= 1.0e-9 else {
      raise @forge.Invalid(
        "bend 请去掉 path[\{i}] 与 path[\{i + 1}] 的重复点",
      )
    }
    (d.times(1 / length), length)
  })
  let controls = [rows[0]]
  // Limit each cubic to a quarter turn. Half-angle identities give
  // the exact mid-arc tangent and the standard 4R/3 tan(angle/4) handle.
  fn arc(
    start : @forge.Vec,
    a : @forge.Vec,
    end : @forge.Vec,
    b : @forge.Vec,
    cosine : Double,
  ) -> Unit raise {
    let half = ((1.0 + cosine) / 2).sqrt()
    if cosine < -1.0e-12 {
      let tangent = a.plus(b).unit()
      let mid = start.plus(
        a.plus(tangent).times(radius * ((1.0 - half) / (1.0 + half)).sqrt()),
      )
      arc(start, a, mid, tangent, half)
      arc(mid, tangent, end, b, half)
    } else {
      let handle = 4.0 * radius / 3 * ((1.0 - cosine) / 2).sqrt() / (1.0 + half)
      controls.push(start.plus(a.times(handle)).to_json())
      controls.push(end.plus(b.times(-handle)).to_json())
      controls.push(end.to_json())
    }
  }
  let mut previous = 0.0
  let mut cursor = points[0]
  for i in 1..<n {
    let (a, length) = edges[i - 1]
    let b = if i == n - 1 { a } else { edges[i].0 }
    let cosine = (a.x * b.x + a.y * b.y + a.z * b.z).clamp(min=-1, max=1)
    guard cosine > -1 + 1.0e-12 else {
      raise @forge.Invalid("bend 无法在 path[\{i}] 原路折返")
    }
    let cut = if i == n - 1 || cosine >= 1 - 1.0e-12 {
      0.0
    } else {
      radius * ((1.0 - cosine) / (1.0 + cosine)).sqrt()
    }
    let gap = length - previous - cut
    guard gap >= -1.0e-9 else {
      raise @forge.Invalid(
        "bend 过大，path[\{i - 1}] 到 path[\{i}] 只有 \{length} 米，转角需 \{previous + cut} 米。请减小半径或拉长这段直线",
      )
    }
    if gap > 1.0e-9 {
      let entry = points[i].plus(a.times(-cut))
      controls.push(cursor.plus(a.times(gap / 3)).to_json())
      controls.push(entry.plus(a.times(-gap / 3)).to_json())
      controls.push(entry.to_json())
      cursor = entry
    }
    if cut > 0 {
      let exit = if i == n - 2 && (edges[i].1 - cut).abs() <= 1.0e-9 {
        points[n - 1]
      } else {
        points[i].plus(b.times(cut))
      }
      arc(cursor, a, exit, b, cosine)
      cursor = exit
    }
    previous = cut
  }
  guard controls.length() <= 257 else {
    raise @forge.Invalid(
      "bend 展开后超过 257 个控制点，请减少转角或分段画",
    )
  }
  p["path"] = Json::array(controls)
  p["bezier"] = true
}
