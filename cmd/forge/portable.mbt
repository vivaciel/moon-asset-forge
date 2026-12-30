///|
/// Only the single-file Node distribution supplies this host. Normal
/// MoonBit builds, including unbundled JS, never contact the network.
#cfg(target="js")
extern "js" fn portable(op : String, value : String) -> String =
  #| (op, value) => typeof __mafHost === 'undefined' ? '' : __mafHost.request(op, value)

///|
#cfg(not(target="js"))
fn portable(_op : String, _value : String) -> String {
  ""
}

///|
#cfg(target="js")
extern "js" fn prepare(
  args : String,
  inventory : () -> String,
  proceed : () -> Unit,
) -> Unit =
  #| (args, local, resume) => typeof __mafHost === 'undefined' ? resume() : __mafHost.start(JSON.parse(args), local, resume)

///|
#cfg(target="js")
fn launch(args : Array[String], sketch? : Json) -> Unit {
  prepare(
    Json::array(args.map(Json::string)).stringify(),
    fn() {
      // Use exactly the same project/index validation and namespace rules
      // as the CLI. Never contact the host on a broken local catalog.
      let project = local_project(missing=[]) catch { _ => return "" }
      Json::array(project.search("", Map([]))).stringify()
    },
    () => run_cli(args, sketch?),
  )
}

///|
#cfg(not(target="js"))
fn launch(args : Array[String], sketch? : Json) -> Unit {
  run_cli(args, sketch?)
}

///|
fn discover(missing? : Array[String]) -> @recipe.Project raise {
  let project = local_project(missing?)
  let extra = if portable("browsing", "") == "" {
    portable("recipes", "")
  } else {
    portable("index", Json::array(project.search("", Map([]))).stringify())
  }
  if extra != "" && @json.parse(extra) is Array(records) {
    for item in records {
      guard item is [String(path), String(name), doc] else {
        raise @core.Invalid("invalid portable catalog")
      }
      project.add(doc, name, path)
    }
  }
  project
}

///|
fn scene_available(file : String) -> Bool raise {
  indexed_file(file, "scene") || portable("data", file) != ""
}

///|
fn portable_rows(dir : String) -> Array[@core.Params] raise {
  let extra = portable("cards", dir)
  let rows = []
  if extra != "" && @json.parse(extra) is Array(cards) {
    for card in cards {
      if card is Object(row) {
        rows.push(row)
      }
    }
  }
  rows
}
