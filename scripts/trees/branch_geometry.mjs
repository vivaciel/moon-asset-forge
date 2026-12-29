// 可选转换器。THREE 与 TreeGenerator 由调用者从同一份 three@0.188.0 导入。
// 规则的层数包括树干。children 和 branchAngle 逐层给出，末项可重复沿用。
const MAX_BRANCHES = 64
const MAX_TRIANGLES = 3000
const TRUNK = 9, SIDES = 6, STEP = 1.35, RATIO = .62, VARIANCE = .20

function number(value, name, min, max, integer = false) {
  if (!Number.isFinite(value) || value < min || value > max || (integer && !Number.isInteger(value))) {
    throw new RangeError(name + ' 必须为 ' + min + ' 到 ' + max + ' 的' + (integer ? '整数' : '有限数'))
  }
  return value
}

function values(array, name, min, max, integer = false, size = 1) {
  if (!Array.isArray(array) || array.length < size || array.length > 3) {
    throw new TypeError(name + ' 需要 ' + (size === 3 ? '3' : '1 到 3') + ' 个数值')
  }
  return Array.from(array, value => number(value, name, min, max, integer))
}

function budget(levels, children) {
  // 在递归之前计算每层最长枝的管面上限，另计每个枝梢的二十面体。
  let count = 1, length = TRUNK, branches = 0, triangles = 0
  for (let i = 0; i < levels; i++) {
    branches += count
    const sections = Math.max(3, Math.round(length / STEP))
    triangles += count * (2 * sections * (SIDES - i) + 20)
    count *= children[Math.min(i, children.length - 1)]
    length *= RATIO * (1 + VARIANCE)
  }
  if (branches > MAX_BRANCHES) throw new RangeError('分枝预算超过 ' + MAX_BRANCHES)
  if (triangles > MAX_TRIANGLES) throw new RangeError('三角形预算超过 ' + MAX_TRIANGLES)
  return branches
}

function tips(THREE, wood, expected) {
  // r188 不提供骨架接口。每根管连续编号，首三角形从底环跨到第二环，
  // 最后一环的中心即枝梢。检查此约定，避免更新依赖后悄悄将叶片挂错。
  const p = wood.attributes.position, ix = wood.index.array
  const result = []
  let last = -1, sides = 0
  function end() {
    const tip = new THREE.Vector3()
    for (let j = 0; j < sides; j++) {
      const k = last - j
      tip.x += p.getX(k)
      tip.y += p.getY(k)
      tip.z += p.getZ(k)
    }
    result.push(tip.divideScalar(sides))
  }
  for (let i = 0; i < ix.length; i += 3) {
    const a = ix[i], b = ix[i + 1], c = ix[i + 2]
    if (a > last) {
      if (sides) end()
      sides = c - a
      if (a !== last + 1 || b !== c + 1 || sides < 3 || sides > SIDES) {
        throw new Error('TreeGenerator 管面索引不兼容')
      }
    }
    last = Math.max(last, a, b, c)
  }
  end()
  if (result.length !== expected || last + 1 !== p.count) throw new Error('TreeGenerator 枝梢数量不兼容')
  return result
}

export function branchGeometry(THREE, TreeGenerator, params, seed, rule) {
  number(seed, 'seed', 0, 0x7fffffff, true)
  const height = number(params.height, 'height', .1, 50)
  const radius = number(params.radius, 'radius', .05, 10)
  const taper = number(params.taper, 'taper', 0, .95)
  const rgb = name => values(params[name], name, 0, 255, false, 3).map(n => n / 255)
  const trunk = rgb('trunkColor'), crown = rgb('crownColor')
  for (const key of Object.keys(rule)) {
    if (!['levels', 'children', 'branchAngle'].includes(key)) throw new TypeError('未知分枝参数 ' + key)
  }
  const levels = number(rule.levels, 'levels', 2, 4, true)
  const children = values(rule.children, 'children', 1, 8, true)
  const angles = values(rule.branchAngle, 'branchAngle', 10, 80)
  const branches = budget(levels, children)
  const material = new THREE.MeshBasicMaterial()
  const generator = new TreeGenerator(material)
    .setSeed(seed || 0x80000000) // Three 将 0 视为 1。保留 Forge 的两个独立种子。
    .setLevels(levels).setChildren(children).setBranchAngle(angles)
    .setTrunkLength(TRUNK).setRadialSegments(SIDES).setSectionLength(STEP)
    .setLengthRatio(RATIO).setLengthVariance(VARIANCE).setMinLength(0)
    .setTrunkRadius(.58).setMinRadius(.065).setTrunkClear(.36)
    .setGnarl([.12, .17, .21, .25]).setAngleVariance(17).setUpPull(.38)
    .setBranchLengthFalloff(.12 + taper * .48)
  const wood = generator.build().geometry
  const leaf = new THREE.IcosahedronGeometry(1, 0)
  try {
    const positions = Array.from(wood.attributes.position.array)
    const normals = Array.from(wood.attributes.normal.array)
    const colors = [], indices = Array.from(wood.index.array)
    for (let i = 0; i < positions.length; i += 3) colors.push(...trunk)
    const {position, normal} = leaf.attributes
    for (const tip of tips(THREE, wood, branches)) {
      // 每梢一小簇扁叶，依据枝梢位置改变大小，不消耗任何随机序列。
      const r = (levels === 4 ? 1.12 : 1.42) * (1 + .19 * Math.sin(tip.x + tip.z * 2))
      for (let i = 0; i < position.count; i++) {
        indices.push(positions.length / 3)
        positions.push(tip.x + r * position.getX(i), tip.y + r * .48 * position.getY(i), tip.z + r * position.getZ(i))
        normals.push(normal.getX(i), normal.getY(i) / .48, normal.getZ(i))
        colors.push(...crown)
      }
    }
    if (indices.length > MAX_TRIANGLES * 3) throw new RangeError('实际三角形超出预算')

    // 沿根轴缩放整体，保持原点与圆形占地。法线应用逆转置并单位化。
    let reach = 0, top = 0
    for (let i = 0; i < positions.length; i += 3) {
      reach = Math.max(reach, Math.hypot(positions[i], positions[i + 2]))
      top = Math.max(top, positions[i + 1])
      if (positions[i + 1] < 0) throw new RangeError('分枝低于根部，请收小分枝角')
    }
    const sx = radius * (1 - 1e-7) / reach, sy = height / top
    for (let i = 0; i < positions.length; i += 3) {
      positions[i] *= sx
      positions[i + 1] = Math.min(height, positions[i + 1] * sy)
      positions[i + 2] *= sx
      const nx = normals[i] / sx, ny = normals[i + 1] / sy, nz = normals[i + 2] / sx
      const length = Math.hypot(nx, ny, nz)
      if (!(length > 0 && Number.isFinite(length))) throw new Error('法线无效')
      normals[i] = nx / length
      normals[i + 1] = ny / length
      normals[i + 2] = nz / length
    }
    return {positions, normals, colors, indices}
  } finally {
    wood.dispose()
    leaf.dispose()
    material.dispose()
  }
}
