///|
/// Evaluate each rule once. Only the routing barrier changes evaluation
/// order. Return to author order before avoidance, zoning and replay.
priv struct RoadPass {
  downstream : Map[String, String]
  connect : (Map[String, Space]) -> Unit raise
}

///|
fn road_pass(
  original : Obj,
  raw : Obj,
  calls : Map[String, Obj],
  grid : Grid?,
  inputs : Array[RoutedSlot],
  save : (Landscape) -> Unit,
) -> RoadPass? raise {
  guard original.get("land") is Some(Object(m)) && grid is Some(region) else {
    return None
  }
  let aliases : Map[String, String] = Map([])
  if m.contains("roads") {
    for row in arr(m, "roads", "land") {
      let id = str(obj(row, "road", ""), "id", "road")
      aliases[id] = id
    }
  }
  if raw.contains("spaces") {
    let rows = arr(raw, "spaces", "plan")
    let keep = []
    let seen = Map([])
    for row in rows {
      let space = obj(row, "space", "")
      let id = identifier(space, "space")
      if seen.contains(id) {
        raise @forge.Invalid("duplicate space " + id)
      }
      seen[id] = true
      if space.contains("road") {
        ignore(obj(row, "spaces." + id, "id road"))
        let road = str(space, "road", "spaces." + id)
        if !aliases.contains(road) {
          raise @forge.Invalid("spaces." + id + ": missing road " + road)
        }
      } else {
        keep.push(row)
      }
    }
    for row in rows {
      let space = obj(row, "space", "")
      let id = identifier(space, "space")
      if space.get("road") is Some(String(road)) {
        aliases[id] = road
      } else {
        aliases.remove(id)
      }
    }
    raw["spaces"] = Json::array(keep)
  }
  let downstream : Map[String, String] = Map([])
  let needed : Map[String, String] = Map([])
  let seen = Map([])
  for id, call in calls {
    if call.get("space") is Some(String(name)) &&
      aliases.get(name) is Some(road) {
      downstream[id] = road
      needed[name] = road
    }
    if call.get("follow") is Some(String(leader)) {
      if !seen.contains(leader) {
        raise @forge.Invalid(
          id + ".follow: expected earlier sibling rule or slots " + leader,
        )
      }
      if downstream.get(leader) is Some(road) {
        downstream[id] = road
      }
    }
    seen[id] = true
  }
  if downstream.is_empty() {
    return None
  }
  if m.contains("protect") {
    for key in arr(m, "protect", "land") {
      if key is String(id) &&
        downstream.get(id.split("/").take(1).collect().join("")) is Some(road) {
        raise @forge.Invalid(
          "land.protect: cycle " +
          id +
          " -> road/" +
          road +
          " -> " +
          id +
          "; use land.intent or independent slots",
        )
      }
    }
  }
  let connect = fn(spaces : Map[String, Space]) -> Unit raise {
    let before = original.copy()
    let upstream = inputs.copy()
    if original.contains("moves") {
      before["moves"] = Json::array(
        arr(original, "moves", "plan").filter(v => {
          !(v is Object(change) &&
          change.get("id") is Some(String(id)) &&
          downstream.contains(id.split("/").take(1).collect().join("")))
        }),
      )
    }
    let moves = apply_moves(before, upstream, calls, [], [])
    let field = landscape(
      original,
      region,
      upstream,
      calls,
      moves,
      routing=true,
    )
    save(field)
    let paths = Map([])
    let roads = arr(
      obj(field.surface.expanded(), "surface", ""),
      "roads",
      "surface",
    )
    for row in roads {
      let spec = obj(row, "road", "")
      paths[str(spec, "id", "road")] = spec
    }
    let cache = Map([])
    for name, road in needed {
      if !cache.contains(road) {
        let points = arr(paths[road], "points", road).map(v => {
          guard v is Array([Number(x, ..), Number(z, ..)]) else {
            raise @forge.Invalid("invalid route " + road)
          }
          @forge.vec(x, 0, z)
        })
        let width = @forge.num(paths[road], "width")
        let gap = @forge.number(
          m.get_or_default("gap", 0),
          "land.gap",
          0,
          10000,
        )
        cache[road] = field.surface.road_path(points, width, gap) catch {
          @forge.Invalid(msg) =>
            raise @forge.Invalid("road/" + road + ": " + msg)
          e => raise e
        }
      }
      spaces[name] = { area: Path(cache[road]), frame: @forge.at(0, 0, 0), }
    }
  }
  Some({ downstream, connect, })
}
