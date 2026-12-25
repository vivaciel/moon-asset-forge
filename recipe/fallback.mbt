///|
priv struct Alternative {
  target : @forge.Vec?
  offset : @forge.Vec
  factor : Double
}

///|
fn read_alternatives(rule : Obj, path : String) -> Array[Alternative] raise {
  if !rule.contains("try") {
    return []
  }
  let steps = arr(rule, "try", path)
  guard !steps.is_empty() && steps.length() <= 16 else {
    raise @forge.Invalid(path + ".try: expected 1..16 alternatives")
  }
  let result = []
  for i, item in steps {
    let at = path + ".try[" + i.to_string() + "]"
    let m = obj(item, at, "offset position scale")
    if m.is_empty() || (m.contains("offset") && m.contains("position")) {
      raise @forge.Invalid(
        at + ": use offset or position, optionally with scale",
      )
    }
    let factor = @forge.number(
      m.get_or_default("scale", 1),
      at + ".scale",
      0.05,
      1,
    )
    let target = m
      .get("position")
      .map(v => @forge.vector(v, at + ".position", -1.0e12, 1.0e12))
    let offset = @forge.vector(
      m.get_or_default("offset", [0, 0, 0]),
      at + ".offset",
      -1.0e12,
      1.0e12,
    )
    result.push({ target, offset, factor, })
  }
  result
}

///|
fn Landscape::strategy(
  self : Landscape,
  batch : String,
  id : String,
) -> Intent? {
  if self.intents.contains(id) {
    self.intents.get(id)
  } else {
    self.intents.get(batch)
  }
}

///|
priv struct Trials {
  failures : Map[String, Occupied]
  replaced : Map[String, RoutedSlot]
  boxes : Map[String, Occupied]
  attempts : Map[String, Array[String]]
}

///|
/// Claim every original winner first. Only originally rejected families may
/// compete for remaining space, and only at explicitly authorized poses.
fn Landscape::settle(
  self : Landscape,
  inputs : Array[RoutedSlot],
  calls : Map[String, Obj],
  index : Clearance,
  fixed : Map[String, Bool],
  omit : Map[String, Bool],
  policy : Json,
) -> Trials raise {
  let trials : Trials = {
    failures: Map([]),
    replaced: Map([]),
    boxes: Map([]),
    attempts: Map([]),
  }
  let retry : Map[String, Array[RoutedSlot]] = Map([])
  for priority in [true, false] {
    for input in inputs {
      let batch = input.batch
      let key = input.item.key
      if calls[batch].get("follow") is Some(String(leader)) {
        if !priority && retry.get(leader + "/" + key) is Some(group) {
          group.push(input)
        }
        continue
      }
      let id = batch + "/" + key
      if (fixed.contains(batch) || fixed.contains(id)) != priority {
        continue
      }
      let b = self.boxes[id]
      let intent = self.strategy(batch, id)
      let blocker = if omit.contains(id) {
        omit.remove(id)
        Some({ ..b, id: "omit", })
      } else if self.filtered.get(id) is Some(filter) {
        Some({ ..b, id: filter, })
      } else if policy == "off" {
        None
      } else if intent is Some(_) && !b.within(self.boundary) {
        Some(self.boundary)
      } else {
        index.conflict(b)
      }
      if blocker is Some(by) {
        trials.failures[id] = by
        if !priority &&
          !self.moves.contains(id) &&
          by.id != "omit" &&
          !self.filtered.contains(id) &&
          intent is Some(rule) &&
          !rule.steps.is_empty() {
          retry[id] = [input]
        }
      }
    }
  }
  for name, _ in omit {
    raise @forge.Invalid("land.omit: missing leader " + name)
  }
  let mut work = 0
  let mut checks = 0
  for id, family in retry {
    let head = family[0]
    let origin = head.item.pose.position
    let rule = self.strategy(head.batch, id).unwrap()
    let reasons = [trials.failures[id].id]
    trials.attempts[id] = reasons
    for step in rule.steps {
      work += family.length()
      if work > 200000 {
        raise @forge.Invalid(
          "land.intent: retry budget exceeded (200000 family members), reduce try or narrow rules",
        )
      }
      let position = step.target.unwrap_or(origin.plus(step.offset))
      let moved = family.map(row => {
        let pose = row.item.pose
        let point = position.plus(
          pose.position.plus(origin.times(-1)).times(step.factor),
        )
        let next = { ..pose, position: point, scale: pose.scale * step.factor, }
        { ..row, item: { ..row.item, pose: next, }, }
      })
      let box = envelopes(moved, calls)[id]
      if !box.within(self.boundary) {
        reasons.push("boundary")
        continue
      }
      if self.groups.get(head.batch) is Some(bands) {
        let mut rejected = false
        for n, band in bands {
          checks += band.cost
          if checks > 32000000 {
            raise @forge.Invalid("land.bands: retry distance budget exceeded")
          }
          if !band.permits((band.measure)(position)) {
            reasons.push("band/" + head.batch + "/" + n.to_string())
            rejected = true
            break
          }
        }
        if rejected {
          continue
        }
      }
      if index.conflict(box) is Some(by) {
        reasons.push(by.id)
        continue
      }
      trials.failures.remove(id)
      trials.boxes[id] = box
      for row in moved {
        trials.replaced[row.batch + "/" + row.item.key] = row
      }
      break
    }
  }
  trials
}

///|
fn Landscape::grounded(
  self : Landscape,
  row : RoutedSlot,
  absolute : Bool,
) -> @forge.Transform raise {
  let pose = row.item.pose
  if absolute {
    return pose
  }
  let p = pose.position
  {
    ..pose,
    position: @forge.vec(p.x, p.y + self.surface.height(p.x, p.z), p.z),
  }
}
