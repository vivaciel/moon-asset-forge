///|
test "short search pairs a tagged object with a rule and validates only on demand" {
  let book = @project.catalog()
  let p = @recipe.Project::new()
  let terms = @project.creator_terms()
  p.add(
    {
      "assets": [
        { "id": "shell", "source": "forge/brick@1.0.0" },
        { "id": "puff", "source": "forge/rounded-box@1" },
        { "id": "missing", "source": "game/not-built@1" },
      ],
      "about": {
        "shell": { "purpose": "海边捡的", "tags": ["海贝"] },
        "puff": { "purpose": "靠垫", "tags": ["沙发"] },
        "missing": { "purpose": "未编译", "tags": ["珊瑚"] },
      },
    },
    "bay",
    "project",
  )
  guard p.discover_short("用海贝砌墙", book, terms~) is Object(m) &&
    m["hits"] is Array([Object(hit)]) else {
    fail("missing pair")
  }
  assert_eq(hit["next"], [
    "show", "forge/wall@1.0.0", "--example", "--with", "bay:shell@1",
  ])
  guard p.discover_short("砖", book, terms~) is Object(view) &&
    view["hits"] is Array(hits) else {
    fail("missing simple query")
  }
  assert_false(hits.any(h => h is Object(r) && r["id"] == "bay:puff@1"))
  guard p.discover_short("珊瑚 林地", book, terms~) is Object(found) &&
    found["hits"] is Array([Object(h)]) else {
    fail("should only inspect metadata")
  }
  assert_eq(h["next"], [
    "show", "forge/field@1", "--example", "--with", "bay:missing@1",
  ])
  fails_with(
    () => ignore(p.example_with("forge/field@1", "bay:missing@1", book)),
    "game/not-built@1",
  )
}

///|
test "short search does not invent a material from an adjective or a wrong version" {
  let book = @project.catalog()
  let p = @recipe.Project::new()
  let terms = @project.creator_terms()
  for
    text in [
      "林地 种子", "树莓 林地", "用石榴树种一片森林", "forge/tree@1 林地",
    ] {
    guard p.discover_short(text, book, terms~) is Object(answer) else {
      fail("missing result")
    }
    assert_eq(answer["total"], 0)
  }
  guard p.discover_short("树 种子", book, terms~) is Object(seed) &&
    seed["hits"] is Array([Object(hit)]) else {
    fail("missing generator")
  }
  assert_eq(hit["next"], ["show", "forge/tree@1.1.0", "--example"])
  guard p.discover_short("森林", book, terms~, with_asset="forge/tree@1.1.0")
    is Object(forest) &&
    forest["hits"] is Array([Object(first)]) else {
    fail("missing rule")
  }
  assert_eq(first["next"], [
    "show", "forge/field@1", "--example", "--with", "forge/tree@1.1.0",
  ])
  fails_with(() => ignore(p.discover_short("树", book, offset=-1)), "offset")
  fails_with(
    () => ignore(p.discover_short("树", book, with_asset="@")),
    "--with",
  )
}
