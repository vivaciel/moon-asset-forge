///|
/// A short search is a presentation of the catalog. Never replace the ID
/// selected by the author, change a live reference or resolve a mesh here.
priv struct SearchChoice {
  row : Obj
  id : String
  kind : String
  priority : Int32
  source : String
  section : String
  internal : Bool
}

///|
priv struct SearchGroup {
  first : SearchChoice
  more : Array[String]
  score : Int32
}

///|
/// Only an unmodified ref is an alias. In particular, a color override
/// remains a separate option. Broken chains are diagnosed on use.
fn Project::alias_root(self : Project, id : String) -> String {
  let mut key = id
  for _ in 0..<32 {
    guard self.entries.get(key) is Some(entry) else { return id }
    guard entry.raw.length() == 2 && entry.raw.get("ref") is Some(String(link)) else {
      return key
    }
    key = link
  }
  id
}

///|
fn SearchChoice::action(self : SearchChoice, asset : String?) -> Json {
  let title = match self.row.get("purpose") {
    Some(String(label)) => String::from_iter(label.iter().take(48))
    _ => self.id
  }
  let result : Obj = {
    "id": self.id,
    "kind": self.kind,
    "purpose": title,
    "next": search_next(self.row, self.id, self.priority),
  }
  if ["art", "render", "scene", "tool"].contains(self.kind) {
    result["next"] = ["guide", "--short", self.source]
  }
  if self.kind == "technique" &&
    ["mount", "surface", "style", "detail"].contains(self.id) {
    result["help"] = search_help(self.id)
  }
  if self.internal {
    result["part"] = true
  }
  if asset is Some(key) {
    result["next"] = ["show", self.id, "--example", "--with", key]
  }
  if self.row.get("mode") is Some(mode) {
    result["mode"] = mode
  }
  Json::object(result)
}

///|
fn SearchChoice::is_unit(self : SearchChoice) -> Bool {
  ["generator", "component", "preset", "group"].contains(self.kind)
}

///|
/// A compiled tag may describe a parameter shared by unrelated objects.
/// Pair only a named unit, the project's own labels, or an actual ID.
fn SearchChoice::named_unit(
  self : SearchChoice,
  word : String,
  terms : SearchTerms,
) -> Bool {
  let full = self.id.to_lower()
  let name = full.rev_before("@").map(t => t.to_owned()).unwrap_or(full)
  let short = name
    .rev_after(if name.contains(":") { ":" } else { "/" })
    .map(t => t.to_owned())
    .unwrap_or(name)
  self.priority == 2 ||
  [full, name, short].contains(word) ||
  terms.units.contains(terms.aliases.get(word).unwrap_or(word))
}

///|
priv enum Selection {
  All
  Units
  Scenes
  Rules
}

///|
/// Match aliases independently: both words may have synonyms while an
/// authored asset can use one literal tag and one canonical tag.
fn short_match(
  item : SearchChoice,
  words : Array[String],
  aliases : Map[String, String],
  strict : Bool,
) -> Int32? {
  let mut cost = 0
  for word in words {
    let original = match_quality(item.row, item.id, [word])
    let best = match original {
      Some(n) if n <= 1 => n
      _ =>
        if aliases.get(word) is Some(term) &&
          match_quality(item.row, item.id, [term]) is Some(n) &&
          n <= 1 {
          2
        } else {
          guard !strict && original is Some(n) else { return None }
          n + 1
        }
    }
    cost = cost.max(best)
  }
  Some(cost)
}

///|
fn Project::short_groups(
  self : Project,
  rows : Array[SearchChoice],
  words : Array[String],
  selection : Selection,
  aliases : Map[String, String],
) -> Array[SearchGroup] {
  let wants_look = words.any(w => {
    [
      "换色", "配色", "秋色", "换季", "材质", "漆面", "釉面", "外观",
      "倒角", "起翘", "改色", "换材质", "曲面釉",
    ].contains(aliases.get(w).unwrap_or(w))
  })
  let grouped : Map[(String, String), SearchGroup] = Map([])
  for item in rows {
    match selection {
      Rules => if item.kind != "rule" { continue }
      Units => if !item.is_unit() { continue }
      Scenes => if item.kind != "scene" { continue }
      All => ()
    }
    if words.any(w => w.contains("@") && w != item.id.to_lower()) {
      continue
    }
    let browsing = words.length() == 1 && words[0] == ""
    if item.internal &&
      (
        browsing ||
        !words.any(w => {
          item.id.to_lower() == w || item.id.to_lower().contains(":" + w + "@")
        })
      ) {
      continue
    }
    let strict = !(selection is All)
    let quality = if browsing {
      Some(1)
    } else {
      short_match(item, words, aliases, strict)
    }
    guard quality is Some(cost) else { continue }
    // A target noun on an appearance recipe ranks behind the object.
    // A project's own unique names still work without a built-in synonym.
    let look_penalty = if item.kind == "style" &&
      !wants_look &&
      cost != 0 &&
      !browsing {
      17
    } else {
      0
    }
    let family = if item.priority == 1 {
      item.id.rev_before("@").map(s => s.to_owned()).unwrap_or(item.id)
    } else if item.priority == 2 {
      self.alias_root(item.id)
    } else {
      item.id
    }
    let key = (item.kind, family)
    // Prefer a purpose mentioning the task to a matching tag alone.
    let label = if item.row.get("purpose") is Some(String(text)) {
      text.to_lower()
    } else {
      ""
    }
    let describes = words.all(w => {
      label.contains(w) || label.contains(aliases.get(w).unwrap_or(w))
    })
    let starts = label.has_prefix(words[0])
    let placement = words.length() == 1 &&
      aliases.get(words[0]).unwrap_or(words[0]) != "" &&
      item.kind == "rule"
    let bonus = if browsing && item.kind == "tool" {
      -10
    } else if item.kind == "scene" && cost <= 1 {
      4
    } else if item.kind == "style" && wants_look {
      3
    } else if placement && label.contains(words[0]) {
      1
    } else {
      0
    }
    let weight = cost * 10 + item.priority * 3 - bonus + look_penalty
    let score = weight + (if starts { 0 } else if describes { 1 } else { 2 })
    if grouped.get(key) is Some(found) {
      // Prefer the defining entry unless the author named a specific alias.
      let better = if item.priority == 1 {
        // For equally specific code matches, respect registration order.
        cost < found.score / 10
      } else {
        score < found.score || (score == found.score && item.id == family)
      }
      if better {
        found.more.push(found.first.id)
        grouped[key] = { first: item, score, more: found.more, }
      } else {
        found.more.push(item.id)
      }
    } else {
      grouped[key] = { first: item, score, more: [], }
    }
  }
  let groups = grouped.values().collect()
  groups.sort_by_key(g => {
    (g.score, -g.more.length(), g.first.id, g.first.source)
  })
  groups
}

///|
/// Compact, task-oriented discovery. "Object action" can propose a pair.
/// Only a specific pair needs a layout check. Keep ordinary browsing
/// metadata-only and defer external drawings to show.
pub fn Project::discover_short(
  self : Project,
  query : String,
  book : @forge.Catalog,
  kept~ : Array[@forge.Params] = [],
  methods~ : Array[@forge.Params] = [],
  cards~ : Array[@forge.Params] = [],
  terms~ : SearchTerms = {
    aliases: {},
    placements: [],
    units: [],
    fillers: [],
  },
  section~ : String = "auto",
  tools~ : Array[String] = [],
  profiles~ : Array[Json] = [],
  topics~ : Map[String, Map[String, Array[String]]] = {},
  sample~ : Int32 = 0,
  with_asset? : String,
  offset~ : Int32 = 0,
) -> Json raise {
  let (requested, needle) = creator_query(section, query)
  if offset < 0 {
    raise @forge.Invalid("expected nonnegative offset")
  }
  if with_asset is Some(key) &&
    (key == "" || key == "@" || key.has_prefix("--")) {
    raise @forge.Invalid("--with expects an exact asset ID or @FILE")
  }
  if with_asset is Some(_) && !["auto", "工具"].contains(requested) {
    raise @forge.Invalid("--with 只用于工具中的排布规则")
  }
  let all : Array[SearchChoice] = []
  if requested != "画风" && requested != "渲染" {
    let internal = self.internal_parts()
    self.visit_catalog(book, kept, methods, cards, short=true, (
      row,
      source,
      priority,
    ) => {
      let id = str(row, "id", "search")
      let kind = str(row, "kind", id)
      let section = creator_section(kind, id, tools)
      all.push({
        id,
        kind,
        row,
        source,
        priority,
        section,
        internal: priority == 2 && internal.contains(id),
      })
    })
  }
  let seen : Map[(String, String), Bool] = Map([])
  for doc in profiles {
    let row = creator_info(doc)
    let id = str(row, "id", "creator")
    let kind = str(row, "kind", id)
    let key = (kind, id)
    if seen.contains(key) {
      raise @forge.Invalid("duplicate " + kind + " " + id)
    }
    seen[key] = true
    let source = (if kind == "scene" || kind == "tool" {
        kind + "s"
      } else {
        kind
      }) +
      "/" +
      id +
      ".json"
    let section = creator_section(kind, id, tools)
    all.push({ id, kind, row, source, priority: 0, section, internal: false, })
  }
  // Build the catalog just once for all examples in a browse request.
  fn lookup(domain : String, text : String, start : Int32) -> Json raise {
    let (scope, term) = creator_query(domain, text)
    self.short_page(all, scope, term, start, terms, book, with_asset)
  }
  if with_asset is None && needle == "随便看看" {
    if offset != 0 {
      raise @forge.Invalid("随便看看每次换一组，不需要 --offset")
    }
    return self.sample_page(all, requested, terms, sample, topics, lookup)
  }
  if with_asset is None && needle == "" && requested == "auto" {
    return browse_map(topics, lookup)
  }
  let page = lookup(requested, needle, offset)
  if with_asset is None && page is Object(data) {
    if needle == "" && offset == 0 && topics.contains(requested) {
      data["topics"] = topic_index(topics[requested], requested, lookup)
    } else if data["total"] == 0 {
      for domain, entries in topics {
        if (requested == "auto" || domain == requested) &&
          entries.get(needle) is Some(queries) {
          return topic_page(domain, needle, queries, offset, lookup)
        }
      }
      if offset == 0 {
        if excluded_clause(needle) {
          data.remove("trySeparately")
        }
        let suggestions = terms.suggestions(needle, all, requested, lookup)
        if !suggestions.is_empty() {
          if needle.contains_any(chars="，。；、") {
            data.remove("trySeparately")
          }
          data.remove("full")
          data["suggestions"] = Json::object(suggestions)
          data["hint"] = "整句无精确命中。按原文片段推荐，可任选 next。工具里的例子只演示做法。"
        }
      }
    }
  }
  page
}

///|
fn Project::short_page(
  self : Project,
  all : Array[SearchChoice],
  requested : String,
  needle : String,
  offset : Int32,
  terms : SearchTerms,
  book : @forge.Catalog,
  with_asset : String?,
) -> Json raise {
  let words = needle
    .to_lower()
    .split(" ")
    .filter(s => s != "")
    .map(s => s.to_owned())
    .collect()
  if words.is_empty() && requested != "auto" && needle == "" {
    words.push("")
  }
  if words.is_empty() {
    raise @forge.Invalid("expected search text and nonnegative offset")
  }
  let aliases = terms.aliases
  let rows = all.filter(item => requested == "auto" || item.section == requested)
  if with_asset is Some(key) &&
    !key.has_prefix("@") &&
    !all.any(item => item.id == key && item.is_unit()) {
    return {
      "total": 0,
      "hits": [],
      "nextOffset": null,
      "section": "工具",
      "hint": "未登记该资产 ID，请核对名称、大小写与版本。外部单件使用 @文件。",
      "full": ["search", "--full", key],
    }
  }
  let mut selected = with_asset
  let scope = if with_asset is Some(_) { Rules } else { All }
  let mut groups = self.short_groups(rows, words, scope, aliases)
  // “材质” defaults to the editable material panel. Project style
  // recipes remain available under --in 资产 and in the full catalog.
  if requested == "auto" && with_asset is None && words == ["材质"] {
    let choices = groups.filter(g => {
      g.first.kind == "art" && g.first.id == "real@1"
    })
    if !choices.is_empty() {
      groups = choices
    }
  }
  let clues = []
  let mut parts = if groups.is_empty() && !terms.fillers.is_empty() {
    terms.segment(all, words, clues)
  } else {
    words
  }
  // Keep exact assets, user tags, explicit IDs and selected rules in charge.
  // No extra entries are added to the four browsable catalogs.
  if with_asset is None &&
    (requested == "auto" || requested == "工具") &&
    words.length() <= 2 &&
    !groups.any(g => {
      // The built-in mount and sweep share this tag. Offer a drawable
      // bend first, without displacing a project's own matching assets.
      !(words == ["弯管"] &&
      g.first.priority == 1 &&
      (g.first.id == "mount" || g.first.id == "forge/sweep@1")) &&
      match_quality(g.first.row, g.first.id, words) is Some(q) &&
      q <= 1
    }) &&
    creation_advice(
      if parts.contains("铺满") {
        parts.join("")
      } else {
        words.join("")
      },
      offset,
      book,
      requested == "工具",
      rows.any(r => r.kind == "render" && r.id == "relief@1"),
      rows.any(r => r.kind == "art"),
    )
    is Some(tips) {
    return tips
  }
  let mut alternatives = None
  if parts != words {
    groups = self.short_groups(rows, parts, scope, aliases)
  }
  // 单独的「种树」仍查林地。已有摆法时，如「沿路种树」，树是对象。
  if parts.length() == 2 &&
    parts.contains("种树") &&
    parts.any(t => {
      t != "种树" && terms.placements.contains(aliases.get(t).unwrap_or(t))
    }) {
    parts = parts.map(t => if t == "种树" { "树" } else { t })
  }
  if with_asset is None &&
    ["auto", "工具"].contains(requested) &&
    parts.length() == 2 {
    // Only known actions or a named rule qualify. Preserve literal queries
    // such as 树 种子, 沿路 等距 or 海蓝坐垫 餐椅. Never expand a partial ID.
    for i in [1, 0] {
      let verb = parts[i]
      let noun = parts[1 - i]
      if terms.placements.contains(aliases.get(noun).unwrap_or(noun)) {
        continue
      }
      if !terms.placements.contains(aliases.get(verb).unwrap_or(verb)) &&
        !verb.contains("@") {
        continue
      }
      let rules = self.short_groups(rows, [verb], Rules, aliases)
      guard !rules.is_empty() else { continue }
      let objects = self
        .short_groups(all, [noun], Units, aliases)
        .filter(g => g.first.named_unit(noun, terms))
      guard !objects.is_empty() else { continue }
      selected = Some(objects[0].first.id)
      if objects.length() > 1 {
        alternatives = Some(noun)
      }
      groups = rules
      break
    }
  }
  let mut draft = false
  if with_asset is None &&
    ["auto", "资产"].contains(requested) &&
    parts.length() == 2 {
    for i in [1, 0] {
      if ["占位", "草稿", "白盒"].contains(
          aliases.get(parts[i]).unwrap_or(parts[i]),
        ) {
        // Prefer a named scene's own draft over a box for one of its parts.
        let scenes = self.short_groups(rows, [parts[1 - i]], Scenes, aliases)
        if !scenes.is_empty() {
          groups = scenes
          break
        }
        let matches = self
          .short_groups(rows, [parts[1 - i]], Units, aliases)
          .filter(g => {
            g.first.section == "资产" &&
            g.first.named_unit(parts[1 - i], terms)
          })
        if !matches.is_empty() {
          groups = matches
          draft = true
          break
        }
      }
    }
  }
  let domain = if requested != "auto" {
    requested
  } else if selected is Some(_) {
    "工具"
  } else if groups.is_empty() {
    "auto"
  } else {
    groups[0].first.section
  }
  // Choose one destination before pagination. Never fill an empty slot
  // with an unrelated technique or an art direction.
  groups = groups.filter(g => g.first.section == domain)
  if parts.length() == 1 &&
    parts[0].length() > 1 &&
    groups.any(g => {
      match_quality(g.first.row, g.first.id, parts) is Some(q) && q <= 1
    }) {
    // An exact noun beats an incidental mention, e.g. a motif on a sign.
    groups = groups.filter(g => {
      short_match(g.first, parts, aliases, true) is Some(_)
    })
  }
  if domain == "资产" && !groups.is_empty() && needle != "" {
    let look = groups[0].first.kind == "style"
    groups = groups.filter(g => (g.first.kind == "style") == look)
  }
  if selected is Some(id) && !id.has_prefix("@") && !groups.is_empty() {
    // 只验本次选中的物件与规则，不读外部文件，不请求网格。显式指定的
    // 物件和规则即使不合适也不替换。「铺满」可按占地在铺地、林地间选。
    let mut reason = ""
    fn fits(group : SearchGroup) -> Bool raise {
      try {
        ignore(self.example_with(group.first.id, Json::string(id), book))
        true
      } catch {
        @forge.Invalid(msg) => {
          if reason == "" {
            reason = msg
          }
          false
        }
        err => raise err
      }
    }
    groups = groups.filter(fits)
    if groups.is_empty() && parts.contains("铺满") {
      groups = self.short_groups(rows, ["林地"], Rules, aliases).filter(fits)
    }
    if groups.is_empty() {
      return {
        "section": "工具",
        "total": 0,
        "hits": [],
        "nextOffset": null,
        "hint": id + " 无法用这个排布示例，" + reason,
      }
    }
  }
  let total = groups.length()
  let start = offset.min(total)
  let end = (start + 3).min(total)
  let hits = []
  for group in groups[start:end] {
    let hit = group.first.action(selected)
    if draft && hit is Object(m) {
      m["next"] = ["show", group.first.id, "--draft"]
    }
    if group.first.priority == 2 &&
      hit is Object(item) &&
      self.entries.get(group.first.id) is Some(entry) {
      if entry.raw.get("ref") is Some(target) && entry.raw.length() > 2 {
        item["variantOf"] = target
      }
      if entry.purpose == "预设" && entry.raw.get("source") is Some(source) {
        item["from"] = source
      }
    }
    if !group.more.is_empty() && hit is Object(out) {
      let n = group.more.length().min(3)
      out["also"] = Json::array(group.more[:n].map(s => Json::string(s)))
      if n < group.more.length() {
        out["otherCount"] = Json::number(group.more.length().to_double())
      }
    }
    hits.push(hit)
  }
  let result : Obj = {
    "section": domain,
    "total": total,
    "hits": hits,
    "nextOffset": if end < total {
      Json::number(end.to_double())
    } else {
      Json::null()
    },
  }
  if domain == "资产" && total > 0 && groups[0].first.is_unit() {
    result["hint"] = if needle == "组合" || needle == "装配" {
      "拼自己的零件搜「成组」，跟着底板摆搜「贴合」。"
    } else {
      "查尺寸用 show ID --brief。占位用 show ID [ID ...] --draft。yaw 用度。加 --out 新稿.json 保存，--into 原稿 拼入。"
    }
  }
  if domain == "工具" && total > 0 && selected is None {
    if start == 0 &&
      groups[0].first.id == "forge/ring@1.0.0" &&
      book.contains("forge/lathe@1.0.0") {
      result["hint"] = "已有草稿用 search 环排 --with @稿.json，整件一起排。想从例子改起搜「一圈螺丝」。"
    } else if [
        "起形", "快速起形", "起稿", "草稿", "粗模", "白盒", "占位",
      ].contains(needle) {
      result["hint"] = "想自己画搜「自由起形」。已有实物搜「物件名 占位」，重复物搜「物件名 摆法」。"
    } else if needle == "贴面" || needle == "装配" {
      result["hint"] = "贴平板或斜板搜「贴在上面」，留缝或嵌入搜「叠放」，贴瓶身搜「曲面贴附」。"
    } else if ["细化", "精修", "换件"].contains(needle) {
      result["hint"] = "FILE 填当前配方。已有 refine 可直接换件，只动一处用 locate FILE 部位。想找画面取舍可搜 提高完成度。"
    }
  }
  if selected is Some(key) && total > 0 {
    result["hint"] = if key.has_prefix("@") {
      "多件 parts 默认整组摆放。只取一个用 --asset 定义名，完整配方成组用 --group 组名。加 --out 新稿.json 保存。"
    } else {
      "next 可加 --into 原稿 --out 新稿.json。矩形加 --size 宽 深，墙用宽 高。"
    }
  }
  if total > 0 && domain == "画风" {
    // Limit the detailed results and thumbnail requests to one page. For
    // discovery, a few more ID/name pairs fit without fetching any cards.
    if needle == "" && offset == 0 && end < total {
      let more : Obj = Map([])
      for group in groups[end:(end + 9).min(total)] {
        if group.first.row.get("purpose") is Some(String(text)) {
          more[group.first.id] = profile_label(text)
        }
      }
      result["otherLooks"] = Json::object(more)
    }
    result["hint"] = if start < end && groups[start].first.id == "real@1" {
      "源码版用 pack 草稿.json 新目录 --art real@1，点选模型试材质，切时段看光影。轻量版 build 静帧只看配色与形体。"
    } else {
      "search 画风 关键词。用 build 初稿 试色 --compare 初稿 --art ID 看同机位对照。"
    }
  } else if total > 0 && domain == "渲染" {
    result["hint"] = if requested == "auto" && all.any(r => r.kind == "art") {
      "只调光影用 --render ID。想连配色和笔触一起选，用 search 画风 关键词。"
    } else {
      "给 build 或 pack 加 --render ID。可直接用已有 OBJ 或 pack.json。"
    }
  } else if total > 0 && groups[0].first.kind == "scene" {
    result["hint"] = "next 接手场景。整份加入已有稿用 show @场景文件 --into 原稿 --out 新稿.json。"
  }
  if alternatives is Some(text) {
    result["otherAssets"] = ["search", "--short", text]
  }
  if parts != words && total > 0 {
    result["terms"] = Json::array(parts.map(t => Json::string(t)))
  }
  if total == 0 {
    if !parts.any(s => s.contains_any(chars="@:/")) {
      let related : Array[String] = []
      let candidates = if parts.length() > 1 && parts.length() <= 8 {
        parts + clues
      } else {
        clues
      }
      for term in candidates {
        if related.length() == 3 {
          break
        }
        if !related.any(prev => prev.contains(term)) &&
          !self.short_groups(rows, [term], scope, aliases).is_empty() {
          related.push(term)
        }
      }
      if !related.is_empty() {
        result["trySeparately"] = Json::array(related.map(t => Json::string(t)))
      }
    }
    result["hint"] = if words.any(t => {
        t.contains("@") && !rows.any(row => row.id.to_lower() == t)
      }) {
      "没有这个精确版本。先按名称查版本，已选物件不会自动替换。"
    } else if with_asset is Some(_) {
      "请给出摆放方式，例如 砌墙、林地、沿路。--with 指定已有资产。"
    } else {
      "用 guide 核对当前项目，试单独搜物件或做法。查实物用 locate FILE 关键词。"
    }
  }
  if requested == "auto" &&
    total > 0 &&
    offset == 0 &&
    all.any(r => r.kind == "art" && r.id == "real@1") {
    match needle {
      "木板"
      | "木纹"
      | "木材"
      | "木纹方向"
      | "木材受潮"
      | "木纹凹槽"
      | "开裂"
      | "木材开裂"
      | "timber" =>
        result["hint"] = "写实表面 timber，grainDirection 0 横纹、0.5 纵纹。groove 纹槽，cracks 开裂，damp 受潮。用 guide --short art/real@1.json 查看用法。"
      "陶瓷"
      | "陶瓷材质"
      | "陶瓷釉面"
      | "釉面"
      | "开片"
      | "ceramic" =>
        result["hint"] = "只调表面用 ceramic，glaze 釉光、crazing 开片。用 guide --short art/real@1.json 查看用法。"
      "布料透光" | "织物透光" | "织物" | "fabric" =>
        result["hint"] = "写实表面 fabric 用 transmission 调透光。改轮廓搜褶皱。用 guide --short art/real@1.json 查看用法。"
      "材质" | "只改材质" =>
        result["hint"] = "只调表面用 pack 输入 新目录 --art real@1。已有参数用 --views 文件。造型与材质组合卡用 search --in 资产 材质。"
      _ => ()
    }
  }
  if requested == "auto" && domain != "画风" && domain != "渲染" {
    result["full"] = ["search", "--full", needle]
  }
  if total == 0 &&
    requested != "auto" &&
    with_asset is None &&
    !parts.any(w => w.contains("@")) {
    result["hint"] = Json::string(
      if needle == "" {
        "当前项目没有可用的" +
        requested +
        "条目。换到含该库的项目目录重试。"
      } else {
        "本类没有命中。用 search --in " + requested + " 浏览本类。"
      },
    )
  }
  Json::object(result)
}

///|
pub(all) struct SearchTerms {
  aliases : Map[String, String]
  placements : Array[String]
  units : Array[String]
  fillers : Array[String]
}

///|
/// Only split a phrase if we can account for all of it. Retain unfamiliar
/// terms ("石榴树" must not silently become "树"), file names and version IDs.
/// Longest authored tags win over generic terms and connecting words.
fn SearchTerms::segment(
  self : SearchTerms,
  rows : Array[SearchChoice],
  words : Array[String],
  clues : Array[String],
) -> Array[String] {
  if words.length() > 12 ||
    words.any(w => w.contains_any(chars="@:/") || w.length() > 96) {
    return words
  }
  let lexicon = self.lexicon(rows)
  let parts : Array[String] = []
  for word in words {
    let mut remaining = word[:]
    let start = parts.length()
    while !remaining.is_empty() {
      let mut best = ""
      for token, _ in lexicon {
        if token.length() > best.length() && remaining.has_prefix(token) {
          best = token
        }
      }
      if best == "" {
        // 未能完整理解时，只提示命中的长标签，不能把残句当作生成指令。
        for token, meaningful in lexicon {
          if meaningful &&
            token.length() >= 2 &&
            words.any(w => w.contains(token)) {
            clues.push(token)
          }
        }
        clues.sort_by_key(t => (-t.length(), t))
        return words
      }
      if lexicon[best] {
        let tag = self.aliases.get(best).unwrap_or(best)
        if !self.placements.contains(tag) ||
          !parts.any(part => self.aliases.get(part).unwrap_or(part) == tag) {
          parts.push(best)
        }
      }
      remaining = remaining[best.length():]
    }
    if parts.length() > 8 || (parts.length() == start && words.length() == 1) {
      return words
    }
  }
  if parts.is_empty() {
    words
  } else {
    parts
  }
}

///|
fn SearchTerms::lexicon(
  self : SearchTerms,
  rows : Array[SearchChoice],
) -> Map[String, Bool] {
  let lexicon : Map[String, Bool] = Map([])
  for word in self.fillers {
    lexicon[word] = false
  }
  for word in self.placements {
    lexicon[word] = true
  }
  for word, _ in self.aliases {
    lexicon[word] = true
  }
  for row in rows {
    if row.row.get("tags") is Some(Array(tags)) {
      for t in tags {
        if t is String(tag) {
          lexicon[tag.to_lower()] = true
        }
      }
    }
  }
  lexicon
}

///|
/// A description is a source of clues only. Never synthesize a placement
/// by pairing words from different clauses, or authorize --out on a guess.
fn SearchTerms::suggestions(
  self : SearchTerms,
  text : String,
  rows : Array[SearchChoice],
  scope : String,
  lookup : (String, String, Int32) -> Json raise,
) -> Obj raise {
  let result : Obj = Map([])
  if text.length() < 6 || text.length() > 2048 || text.contains_any(chars="@:/") {
    return result
  }
  let words = self.lexicon(rows)
  // A short noun at the end of a description (e.g. 带围栏的灯塔)
  // also works when the author only tagged its surroundings.
  for item in rows {
    if item.is_unit() &&
      item.row.get("purpose") is Some(String(label)) &&
      label.rev_after("的") is Some(name) &&
      name.length() <= 6 &&
      !name.contains_any(chars="，。、 ") {
      words[name.to_owned().to_lower()] = true
    }
  }
  // These are search phrases for drawings, not tags on stock assets.
  for
    key in [
      "布匹", "挂布", "窗帘", "布料", "布幔", "百叶窗", "窗框", "半圆",
      "电线", "线脚", "沿线挂灯", "沿曲面铺鳞片", "包边", "空气透视",
      "主体保色", "铺草", "自动铺草", "铺满草地", "草坪", "沿路种树",
      "水面", "浅水", "风动", "自动lod", "树木lod", "草地lod", "lod",
    ] {
    words[key] = true
  }
  let mut sentence = text.to_lower()
  for
    separator in ["。", "、", "；", "！", "？", ",", "\n", "但", "而是"] {
    sentence = sentence.replace_all(old=separator, new="，")
  }
  let candidates : Array[(Int32, String)] = []
  let mut pos = 0
  for clause in sentence.split("，") {
    let part = clause.to_owned()
    if !excluded_clause(part) {
      for token, meaningful in words {
        if meaningful &&
          token.length() >= 2 &&
          !["场景", "模型", "工具", "资产", "渲染", "画风"].contains(
            token,
          ) &&
          part.find(token) is Some(i) {
          candidates.push((pos + i, token))
        }
      }
    }
    pos += part.length() + 1
  }
  candidates.sort_by_key(c => (c.0, -c.1.length(), c.1))
  let seen : Map[String, Bool] = Map([])
  let mut end = 0
  let mut tried = 0
  let choices : Map[String, Array[(Int32, Json)]] = Map([])
  for candidate in candidates {
    if tried >= 16 {
      break
    }
    let (i, term) = candidate
    if i < end {
      continue
    }
    tried += 1
    guard lookup(scope, term, 0) is Object(page) &&
      page.get("section") is Some(String(domain)) &&
      page.get("hits") is Some(Array([Object(hit), ..])) &&
      hit.get("id") is Some(String(id)) else {
      continue
    }
    end = i + term.length()
    if seen.contains(id) {
      continue
    }
    let next : Json = if page.contains("example") {
      ["search", "--in", domain, term]
    } else {
      hit["next"]
    }
    let group = choices.get_or_default(domain, [])
    group.push(
      (
        if page.contains("example") {
          i
        } else {
          i + sentence.length()
        },
        {
          "term": term,
          "kind": hit["kind"],
          "id": id,
          "next": next,
          "purpose": hit["purpose"],
        },
      ),
    )
    choices[domain] = group
    seen[id] = true
  }
  // Give every matched section a turn. Within one section favour a
  // ready drawing over a generic technique, otherwise keep text order.
  for _, group in choices {
    group.sort_by_key(item => item.0)
  }
  let mut remaining = 5
  for i in 0..<3 {
    for name in ["资产", "工具", "画风", "渲染"] {
      guard choices.get(name) is Some(group) && i < group.length() else {
        continue
      }
      result[name] = Json::array(group[:i + 1].map(item => item.1))
      remaining -= 1
      if remaining == 0 {
        return result
      }
    }
  }
  result
}

///|
fn excluded_clause(text : String) -> Bool {
  ["不要", "不用", "不需要", "没有", "去掉", "别用", "排除"].any(t => {
      text.contains(t)
    },
  )
}
