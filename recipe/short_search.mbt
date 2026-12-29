///|
/// A short search is a presentation of the catalog. Never replace the ID
/// selected by the author, change a live reference or resolve a mesh here.
priv struct SearchChoice {
  row : Obj
  id : String
  kind : String
  priority : Int32
  source : String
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
  let grouped : Map[(String, String), SearchGroup] = Map([])
  for item in rows {
    match selection {
      Rules => if item.kind != "rule" { continue }
      Units => if !item.is_unit() { continue }
      All => ()
    }
    if words.any(w => w.contains("@") && w != item.id.to_lower()) {
      continue
    }
    let strict = selection is Units || selection is Rules
    guard short_match(item, words, aliases, strict) is Some(cost) else {
      continue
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
    // A style mentioning a model is a related option, not the model.
    // Explicit IDs and multiword tasks such as 树 改色 keep their priority.
    let weight = if item.kind == "style" && cost > 0 && words.length() == 1 {
      cost.max(2) * 10 + 7
    } else {
      cost * 10 + item.priority * 3
    }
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
/// A specific --with always wins. Compatibility is checked by example_with
/// only when an example is requested, so browsing stays metadata-only.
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
  with_asset? : String,
  offset~ : Int32 = 0,
) -> Json raise {
  let words = query
    .to_lower()
    .split(" ")
    .filter(s => s != "")
    .map(s => s.to_owned())
    .collect()
  if words.is_empty() || offset < 0 {
    raise @forge.Invalid("expected search text and nonnegative offset")
  }
  if with_asset is Some(key) &&
    (key == "" || key == "@" || key.has_prefix("--")) {
    raise @forge.Invalid("--with expects an exact asset ID or @FILE")
  }
  let rows : Array[SearchChoice] = []
  self.visit_catalog(book, kept, methods, cards, short=true, (
    row,
    source,
    priority,
  ) => {
    let id = str(row, "id", "search")
    let kind = str(row, "kind", id)
    rows.push({ id, kind, row, source, priority, })
  })
  let aliases = terms.aliases
  if with_asset is Some(key) &&
    !key.has_prefix("@") &&
    !rows.any(item => item.id == key && item.is_unit()) {
    return {
      "total": 0,
      "hits": [],
      "nextOffset": null,
      "hint": "未登记该资产 ID，请核对名称、大小写与版本。外部单件使用 @文件。",
      "full": ["search", key],
    }
  }
  let mut selected = with_asset
  let scope = if with_asset is Some(_) { Rules } else { All }
  let mut groups = self.short_groups(rows, words, scope, aliases)
  let mut alternatives = None
  let clues = []
  let mut parts = words
  if groups.is_empty() && !terms.fillers.is_empty() {
    parts = terms.segment(rows, words, clues)
    if parts != words {
      groups = self.short_groups(rows, parts, scope, aliases)
    }
  }
  if with_asset is None && parts.length() == 2 {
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
        .short_groups(rows, [noun], Units, aliases)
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
  let total = groups.length()
  let start = offset.min(total)
  let end = (start + 3).min(total)
  let hits = []
  for group in groups[start:end] {
    let hit = group.first.action(selected)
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
    "total": total,
    "hits": hits,
    "nextOffset": if end < total {
      Json::number(end.to_double())
    } else {
      Json::null()
    },
  }
  if selected is Some(_) && total > 0 {
    result["hint"] = "用 next 校验所选资产并取配方。矩形可追加 --size 宽 深，墙用宽 高。路径改 spaces 里的 points。"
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
      "试单独搜物件或做法。查场景里的实物用 locate FILE 关键词。"
    }
  }
  result["full"] = ["search", query]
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
