// 运行 node scripts/trees/branch_test.mjs /path/to/three/package out/trees/pack.json，使用 three@0.188.0。
// 检查每棵树的根、树高、占地、分色和重放，不改布局、种子、其他实例或原包。
// 枝梢分团，树冠下应能看见主枝分叉。若另做图，固定机位 (3,1.6,4) 看向
// (0,1.05,0)，同焦距、同光照、同种子，对比实际输出网格。
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { branchGeometry } from './branch_geometry.mjs'
import { libraries } from './realize.mjs'

const {THREE,TreeGenerator} = await libraries(process.argv[2] || process.env.FORGE_TREE_PACKAGE)
assert.equal(THREE.REVISION, '188')
const read = file => JSON.parse(readFileSync(file, 'utf8'))
const rule = read(new URL('../../tools/branch@1.json', import.meta.url)).settings
const pack = read(process.argv[3] || 'out/trees/pack.json')
const treeID = pack.assets.find(a => a.source === 'forge/tree@1.0.0').id
const trees = pack.instances.filter(x => x.asset === treeID)
assert.ok(trees.length)
const original = structuredClone({rule, trees})
const {params, seed} = trees[0]
const build = (p = params, s = seed, r = rule) => branchGeometry(THREE, TreeGenerator, p, s, r)

function inspect(mesh, p) {
  const {positions, normals, colors, indices} = mesh
  assert.ok([positions, normals, colors, indices].every(Array.isArray))
  assert.equal(positions.length % 3, 0)
  assert.equal(positions.length, colors.length)
  assert.equal(positions.length, normals.length)
  assert.ok(indices.length > 0 && indices.length <= 3000 * 3)
  assert.equal(indices.length % 3, 0)
  assert.ok(indices.every(n => Number.isInteger(n) && n >= 0 && n < positions.length / 3))
  assert.ok(colors.every(x => x >= 0 && x <= 1))
  const root = new THREE.Vector3(), point = new THREE.Vector3()
  let top = 0, reach = 0, roots = 0
  for (let i = 0; i < positions.length; i += 3) {
    point.fromArray(positions, i)
    const r = Math.hypot(point.x, point.z)
    assert.ok(r <= p.radius && point.y >= 0 && point.y <= p.height)
    if (point.y === 0) { root.add(point); roots++ }
    reach = Math.max(reach, r)
    top = Math.max(top, point.y)
    assert.ok(Math.abs(point.fromArray(normals, i).length() - 1) < 1e-10)
  }
  assert.ok(roots >= 3 && root.length() < 1e-6)
  assert.ok(top >= .99999 * p.height && reach >= .99999 * p.radius)
  const a = new THREE.Vector3(), b = a.clone(), c = a.clone()
  for (let i = 0; i < indices.length; i += 3) {
    a.fromArray(positions, 3 * indices[i])
    b.fromArray(positions, 3 * indices[i + 1])
    c.fromArray(positions, 3 * indices[i + 2])
    assert.ok(b.sub(a).cross(c.sub(a)).lengthSq() > 0)
  }
}

const mesh = build()
const triangles = []
for (const instance of trees) {
  const result = build(instance.params, instance.seed)
  inspect(result, instance.params)
  triangles.push(result.indices.length / 3)
}
assert.deepEqual(mesh, build())
assert.notDeepEqual(mesh.positions, build(params, seed ^ 1).positions)
assert.notDeepEqual(build(params, 0).positions, build(params, 1).positions)
for (const change of [{branchAngle:[30]}, {children:[3,3,3]}, {levels:2}]) {
  assert.notDeepEqual(mesh.positions, build(params, seed, {...rule, ...change}).positions)
}
for (const key of ['crownColor', 'trunkColor']) {
  const paint = [232, 122, 61]
  const changed = build({...params, [key]:paint})
  for (const field of ['positions', 'indices', 'normals']) assert.deepEqual(mesh[field], changed[field])
  const target = params[key].map(x => x / 255)
  let count = 0
  for (let i = 0; i < mesh.colors.length; i += 3) {
    const source = mesh.colors.slice(i, i + 3)
    const hit = source.every((x, j) => x === target[j])
    if (hit) count++
    assert.deepEqual(changed.colors.slice(i, i + 3), hit ? paint.map(x => x / 255) : source)
  }
  assert.ok(count > 0 && count < mesh.colors.length / 3)
}
for (const [height, radius, taper, s] of [[.1, 10, 0, 0], [50, .05, .95, 0x7fffffff]]) {
  const p = {...params, height, radius, taper}
  inspect(build(p, s), p)
}
for (const change of [{height:Infinity}, {radius:0}, {taper:NaN}, {trunkColor:[0]}, {crownColor:[0,0,256]}]) {
  assert.throws(() => build({...params,...change}), new RegExp(Object.keys(change)[0]))
}
for (const s of [-1, 2**31, .5, NaN]) assert.throws(() => build(params, s), /seed/)
for (const change of [{levels:6}, {children:[2.5]}, {children:[]}, {branchAngle:[0]}, {angle:[40]}]) {
  assert.throws(() => build(params, seed, {...rule,...change}), new RegExp(Object.keys(change)[0]))
}
// 预算超限必须在访问 Three 之前抛错，防止先递归生成再丢弃。
for (const [levels, children, message] of [[4,[8,8,8],/分枝预算/], [3,[7,7],/三角形预算/]]) {
  assert.throws(() => branchGeometry(null, null, params, seed, {...rule, levels, children}), message)
}
assert.deepEqual({rule, trees}, original)
console.log(JSON.stringify({ok:true, node:process.version, three:THREE.REVISION, trees:trees.length, triangles}))
