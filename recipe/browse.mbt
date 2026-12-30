///|
/// A topic leads to real queries. In particular, a drawing's example and
/// placeholders live on its own page, never in a mixed list of suggestions.
fn topic_hits(
  section : String,
  queries : Array[String],
  lookup : (String, String, Int32) -> Json raise,
  limit~ : Int32 = 0,
) -> Array[Obj] raise {
  let out = []
  for query in queries {
    guard lookup("auto", query, 0) is Object(page) &&
      page["section"] == Json::string(section) &&
      page["hits"] is Array([Object(first), ..]) else {
      continue
    }
    let row = first.copy()
    row["query"] = Json::string(query)
    if page.contains("example") ||
      page.contains("provide") ||
      (row.get("next") is Some(Array(args)) && args.contains("FILE")) {
      row["next"] = ["search", query]
    }
    out.push(row)
    if out.length() == limit {
      break
    }
  }
  out
}

///|
fn topic_index(
  topics : Map[String, Array[String]],
  section : String,
  lookup : (String, String, Int32) -> Json raise,
) -> Json raise {
  let hints : Obj = Map([])
  for name, queries in topics {
    let examples = topic_hits(section, queries, lookup, limit=3)
    if !examples.is_empty() {
      hints[name] = Json::array(examples.map(hit => hit["query"]))
    }
  }
  Json::object(hints)
}

///|
fn profile_label(text : String) -> Json {
  Json::string(
    String::from_iter(text.split("，").next().unwrap().iter().take(12)),
  )
}

///|
fn browse_map(
  topics : Map[String, Map[String, Array[String]]],
  lookup : (String, String, Int32) -> Json raise,
) -> Json raise {
  let index : Obj = Map([])
  for section in ["工具", "资产", "画风", "渲染"] {
    if topics.get(section) is Some(entries) {
      index[section] = topic_index(entries, section, lookup)
      continue
    }
    guard lookup(section, "", 0) is Object(page) && page["hits"] is Array(hits) else {
      continue
    }
    let labels = []
    for hit in hits {
      if hit is Object(item) && item["purpose"] is String(text) {
        labels.push(profile_label(text))
      }
    }
    if page.get("otherLooks") is Some(Object(more)) {
      for _, label in more {
        labels.push(label)
      }
    }
    index[section] = Json::array(labels)
  }
  index["hint"] = "可搜一句场景描述，或搜类名加关键词，如 search 画风 古风。换一组用 search 随便看看。"
  index["next"] = ["search", "随便看看"]
  Json::object(index)
}

///|
fn topic_page(
  section : String,
  name : String,
  queries : Array[String],
  offset : Int32,
  lookup : (String, String, Int32) -> Json raise,
) -> Json raise {
  let hits = topic_hits(section, queries, lookup)
  let total = hits.length()
  let start = offset.min(total)
  let end = (start + 3).min(total)
  let result : Obj = {
    "section": section,
    "topic": name,
    "total": total,
    "hits": Json::array(hits[start:end].map(Json::object)),
    "nextOffset": if end < total {
      Json::number(end.to_double())
    } else {
      Json::null()
    },
  }
  if end < total {
    result["more"] = Json::array(hits[end:].map(hit => hit["query"]))
  }
  result["hint"] = "搜 query 看具体用法，或按 next 继续。"
  Json::object(result)
}

///|
/// Vary discovery only. Sample public, grouped entries from the actual
/// catalog. No saved state and no effect on layout seeds or search order.
fn Project::sample_page(
  self : Project,
  rows : Array[SearchChoice],
  section : String,
  terms : SearchTerms,
  sample : Int32,
  topics : Map[String, Map[String, Array[String]]],
  lookup : (String, String, Int32) -> Json raise,
) -> Json raise {
  let hits : Array[Json] = []
  let domains = if section != "auto" {
    [section]
  } else if @forge.derive_seed(sample, "visual") % 2 == 0 {
    ["工具", "资产", "画风", "渲染"]
  } else {
    ["工具", "资产", "渲染", "画风"]
  }
  for domain in domains {
    let candidates = self.short_groups(
      rows.filter(r => r.section == domain),
      [""],
      All,
      terms.aliases,
    )
    let named = candidates.filter(g => {
      g.first.row.get("purpose") is Some(String(s)) &&
      s != "预设" &&
      s != "组合"
    })
    let pool = if named.is_empty() { candidates } else { named }
    let options = pool
      .map(g => g.first.action(None))
      .filter(item => {
        !(item is Object(m) &&
        m.get("next") is Some(Array(args)) &&
        args.contains("FILE"))
      })
    if domain == "工具" && topics.get(domain) is Some(entries) {
      for _, queries in entries {
        for item in topic_hits(domain, queries, lookup) {
          if item["next"] is ["search", _] &&
            !options.any(o => o is Object(m) && m["id"] == item["id"]) {
            options.push(Json::object(item))
          }
        }
      }
    }
    let count = if section == "auto" { 1 } else { 3 }
    for i in 0..<count.min(options.length()) {
      let pick = @forge.derive_seed(sample, domain + i.to_string()) %
        options.length()
      let item = options.remove(pick)
      if item is Object(m) {
        m["section"] = Json::string(domain)
      }
      hits.push(item)
    }
    if hits.length() == 3 {
      break
    }
  }
  {
    "section": section,
    "total": hits.length(),
    "hits": Json::array(hits),
    "nextOffset": null,
    "hint": if hits.is_empty() {
      "本类还没有可浏览的内容。"
    } else {
      "按 next 查看喜欢的一项。重复原命令换一组。"
    },
  }
}
