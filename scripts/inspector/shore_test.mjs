// node scripts/inspector/shore_test.mjs [three-0.174.0.tgz]
// Use the viewer's verified Three.js core directly, without a browser or npm install.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';

const archive = process.argv[2] || process.env.FORGE_THREE || 'out/review/three-0.174.0.tgz';
const core = execFileSync('python3', ['-B', '-c',
  'import sys; sys.path.insert(0,sys.argv[1]); import preview_pack; print(preview_pack.program(preview_pack.Path(sys.argv[2]))[0])',
  fileURLToPath(new URL('.', import.meta.url)), archive]);
const T = await import('data:text/javascript;base64,' + core.toString('base64'));
const src = readFileSync(new URL('shore.mjs', import.meta.url), 'utf8');
const {shoreField} = await import('data:text/javascript,' + encodeURIComponent(src + '\nexport {shoreField};'));

function batch(geometry, nature, ...locations) {
  geometry.computeBoundingBox();
  const items = locations.map(p => ({pose:new T.Matrix4().makeTranslation(...p)}));
  return {geometry, material:{userData:{nature}}, userData:{items}};
}

// Inspect a texel in world metres, using the same packed units as the shader.
function sample(...meshes) {
  const field = shoreField(T, meshes);
  const {width, height, data} = field.shoreMap.value.image;
  const rect = field.shoreRect.value;
  return (x,z=0) => {
    const col = Math.floor((x-rect.x)*width/rect.z);
    const row = Math.floor((z-rect.y)*height/rect.w);
    const [d,s,bed,water] = data.subarray(4*(row*width+col), 4*(row*width+col+1));
    return {depth:(d-64)/80, shore:(s-64)/80, bed, water};
  };
}
function near(actual, expected) {
  assert.ok(Math.abs(actual-expected)<.025, `expected ${expected} m, got ${actual} m`);
}

const tile = new T.PlaneGeometry(3, 3).rotateX(-Math.PI/2);
const water = batch(tile, 'shallows', [-1.5,1,0], [1.5,1,0]);
const bridge = batch(new T.BoxGeometry(4,.2,.4), undefined, [0,1.3,0]);
assert.equal(shoreField(T, [bridge, batch(tile,'water',[0,1,0])]), null);

assert.ok(shoreField(T, [water]).stream.value.x>0);
assert.deepEqual(shoreField(T, [water], [-.6,.2]).stream.value.toArray(), [-.6,.2]);
const open = sample(bridge, water);
for (const x of [-2.98, 0, 2.98]) {
  const p = open(x);
  assert.ok(p.water && !p.bed && p.shore>2 && p.depth>2, 'open boundary, tile seam, or bridge made a bank');
}
assert.equal(open(3.02).water, 0);

const pier = batch(new T.BoxGeometry(.3,1,.4), undefined, [.3,1,0]);
const cliff = sample(water, pier);
near(cliff(-.1).shore, .25); // Distance crosses the tile seam.
near(cliff(.3).shore, -.15);
near(cliff(.5).shore, .05);
assert.equal(cliff(-.1).bed, 0);

const split = sample(batch(tile,'shallows',[-1.5,1,0],[1.5,2,0]),
  batch(new T.BoxGeometry(.3,.6,.4),undefined,[-.3,1,0]));
near(split(-.05).shore, .1);
assert.ok(split(.15).shore>2, 'foam crossed onto a higher pool');

// Flared hull radius is .35 m at the waterline and .60 m at its rim.
const hull = sample(water, batch(new T.CylinderGeometry(.6,.1,1,64),undefined,[0,1,0]));
near(hull(.45).shore, .1);
near(hull(.27).shore, -.08);
assert.equal(hull(.45).bed, 0);
const flat = sample(water, batch(new T.BoxGeometry(.4,.5,.4),undefined,[0,1.25,0]));
near(flat(.3).shore, .1); // A flat keel can rest exactly on the water.

// Beach elevation y=1-x/4. Water depth and distance must differ.
const plane = new T.PlaneGeometry(7,4).rotateX(-Math.PI/2).rotateZ(-Math.atan(.25));
const beach = sample(batch(plane,'sand',[0,1,0]), bridge, water);
for (const x of [-.4, .24, 1.8]) {
  const p = beach(x);
  near(p.shore,x);
  near(p.depth,x/4);
  assert.equal(Boolean(p.bed),x>0);
}
console.log('shore field OK');
