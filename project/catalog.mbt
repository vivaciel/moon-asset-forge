///|
/// Application composition root shared by the CLI and SDK.
pub fn catalog() -> @f.Catalog raise {
  let book = @library.catalog()
  register_lamp(book)
  register_housing(book)
  register_trail(book)
  register_frontage(book)
  register_yard(book)
  register_case(book)
  register_survey(book)
  register_dial(book)
  register_stall(book)
  book
}
