// The input is only data. The generator comes from the host's installation,
// never a module path in a pack, project recipe or downloaded script.
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { branchGeometry } from './branch_geometry.mjs'

export async function libraries(root) {
  const url = name => pathToFileURL(resolve(root, name)).href
  const THREE = await import(root ? url('build/three.module.js') : 'three')
  if (THREE.REVISION !== '188') throw Error('分枝适配器需要 three@0.188.0')
  const {TreeGenerator} = await import(root
    ? url('examples/jsm/generators/TreeGenerator.js')
    : 'three/addons/generators/TreeGenerator.js')
  return {THREE, TreeGenerator}
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    const {rule, trees} = JSON.parse(readFileSync(0,'utf8'))
    const {THREE,TreeGenerator} = await libraries(process.env.FORGE_TREE_PACKAGE)
    for (const {seed,params} of trees) {
      const mesh = branchGeometry(THREE, TreeGenerator, params, seed, rule)
      // One prototype per line. Keep the output bounded even on a dense tile.
      process.stdout.write(JSON.stringify(mesh)+'\n')
    }
  } catch (error) {
    console.error(error.code === 'ERR_MODULE_NOT_FOUND'
      ? '需要本地 three@0.188.0，设置 FORGE_TREE_PACKAGE 指向解包后的 three 目录。'
      : error.message)
    process.exitCode=1
  }
}
