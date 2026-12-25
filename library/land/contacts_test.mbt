///|
test "paving counts edge and width contacts but not corners or row wrap" {
  let s = @land.Surface::new(@forge.vec(0, 0, 0), 10, 10, 1, step=1)
  s.pave([
    { "id": "east", "points": [[8, 0], [9, 0]] },
    { "id": "west", "points": [[0, 1], [1, 1]] },
    { "id": "diagonal", "points": [[2, 2], [3, 2]] },
    { "id": "wide", "points": [[3, 4], [6, 4]], "width": 3 },
    { "id": "a", "points": [[3, 5], [4, 5]] },
    { "id": "along", "points": [[5, 5], [6, 5]] },
  ])
  guard s.road_contacts() is Some(links) else { fail("unexpected budget") }
  assert_eq(links["east"], [])
  assert_eq(links["west"], [])
  assert_eq(links["diagonal"], ["wide"])
  assert_eq(links["wide"], ["a", "along", "diagonal"])
  assert_eq(links["a"], ["along", "wide"])
}

///|
test "a dense road graph returns unknown rather than partial results" {
  let s = @land.Surface::new(@forge.vec(0, 0, 0), 100, 4, 5, step=1)
  let roads : Array[Json] = Array::makei(201, i => {
    "id": "lane" + i.to_string(),
    "points": [[0, 0], [99, 0]],
  })
  s.pave(roads)
  assert_true(s.road_contacts() is None)
}
