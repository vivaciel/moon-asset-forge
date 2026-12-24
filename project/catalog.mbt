///|
/// Application composition root shared by the CLI and SDK.
pub fn catalog() -> @f.Catalog raise {
  let book = @library.catalog()
  register_lamp(book)
  book
}
