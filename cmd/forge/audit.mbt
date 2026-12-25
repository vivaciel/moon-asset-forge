///|
fn world_audit(
  book : @core.Catalog,
  before : String,
  after : String,
  flags : ArrayView[String],
) -> Unit raise {
  let mut follow = false
  let mut all = false
  for flag in flags {
    match flag {
      "--follow" if !follow => follow = true
      "--all" if !all => all = true
      _ => raise @core.Invalid("world-audit BEFORE AFTER [--follow] [--all]")
    }
  }
  fn load(file : String, name : String) -> (Json, Json) raise {
    let raw = read(folder(file) + name)
    (raw, expand_recipe(raw))
  }
  let result = @recipe.World::new(read(before)).audit(
    @recipe.World::new(read(after)),
    book,
    name => load(before, name),
    name => load(after, name),
    follow~,
    all~,
  )
  println(result.stringify(escape_slash=false))
}
