///|
test "open glazing and showcase share real pane geometry and mating sockets" {
  let book = @library.catalog()
  let rt = @forge.Runtime::new(book)
  let p : @forge.Params = {
    "width": 1.6,
    "height": 2.2,
    "depth": 0.4,
    "columns": 2,
    "transom": 0.21,
    "head": 0.18,
    "sill": 0.86,
    "back": false,
  }
  let leaf = rt.run("wall", "forge/glazing@1", p, 7)
  assert_eq(leaf.bounds.size, Some(@forge.vec(1.6, 0.4, 2.2)))
  close_vector(leaf.socket("glass").position, @forge.vec(0, 0.388, -0.34))
  assert_eq(leaf.children.length(), 12)
  p["back"] = true
  p["shelves"] = 1
  let shop = rt.run("wall", "forge/glazing@1", p, 7)
  assert_eq(shop.children.length(), leaf.children.length() + 7)
  close_vector(shop.socket("shelf1").position, @forge.vec(0, 0.15734, -0.349))
  assert_false(leaf.sockets.contains("deck"))
  let standing = shop.place(@forge.transform(@forge.vec(0, 1.1, 0), pitch=90))
  close_vector(standing.socket("deck").position, @forge.vec(0, 0.908, 0.181))
  close_vector(
    standing.socket("shelf1").apply(@forge.vec(0, 0.5, 0)),
    @forge.vec(0, 1.949, 0.15734),
  )
  let pane = leaf.children[8]
  assert_eq(pane.slot, Some("pane"))
  assert_eq(pane.pose, shop.children[8].pose)
  assert_eq(pane.config, shop.children[8].config)
  for child in shop.children {
    let size = child.bounds.box_size()
    let pos = child.pose.position
    assert_true(pos.x.abs() + size.x / 2 <= 0.800001)
    assert_true(pos.z.abs() + size.z / 2 <= 1.100001)
    assert_true(pos.y >= 0 && pos.y + size.y <= 0.400001)
    if child.slot == Some("strip") || child.slot == Some("lining") {
      assert_true(pos.y + size.y < pane.pose.position.y)
    }
    assert_true(child.draw is Some(_))
  }
  let unlit = rt.run("unlit", "forge/glazing@1", { "light": false }, 1)
  assert_false(unlit.children.any(child => child.slot == Some("strip")))
}

///|
test "glazing rejects impossible openings and local changes that break the seal" {
  let book = @library.catalog()
  let rt = @forge.Runtime::new(book)
  for
    (input, message) in (
      [
        ({ "shelves": 2, "back": false }, "shelves"),
        ({ "depth": 0.08 }, "depth"),
        ({ "columns": 16, "width": 0.4 }, "dividers"),
        ({ "head": 0.6, "sill": 0.8 }, "sill"),
        ({ "transom": 0.001 }, "dividers"),
        ({ "columns": 18 }, "columns"),
      ] : Array[(@forge.Params, String)]) {
    fails_with(
      () => ignore(rt.run("test", "forge/glazing@1", input, 1)),
      message,
    )
  }
  let altered = @forge.Runtime::new(book, patch=(key, _) => {
    if key == "test/pane" {
      { "size": [1, 1, 1] }
    } else {
      {}
    }
  })
  fails_with(
    () => ignore(altered.run("test", "forge/glazing@1", {}, 1)),
    "glazing parent",
  )
}
