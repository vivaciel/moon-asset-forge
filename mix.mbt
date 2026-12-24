///|
/// Plan the entire row once. Each candidate must belong to this call and
/// fit the same reservation. A custom picker receives a slot-local seed and
/// returns a zero-based candidate index, independent of traversal order.
pub fn Call::mix(
  self : Call,
  name : String,
  rule : String,
  space : Space,
  candidates : Array[(Binding, Double)],
  reserve~ : Footprint,
  params~ : Params = Map([]),
  frame~ : Transform = at(0, 0, 0),
  pick? : (Placement, Int32) -> Int32 raise,
) -> Batch raise {
  let id = self.path + "/" + name
  if candidates.is_empty() || candidates.length() > 256 {
    raise Invalid(id + ": expected 1..256 candidates")
  }
  let units : Array[(Binding, Footprint)] = []
  let ceilings = []
  let mut total = 0.0
  for i, pair in candidates {
    let (binding, weight) = pair
    let path = id + ".mix[" + i.to_string() + "]"
    if !physical_equal(binding.owner, self) {
      raise Invalid(path + ": binding belongs to another call")
    }
    if !weight.is_finite() || weight < 0.000001 || weight > 1000000 {
      raise Invalid(path + ": invalid weight")
    }
    let unit = binding.measure()
    unit.check_slot(unit, path, reserve~)
    units.push((binding, unit))
    total += weight
    ceilings.push(total)
  }
  self.place_batch(name, rule, space, params, frame, reserve, Some(reserve), (
    slot,
    seed,
  ) => {
    if pick is Some(select) {
      let index = select(slot, derive_seed(seed, "mix/" + slot.key))
      if index < 0 || index >= units.length() {
        raise Invalid(id + "/" + slot.key + ": invalid candidate index")
      }
      units[index]
    } else {
      let ticket = sample(seed, "mix/" + slot.key) * total
      let mut index = 0
      while index + 1 < units.length() && ticket >= ceilings[index] {
        index += 1
      }
      units[index]
    }
  })
}
