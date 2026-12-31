///|
test "short search checks only the selected pair and keeps broken entries browsable" {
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
  guard p.discover_short("珊瑚", book, terms~) is Object(found) &&
    found["hits"] is Array([Object(h)]) &&
    p.discover_short("珊瑚 林地", book, terms~) is Object(blocked) &&
    blocked["hint"] is String(reason) else {
    fail("missing metadata or incompatible pair diagnostic")
  }
  assert_eq(h["id"], "bay:missing@1")
  assert_eq(blocked["hits"], [])
  assert_true(reason.contains("game/not-built@1"))
  fails_with(
    () => ignore(p.example_with("forge/field@1", "bay:missing@1", book)),
    "game/not-built@1",
  )
}

///|
test "ground cover, a single grass patch and placing a specific asset stay separate" {
  let book = @project.catalog()
  let p = @recipe.Project::new()
  let terms = @project.creator_terms()
  fn first(text : String) -> Json raise {
    guard p.discover_short(text, book, terms~) is Object(page) &&
      page["hits"] is Array([Object(hit), ..]) else {
      fail(text)
    }
    hit["next"]
  }
  for
    text in [
      "铺草", "草坪", "自动铺草", "铺满草地", "草地 铺满", "把草地铺满",
    ] {
    assert_eq(first(text), ["world-plan", "草稿.json", "NEW"])
  }
  assert_eq(first("草地"), ["show", "forge/grass@1.1.0", "--example"])
  assert_eq(first("铺满树"), first("树 林地"))
  assert_eq(first("砖 铺满"), [
    "show", "forge/pave@1.0.0", "--example", "--with", "forge/brick@1.0.0",
  ])
  assert_eq(first("沿路种树"), [
    "show", "studio/along@1", "--example", "--with", "forge/tree@1.5.0",
  ])
  guard p.discover_short(
      "forge/pave@1.0.0",
      book,
      terms~,
      with_asset="forge/tree@1.5.0",
    )
    is Object(page) else {
    fail("missing search result")
  }
  assert_eq(page["total"], 0)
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
  assert_eq(hit["next"], ["show", "forge/tree@1.5.0", "--example"])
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
