///|
test "art directions, renderer settings and reusable scenes have separate next steps" {
  let p = @recipe.Project::new()
  let book = @project.catalog()
  let art : Json = {
    "format": "forge-art@1",
    "id": "toy@1",
    "purpose": "色块",
    "tags": ["夜色"],
    "shape": "大形",
    "focus": "一处亮部",
    "palette": {},
    "next": ["ignored"],
  }
  let profiles : Array[Json] = [
    art,
    {
      "format": "forge-render@1",
      "id": "toy@1",
      "purpose": "色块",
      "tags": ["夜色"],
      "effect": "压暗",
      "settings": {},
    },
  ]
  for (scope, name) in [("画风", "art"), ("渲染", "render")] {
    let page = p.discover_short("夜色", book, profiles~, section=name)
    assert_eq(page, p.discover_short(scope + " 夜色", book, profiles~))
    guard page is Object(m) && m["hits"] is Array([Object(hit)]) else {
      fail("scoped results")
    }
    assert_eq(m["section"], Json::string(scope))
    assert_eq(hit["next"], ["guide", "--short", name + "/toy@1.json"])
  }
  fails_with(
    () => ignore(p.discover_short("画风", book, profiles=[art, art])),
    "duplicate",
  )
  fails_with(
    () => {
      ignore(
        @recipe.creator_info({
          "format": "forge-scene@1",
          "id": "bad@1",
          "purpose": "场景",
          "tags": ["夜色"],
          "recipe": "../other.json",
        }),
      )
    },
    "project-relative",
  )
  fails_with(
    () => ignore(p.discover_short("画风", book, with_asset="toy@1")),
    "--with",
  )
}

///|
test "tools can use project nouns without displaying the project library" {
  let p = @recipe.Project::new()
  let terms = @project.creator_terms()
  let tools = @project.creator_tools()
  let book = @project.catalog()
  p.add(
    {
      "assets": [{ "id": "shell", "source": "forge/brick@1.0.0" }],
      "about": { "shell": { "purpose": "贝壳", "tags": ["海贝"] } },
    },
    "bay",
    "project",
  )
  let answer = p.discover_short(
    "用海贝砌墙",
    book,
    tools~,
    terms~,
    section="tools",
  )
  guard answer is Object(m) && m["hits"] is Array([Object(h)]) else {
    fail("missing tool")
  }
  assert_eq(h["next"], [
    "show", "forge/wall@1.0.0", "--example", "--with", "bay:shell@1",
  ])
  guard p.discover_short("海贝", book, tools~, terms~, section="tools")
    is Object(info) else {
    fail("missing search")
  }
  assert_eq(info["total"], 0)
}

///|
test "draft follows resolved references, measured cylinders and real replacement guards" {
  let book = @project.catalog()
  let p = @recipe.Project::new()
  p.add(
    {
      "assets": [
        {
          "id": "custom",
          "source": "forge/block@1",
          "params": { "size": [1.35, 2, 3] },
        },
        {
          "id": "shift",
          "external": "g",
          "version": "1",
          "size": [1, 1, 1],
          "anchor": [1, 0, 0],
        },
        {
          "id": "wrong",
          "size": [1, 1, 1],
          "children": [{ "id": "over", "asset": "custom" }],
        },
      ],
    },
    "demo",
    "project",
  )
  let doc = p.draft_example(
    ["demo:custom@1", "demo:custom@1", "forge/tree@1.1.0"],
    book,
  )
  guard doc is Object(m) &&
    m["assets"] is Array([Object(spec), _, Object(proxy), Object(tree)]) else {
    fail("expected shared declarations")
  }
  assert_eq(spec["ref"], "demo:custom@1")
  assert_eq(proxy["params"], { "size": [1.35, 2, 3] })
  assert_eq(tree["params"], { "size": [1.04, 2.1, 1.04] })
  assert_eq(@recipe.build(p.expand(doc), book, draft=true).count(), 3)
  fails_with(() => ignore(p.draft_example([], book)), "精确")
  fails_with(
    () => ignore(p.draft_example(["demo:wrong@1"], book)),
    "child exceeds",
  )
  fails_with(() => ignore(p.draft_example(["demo:shift@1"], book)), "锚点")
  fails_with(
    () => ignore(p.draft_example(["forge/grass@1.0.0"], book)),
    "带高度",
  )
}

///|
test "topic suggestions use real queries and never displace local entries" {
  let p = @recipe.Project::new()
  let book = @project.catalog()
  let terms = @project.creator_terms()
  let tools = @project.creator_tools()
  let topics = @project.creator_topics()
  fn lookup(query : String, offset : Int32) -> Json raise {
    p.discover_short(query, book, topics~, terms~, tools~, offset~)
  }
  guard lookup("", 0) is Object(index) &&
    index["资产"] is Object(assets) &&
    assets["自然植被"] is Array(options) &&
    index["工具"] is Object(methods) else {
    fail("missing map")
  }
  assert_eq(methods["从零起形"], ["自由起形", "剪影", "弯线"])
  assert_true(options.contains("树"))
  assert_false(options.contains("松树"))
  assert_eq(index["画风"], [])
  guard lookup("从零起形", 0) is Object(a) &&
    a["hits"] is Array([Object(first), ..]) &&
    lookup("从零起形", 3) is Object(b) &&
    b["hits"] is Array([Object(fourth), ..]) else {
    fail("topic should paginate")
  }
  assert_eq(first["next"], ["search", "自由起形"])
  assert_eq(fourth["query"], "旋转剖面")
  assert_eq(a["nextOffset"], 3)
  assert_eq(b["nextOffset"], Json::null())
  guard lookup("自然植被", 0) is Object(page) && page.contains("topic") else {
    fail("missing theme")
  }
  p.add(
    {
      "assets": [{ "id": "island", "source": "forge/block@1" }],
      "about": { "island": { "tags": ["自然植被"] } },
    },
    "bay",
    "local",
  )
  guard lookup("自然植被", 0) is Object(direct) &&
    direct["hits"] is Array([Object(named)]) else {
    fail("lost local item")
  }
  assert_eq(named["id"], "bay:island@1")
  assert_false(direct.contains("topic"))
}

///|
test "sampled browsing respects domains and leaves ordinary results alone" {
  let book = @project.catalog()
  let p = @recipe.Project::new()
  let terms = @project.creator_terms()
  let tools = @project.creator_tools()
  let topics = @project.creator_topics()
  fn pick(n : Int32, section : String) -> Json raise {
    p.discover_short(
      "随便看看",
      book,
      terms~,
      tools~,
      topics~,
      section~,
      sample=n,
    )
  }
  let before = p.discover_short("树 林地", book, terms~, tools~)
  let a = pick(2, "auto")
  assert_eq(a, pick(2, "auto"))
  assert_not_eq(a, pick(12, "auto"))
  guard a is Object(output) && output["hits"] is Array([Object(x), Object(y)]) else {
    fail("expected two populated sections")
  }
  assert_eq(x["section"], "工具")
  assert_eq(y["section"], "资产")
  guard pick(4, "工具") is Object(page) &&
    page["hits"] is Array([Object(a1), Object(a2), Object(a3)]) else {
    fail("expected three different tools")
  }
  assert_not_eq(a1["id"], a2["id"])
  assert_not_eq(a1["id"], a3["id"])
  assert_not_eq(a2["id"], a3["id"])
  assert_eq(before, p.discover_short("树 林地", book, terms~, tools~))
  fails_with(
    () => ignore(p.discover_short("随便看看", book, offset=1)),
    "offset",
  )
}
