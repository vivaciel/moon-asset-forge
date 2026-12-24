///|
fn fit(span : Double, length : Double, gap : Double) -> Int32 {
  ((span + gap) / (length + gap) + 1.0e-9).floor().to_int()
}

///|
fn pave(
  area : @forge.Area,
  unit : @forge.Footprint,
  p : @forge.Params,
  _seed : Int32,
) -> @forge.Plan raise {
  guard unit.size is Some(s) else {
    raise @forge.Invalid("requires rectangular footprint")
  }
  let gap = @forge.num(p, "gap")
  let rotate = p.get("alternate") is Some(True)
  if rotate && (s.x - s.z).abs() > 1.0e-9 {
    raise @forge.Invalid("params.alternate requires square footprint")
  }
  let nx = fit(area.width, s.x, gap)
  let nz = fit(area.depth, s.z, gap)
  if nx.to_double() * nz.to_double() > 20000 {
    raise @forge.Invalid("placement budget exceeded")
  }
  let placements : Array[@forge.Placement] = []
  if nx > 0 {
    for z in 0..<nz {
      for x in 0..<nx {
        let pos = @forge.vec(
          s.x / 2 + x.to_double() * (s.x + gap),
          0,
          s.z / 2 + z.to_double() * (s.z + gap),
        )
        let yaw = if rotate && (x + z) % 2 == 1 { 90.0 } else { 0.0 }
        placements.push({
          key: "r\{z}c\{x}",
          pose: @forge.transform(pos, yaw~),
        })
      }
    }
  }
  { placements, warnings: [], }
}
