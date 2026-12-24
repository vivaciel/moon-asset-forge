///|
/// Import a named node from a previously validated static recipe. Group
/// entries are local to the adapter. All leaves still use the caller's
/// catalog, budgets and edit lookup.
pub fn Call::adopt(
  self : Call,
  relative : String,
  entry : Entry,
  args : Params,
) -> Part raise {
  for name in relative.split("/") {
    valid_key(name.to_owned(), self.path)
  }
  let binding : Binding = { entry, args, owner: self, }
  binding.spawn(relative)
}

///|
/// Prevent legacy embedding from recursing through a new generator with
/// fresh budgets. Ordinary V2 composition always goes through make/bind.
pub fn Call::legacy_catalog(self : Call) -> Catalog {
  let out : Catalog = Map([])
  for id, e in self.runtime.book {
    if !(e.algorithm is Component(_, _)) {
      out[id] = e
    }
  }
  out
}

///|
pub fn Call::warn(self : Call, message : String) -> Unit {
  if !self.preview {
    self.runtime.warnings.push(self.path + ": " + message)
  }
}
