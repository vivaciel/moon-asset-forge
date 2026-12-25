///|
priv struct ReplyFile {
  path : String
  handle : @fs.File
}

///|
/// Only reduce numeric data arrays. Never hide warnings, failures or IDs
/// based on their position in a list. The digest is a display hint only.
fn compact_reply(doc : Json) -> Json {
  match doc {
    Object(m) => {
      let copy = m.copy()
      for k, v in m {
        copy[k] = compact_reply(v)
      }
      Json::object(copy)
    }
    Array(a) =>
      if a.length() > 5 &&
        a
        .iter()
        .all(v => {
          v is Number(_, ..) ||
          (v is Array(row) && row.iter().all(n => n is Number(_, ..)))
        }) {
        let key = snapshot_digest(doc)
        { "rows": a.length(), "hash": key[:10].to_owned() }
      } else {
        Json::array(a.map(compact_reply))
      }
    _ => doc
  }
}

///|
fn reply(doc : Json, details : ReplyFile?) -> Unit raise {
  if details is Some(file) && compact_reply(doc) is Object(short) {
    file.handle.write(@utf8.encode(doc.stringify(escape_slash=false) + "\n"))
    short["details"] = Json::string(file.path)
    println(Json::object(short).stringify(escape_slash=false))
  } else {
    println(doc.stringify(escape_slash=false))
  }
}
