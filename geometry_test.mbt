///|
test "transform composition includes child offset and uniform scale" {
  let root = @moon_asset_forge.transform(
    @moon_asset_forge.vec(1, 2, 3),
    yaw=90,
    scale=2,
  )
  let child = @moon_asset_forge.transform(
    @moon_asset_forge.vec(1, 0, 0),
    pitch=30,
  )
  let v = @moon_asset_forge.vec(0, 0, 0)
  let p = root.compose(child).apply(v)
  assert_true((p.x - 1).abs() < 1.0e-10)
  assert_eq(p.y, 2.0)
  assert_eq(p.z, 1.0)
}

///|
test "invalid numeric parameters" {
  let result = Some(
    @moon_asset_forge.number(Json::number(1.0 / 0.0), "depth", 0, 1),
  ) catch {
    _ => None
  }
  assert_true(result is None)
}
