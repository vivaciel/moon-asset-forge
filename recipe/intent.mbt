///|
priv struct Intent {
  required : Bool
  steps : Array[Alternative]
}

///|
fn read_intents(
  land : Obj,
  calls : Map[String, Obj],
  boxes : Map[String, Occupied],
) -> Map[String, Intent] raise {
  let rules = params(land, "intent", "land")
  let result = Map([])
  for key, rule in rules {
    let path = "land.intent." + key
    guard boxes.contains(key) ||
      (calls.get(key) is Some(call) && !call.contains("follow")) else {
      raise @forge.Invalid(
        path + ": missing leader, expected BATCH or BATCH/KEY",
      )
    }
    guard land.get("avoid") != Some("off") else {
      raise @forge.Invalid(path + ": incompatible with avoid off")
    }
    let m = obj(rule, path, "onFail try")
    let action = str(m, "onFail", path)
    guard action == "error" || action == "skip" else {
      raise @forge.Invalid(path + ".onFail: use error or skip")
    }
    result[key] = {
      required: action == "error",
      steps: read_alternatives(m, path),
    }
  }
  result
}

///|
/// Associate edits, including edits on followers and nested children, with
/// their placement owner. The normal replay still checks the complete path.
fn edited_leaders(
  raw : Obj,
  calls : Map[String, Obj],
) -> Map[String, String] raise {
  let edited = Map([])
  if raw.contains("edits") {
    for edit in arr(raw, "edits", "plan") {
      let id = str(obj(edit, "edit", ""), "id", "edit")
      if id.split("/").take(2).collect() is [batch, key] &&
        calls.get(batch.to_owned()) is Some(call) {
        let name = if call.get("follow") is Some(String(leader)) {
          leader
        } else {
          batch.to_owned()
        }
        edited[name + "/" + key.to_owned()] = id
      }
    }
  }
  edited
}

///|
priv struct LandReview {
  mut stage : String
  resolved : Array[Json]
  mut edit_warning : String
  mut placed : Int32
  mut skipped : Int32
  mut blocked : Int32
  mut explicit_skips : Int32
  mut manual : Int32
  mut warning : String
  problems : Array[Json]
  waived : Array[Json]
}

///|
fn LandReview::new() -> LandReview {
  {
    stage: "sampling",
    resolved: [],
    edit_warning: "",
    placed: 0,
    skipped: 0,
    blocked: 0,
    explicit_skips: 0,
    manual: 0,
    warning: "",
    problems: [],
    waived: [],
  }
}

///|
fn LandReview::note(
  self : LandReview,
  id : String,
  by : String,
  fatal : Bool,
  implicit : Bool,
) -> Unit {
  if fatal {
    self.blocked += 1
    if self.problems.length() < 3 {
      self.problems.push({ "id": id, "blockedBy": by })
    }
  } else {
    self.skipped += 1
    if self.waived.length() < 3 {
      self.waived.push({ "id": id, "blockedBy": by })
    }
    if implicit {
      self.manual += 1
      if self.manual == 1 {
        self.warning = "land: handwritten slot " +
          id +
          " skipped by " +
          by +
          ". Set land.intent or check land PLAN --preflight"
      }
    }
  }
}

///|
/// A planning failure is data here. No files, meshes or partial worlds.
pub fn Project::preflight(
  self : Project,
  input : Json,
  book : @forge.Catalog,
) -> Json raise {
  let review = LandReview::new()
  let reply : Obj = { "ok": false, "geometry": false }
  try {
    let plan = self.plan_with_capture(input, book, review~)
    review.stage = "verified"
    reply["ok"] = true
    reply["zones"] = Json::number(plan.recipes.length().to_double())
    reply["instances"] = Json::number(plan.instances.to_double())
  } catch {
    @forge.Invalid(msg) => reply["error"] = Json::string(msg)
    e => raise e
  }
  reply["stage"] = Json::string(review.stage)
  if review.stage != "sampling" {
    if input is Object(source) && source.get("land") is Some(Object(land)) {
      reply["terrain"] = true
      reply["avoid"] = land.get_or_default("avoid", "skip")
      reply["inspect"] = if review.blocked > 0 {
        Json::string("land PLAN --status blocked")
      } else if !review.resolved.is_empty() {
        Json::string("land PLAN --status resolved")
      } else {
        Json::string("land PLAN --id BATCH/KEY")
      }
    } else {
      reply["terrain"] = false
      reply["avoid"] = "off"
    }
    reply["placed"] = Json::number(review.placed.to_double())
    reply["resolved"] = Json::number(review.resolved.length().to_double())
    reply["resolvedExamples"] = Json::array(
      review.resolved[:review.resolved.length().min(3)].to_owned(),
    )
    if review.edit_warning != "" {
      reply["editWarning"] = Json::string(review.edit_warning)
    }
    reply["blocked"] = Json::number(review.blocked.to_double())
    reply["skipped"] = Json::number(review.skipped.to_double())
    reply["explicitSkips"] = Json::number(review.explicit_skips.to_double())
    reply["implicitSlotSkips"] = Json::number(review.manual.to_double())
    reply["blockedExamples"] = Json::array(review.problems)
    reply["skippedExamples"] = Json::array(review.waived)
    if review.manual > 0 {
      reply["warning"] = Json::string(review.warning)
    }
  }
  Json::object(reply)
}
