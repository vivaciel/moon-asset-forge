///|
/// Register project-specific style algorithms here. A card can replace the
/// calculated bevel or add other fields without changing this function.
pub fn style_rules() -> @recipe.StyleRules raise {
  let rules = @recipe.StyleRules::new()
  rules.register({
    id: "studio/edge-scale@1",
    implementation: "project/style.mbt#style_rules",
    defaults: { "factor": 0.5 },
    apply: (target, args) => {
      let factor = @f.number(args["factor"], "factor", 0.001, 100)
      guard target.params.get("bevel") is Some(Number(r, ..)) else {
        raise @f.Invalid("expected numeric bevel")
      }
      { "params": { "bevel": r * factor } }
    },
  })
  rules
}
