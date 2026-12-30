///|
/// Keep references separate from frozen assets and SDK children. The local
/// name of an alias need not look anything like its public project key.
priv struct Terms {
  key : String
  title : String
  tags : Array[String]
}

///|
fn Project::scene_terms(
  self : Project,
  raw : Json,
  scene : Scene,
  book : @forge.Catalog,
) -> Map[String, Terms] raise {
  let doc = obj(recipe_source(raw), "recipe", "")
  let about = params(doc, "about", "recipe")
  let declared : Map[String, Obj] = Map([])
  for item in arr(doc, "assets", "recipe") {
    let m = obj(item, "asset", "")
    declared[identifier(m, "asset")] = m
  }
  let terms : Map[String, Terms] = Map([])
  for id, asset in scene.assets {
    let key = match declared.get(id) {
      Some(m) => if m.get("ref") is Some(String(link)) { link } else { "" }
      None => id
    }
    let metadata = [params(about, id, "about")]
    if self.entries.get(key) is Some(def) {
      metadata.push(self.summary(key, def, book))
    }
    let mut title = ""
    let tags = []
    for m in metadata {
      if m.get("purpose") is Some(String(name)) {
        if title == "" {
          title = name
        } else {
          tags.push(name)
        }
      }
      if m.get("tags") is Some(Array(items)) {
        for item in items {
          if item is String(tag) {
            tags.push(tag)
          }
        }
      }
    }
    if key == "" && asset.kind is Built(entry, _) {
      if title == "" {
        title = entry.purpose
      } else {
        tags.push(entry.purpose)
      }
      for tag in entry.tags {
        tags.push(tag)
      }
    }
    terms[id] = { key, title, tags, }
  }
  terms
}

///|
priv struct Place {
  node : Node
  name : String
  batch : String
  batch_name : String
  terms : Terms
  source : String
}

///|
fn Place::matches(self : Place, needle : String, names_only : Bool) -> String? {
  if needle == "" {
    return Some("scope")
  }
  if self.name.to_lower().contains(needle) {
    return Some("name " + self.name)
  }
  if self.batch_name.to_lower().contains(needle) {
    return Some("batch " + self.batch_name)
  }
  if self.terms.title.to_lower().contains(needle) {
    return Some("purpose " + self.terms.title)
  }
  for tag in self.terms.tags {
    if tag.to_lower().contains(needle) {
      return Some("tag " + tag)
    }
  }
  if !names_only {
    if self.node.id.to_lower().contains(needle) {
      return Some("path")
    }
    if self.node.asset.to_lower().contains(needle) {
      return Some("asset")
    }
    if self.terms.key.to_lower().contains(needle) {
      return Some("ref " + self.terms.key)
    }
    if self.source.to_lower().contains(needle) {
      return Some("source " + self.source)
    }
  }
  None
}

///|
fn page_number(
  query : Obj,
  key : String,
  fallback : Int32,
  min : Int32,
  max : Int32,
) -> Int32 raise {
  guard query.get(key) is Some(v) else { return fallback }
  let n = @forge.number(v, key, min.to_double(), max.to_double())
  if n.floor() != n {
    raise @forge.Invalid(key + ": expected integer")
  }
  n.to_int()
}

///|
/// Pure layout query. Enumerate real parent edges and count all hits before
/// paging. A one-item page never establishes uniqueness.
pub fn Project::locate(
  self : Project,
  scene : Scene,
  raw : Json,
  book : @forge.Catalog,
  request : Json,
  zone? : Zone,
  labels~ : Json = {},
  roles~ : Json = {},
  members~ : Bool = false,
  style? : Json,
) -> Json raise {
  let q = obj(
    request, "locate", "text id under children in offset limit material batch near",
  )
  let near = read_near(q)
  let material = if q.contains("material") {
    Some(str(q, "material", "locate"))
  } else {
    None
  }
  let bindings = match (style, material) {
    (Some(input), Some(_)) => scene.material_rows(input)
    (None, None) => Map([])
    _ => raise @forge.Invalid("use material and style together")
  }
  let limit = page_number(q, "limit", 5, 1, 100)
  let offset = page_number(q, "offset", 0, 0, 20000)
  let text = if q.contains("text") { str(q, "text", "locate") } else { "" }
  let batch = if q.contains("batch") { str(q, "batch", "locate") } else { "" }
  let exact = if q.contains("id") { str(q, "id", "locate") } else { "" }
  if (q.contains("under") && q.contains("children")) ||
    (exact != "" && text != "") {
    raise @forge.Invalid("use either under or children, and either id or text")
  }
  if q.contains("children") && q.contains("in") {
    raise @forge.Invalid(
      "children takes an exact parent, combine in with under instead",
    )
  }
  let mut root = if q.contains("under") {
    str(q, "under", "locate")
  } else if q.contains("children") {
    str(q, "children", "locate")
  } else {
    ""
  }
  if root != "" {
    ignore(scene.node(root))
  }
  let names : Array[String] = []
  if q.contains("in") {
    for v in arr(q, "in", "locate") {
      guard v is String(s) && s != "" && names.length() < 32 else {
        raise @forge.Invalid("expected 1..32 nonempty scope names")
      }
      names.push(s)
    }
  }
  let terms = self.scene_terms(raw, scene, book)
  let role_table = obj(roles, "roles", "")
  let prefix = zone.map(z => z.id + "/").unwrap_or("")
  let human : Map[String, String] = Map([])
  let mut ignored = 0
  for full, v in obj(labels, "labels", "") {
    guard v is String(label) && label != "" else {
      raise @forge.Invalid(full + ": expected label string")
    }
    if full.strip_prefix(prefix) is Some(id) {
      human[id.to_owned()] = label
    } else {
      ignored += 1
    }
  }
  let places : Map[String, Place] = Map([])
  let live_batches : Map[String, Bool] = Map([])
  let children : Map[String, Int32] = Map([])
  for n in scene.nodes {
    let source = scene.node_source(n)
    let meta : Terms = if n.invocation is Some(_) {
      terms[n.asset]
    } else if book.get(source) is Some(entry) {
      { key: source, title: entry.purpose, tags: entry.tags, }
    } else {
      { key: source, title: "", tags: [], }
    }
    let mut name = ""
    if n.parent is Some(p) {
      children[p] = children.get_or_default(p, 0) + 1
      let parent = places[p]
      let owner = if parent.terms.key != "" {
        parent.terms.key
      } else {
        parent.source
      }
      // A preset may rename a role. Otherwise inherit the registered
      // component's name, even when the caller used an alias.
      for key in [owner, parent.source] {
        guard role_table.get(key) is Some(group) else { continue }
        let map = obj(group, key, "")
        if map.get(relative_key(p, n.id)) is Some(v) {
          guard v is String(label) && label != "" else {
            raise @forge.Invalid(key + ": invalid role name")
          }
          name = label
          break
        }
      }
    }
    name = human.get_or_default(n.id, name)
    let group = scene.batches.get_or_default(n.id, "")
    let batch_name = if group == "" {
      ""
    } else {
      live_batches[group] = true
      human.get_or_default(group, "")
    }
    places[n.id] = {
      node: n,
      name,
      batch: group,
      batch_name,
      terms: meta,
      source,
    }
  }
  let stale = []
  let mut stale_count = 0
  let mut uncertain = false
  for id, label in human {
    if !places.contains(id) && !live_batches.contains(id) {
      stale_count += 1
      if stale.length() < 5 {
        stale.push(prefix + id)
      }
      if names.any(s => label.to_lower().contains(s.to_lower())) ||
        (text != "" && label.to_lower().contains(text.to_lower())) {
        uncertain = true
      }
    }
  }
  let frame = zone.map(z => z.frame).unwrap_or(@forge.at(0, 0, 0))
  let trail : Array[Json] = []
  let mut step = 0
  while step <= names.length() {
    let narrowing = step < names.length()
    let needle = (if narrowing { names[step] } else { text }).to_lower()
    let branch = if root == "" { None } else { Some(scene.branch(root)) }
    let hits : Array[(Place, String)] = []
    let mut external = 0
    for id, place in places {
      if branch is Some(m) && (!m.contains(id) || id == root) {
        continue
      }
      if !narrowing && near is Some(area) {
        let p = frame.apply(place.node.world.position)
        if !area.contains(p.x, p.z) {
          continue
        }
      }
      if !narrowing && batch != "" && place.batch != batch {
        continue
      }
      if !narrowing && q.contains("children") && place.node.parent != Some(root) {
        continue
      }
      if !narrowing && material is Some(name) {
        guard bindings[id] is Object(row) &&
          row.get("material") == Some(Json::string(name)) else {
          continue
        }
        if exact != "" && id != exact {
          continue
        }
        if text != "" && place.matches(needle, false) is None {
          continue
        }
        if row.contains("external") {
          external += 1
        }
        hits.push((place, "material " + name))
        continue
      }
      if !narrowing && exact != "" {
        if id == exact {
          hits.push((place, "id"))
        }
      } else if !narrowing && batch != "" && needle == "" {
        hits.push((place, "batch " + batch))
      } else if place.matches(needle, narrowing) is Some(reason) {
        hits.push((place, reason))
      }
    }
    if narrowing && hits.length() == 1 {
      root = hits[0].0.node.id
      trail.push({ "id": root, "match": hits[0].1 })
      step += 1
      continue
    }
    let total = hits.length()
    // A text hit on a batch label is unsafe to save as a whole if some
    // hits belong to another call (or to no call). Check before paging.
    let mixed = !narrowing &&
      needle != "" &&
      total > 1 &&
      hits.any(pair => pair.0.batch_name.to_lower().contains(needle)) &&
      hits.any(pair => pair.0.batch != hits[0].0.batch)
    let status = if total == 0 {
      "none"
    } else if offset >= total {
      "past-end"
    } else if narrowing || mixed {
      "ambiguous"
    } else if external > 0 && (members || total == 1) {
      "external"
    } else if members && uncertain {
      "stale"
    } else if total > 1 {
      "multiple"
    } else if uncertain {
      "stale"
    } else {
      "unique"
    }
    let page : Array[Json] = []
    for i in offset..<total.min(offset + limit) {
      let (place, reason) = hits[i]
      let n = place.node
      let row : Json = {
        "id": n.id,
        "asset": n.asset,
        "position": frame.apply(n.world.position).to_json(),
        "edited": scene.overrides.contains(n.id),
        "children": children.get_or_default(n.id, 0),
        "match": reason,
      }
      if row is Object(m) {
        // Include the effective pose for nearby instances. Their common
        // asset parameters alone do not describe sampled size or heading.
        if !narrowing &&
          near is Some(_) &&
          transform_json(frame.compose(n.world)) is Object(pose) {
          m["rotation"] = pose["rotation"]
          m["scale"] = pose["scale"]
        }
        if !narrowing && bindings.get(n.id) is Some(Object(binding)) {
          for field in ["material", "slot", "external", "version"] {
            if binding.get(field) is Some(v) {
              m[field] = v
            }
          }
        }
        if place.batch_name != "" || (batch != "" && !narrowing) {
          m["batch"] = Json::string(place.batch)
        }
        if place.batch_name != "" {
          m["batchName"] = Json::string(place.batch_name)
        }
        if place.name != "" {
          m["name"] = Json::string(place.name)
        }
        if total == 1 && !narrowing {
          m["params"] = Json::object(n.config.copy())
          m["edit"] = Json::object(
            scene.overrides.get_or_default(n.id, Map([])).copy(),
          )
          if !scene.defaults.is_empty() {
            let mut cursor = n
            let layers : Array[Json] = []
            while cursor.parent is Some(parent) {
              cursor = places[parent].node
              if cursor.invocation is Some(_) &&
                scene.defaults.get(cursor.asset) is Some(items) &&
                items.get(relative_key(cursor.id, n.id)) is Some(value) {
                layers.push({
                  "asset": cursor.asset,
                  "params": Json::object(value.params.copy()),
                })
              }
            }
            if !layers.is_empty() {
              m["childDefaults"] = Json::array(layers)
            }
          }
          m["source"] = Json::string(place.source)
          m["parent"] = n.parent.map(Json::string).unwrap_or(Json::null())
          if n.invocation is Some(call) && !call.patch.is_empty() {
            m["placement"] = Json::object(call.patch.copy())
          }
        }
      }
      page.push(row)
    }
    let remaining = (total - offset - page.length()).max(0)
    let result : Json = {
      "zone": zone.map(z => Json::string(z.id)).unwrap_or(Json::null()),
      "scope": if root == "" {
        Json::null()
      } else {
        Json::string(root)
      },
      "status": status,
      "total": total,
      "offset": offset,
      "remaining": remaining,
      "staleLabels": stale,
      "staleCount": stale_count,
      "ignoredLabels": ignored,
      "geometry": false,
      "hits": page,
    }
    if result is Object(m) {
      if !narrowing && !members && status == "unique" && zone is None {
        m["context"] = scene.local_context(hits[0].0.node)
      }
      if near is Some(_) {
        m["near"] = q["near"]
      }
      if uncertain {
        m["uncertainLabels"] = true
      }
      if mixed {
        m["hint"] = Json::string(
          "命中不同来源。用 --batch 规则路径 限定一批，或 --id 选择单件。",
        )
      }
      if external > 0 {
        m["externalMatches"] = Json::number(external.to_double())
      }
      if status == "unique" && children.contains(hits[0].0.node.id) {
        let id = hits[0].0.node.id
        if hits[0].1.has_prefix("purpose ") {
          m["hint"] = Json::string(
            "用途命中的是组合本身。找子件可用 --under " +
            id +
            " --material KEY --style FILE",
          )
        }
        let mut edits = 0
        for key, _ in scene.branch(id) {
          if key != id && scene.overrides.contains(key) {
            edits += 1
          }
        }
        m["descendantEdits"] = Json::number(edits.to_double())
      }
      if members && (status == "multiple" || status == "unique") {
        let ids = hits.map(item => item.0.node.id)
        let selected = scene.branches(ids)
        let mut edits = 0
        let examples : Array[Json] = []
        for key, _ in selected {
          if scene.overrides.get(key) is Some(patch) && !patch.is_empty() {
            edits += 1
            if examples.length() < 3 {
              examples.push({ "id": key, "fields": patch.keys().collect() })
            }
          }
        }
        for id in ids {
          if selected[id].parent is Some(p) && selected.contains(p) {
            raise @forge.Invalid(id + ": overlapping matches, narrow selection")
          }
        }
        m["members"] = Json::array(ids.map(Json::string))
        m["selectedNodes"] = Json::number(selected.length().to_double())
        m["editedNodes"] = Json::number(edits.to_double())
        m["editExamples"] = Json::array(examples)
      }
      if !trail.is_empty() {
        m["trail"] = Json::array(trail)
      }
      if narrowing {
        m["unresolved"] = Json::string(names[step])
      }
      if remaining > 0 {
        m["nextOffset"] = Json::number((offset + page.length()).to_double())
      }
    }
    return result
  } nobreak {
    raise @forge.Invalid("invalid locate scope")
  }
}

///|
/// A few layout clues only. Keep them out of saved picks and don't force
/// geometry just to inspect a part. A nearby anchor implies no constraint.
fn Scene::local_context(self : Scene, n : Node) -> Json raise {
  let context : Obj = Map([])
  if measured_box(n.bounds) is Some(_) {
    let mut lo = n.world.position
    let mut hi = lo
    ignore(
      footprint_inside(n.world, n.bounds, n.id, v => {
        lo = @forge.vec(lo.x.min(v.x), lo.y.min(v.y), lo.z.min(v.z))
        hi = @forge.vec(hi.x.max(v.x), hi.y.max(v.y), hi.z.max(v.z))
        true
      }),
    )
    context["box"] = [lo.to_json(), hi.to_json()]
  }
  if self.mounts.get(n.id) is Some(Object(link)) {
    context["guide"] = link["guide"]
    context["at"] = link["at"]
  }
  let attached : Array[Json] = []
  let mut distance = 1.0e30
  for other in self.nodes {
    if self.mounts.get(other.id) is Some(Object(link)) &&
      link.get("guide") == Some(Json::string(n.id)) {
      if attached.length() < 3 {
        attached.push(Json::string(other.id))
      }
    } else if other.parent == n.parent &&
      other.id != n.id &&
      context.get("guide") != Some(Json::string(other.id)) {
      let d = audit_distance(n.world.position, other.world.position)
      if d < distance {
        distance = d
        context["nearest"] = {
          "id": other.id,
          "position": other.world.position.to_json(),
        }
      }
    }
  }
  if !attached.is_empty() {
    context["attached"] = Json::array(attached)
  }
  Json::object(context)
}
