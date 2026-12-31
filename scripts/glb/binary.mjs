// Minimal binary glTF writer. The first row in each embedded image is read
// at v=0, exactly the order in which makeSurfaceMaps supplies the pixels.
import { endianness } from 'node:os';
import { crc32, deflateSync } from 'node:zlib';

function words(...values) {
  const data=Buffer.alloc(values.length*4);
  values.forEach((value,i)=>data.writeUInt32LE(value,4*i));
  return data;
}

function png(rgba) {
  const size=Math.sqrt(rgba.length/4), stride=size*4+1;
  const pixels=Buffer.alloc(size*stride);
  for(let y=0;y<size;y++)
    pixels.set(rgba.subarray(4*y*size,4*(y+1)*size),y*stride+1);
  function chunk(tag,bytes) {
    const data=Buffer.concat([Buffer.from(tag),bytes]);
    return Buffer.concat([words(bytes.length).swap32(),data,words(crc32(data)).swap32()]);
  }
  const header=Buffer.concat([words(size,size).swap32(),Buffer.from([8,6,0,0,0])]);
  return Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),
    chunk('IHDR',header),chunk('IDAT',deflateSync(pixels)),chunk('IEND',Buffer.alloc(0))]);
}

function pad(data,byte=0) {
  return Buffer.concat([data,Buffer.alloc((-data.length)&3,byte)]);
}

export function binary(scene) {
  const chunks=[], views=scene.bufferViews=[], accessors=scene.accessors=[];
  let length=0;
  function append(bytes,target) {
    const index=views.push({buffer:0,byteOffset:length,byteLength:bytes.length,target})-1;
    const part=pad(bytes);
    chunks.push(part);
    length+=part.length;
    return index;
  }
  function texture(name,pixels) {
    const source=(scene.images??=[]).push({name,bufferView:append(png(pixels)),mimeType:'image/png'})-1;
    return {index:(scene.textures??=[]).push({source})-1};
  }
  function accessor(values,n,position=false) {
    const index=n===1;
    const small=index&&values.every(i=>i<65535);
    const data=small?new Uint16Array(values):index?new Uint32Array(values):new Float32Array(values);
    const bytes=Buffer.from(data.buffer);
    if(endianness()!=='LE')small?bytes.swap16():bytes.swap32();
    const bufferView=append(bytes,index?34963:34962);
    const spec={bufferView,componentType:small?5123:index?5125:5126,count:data.length/n,type:index?'SCALAR':'VEC'+n};
    if(position) {
      spec.min=[Infinity,Infinity,Infinity];
      spec.max=[-Infinity,-Infinity,-Infinity];
      data.forEach((v,i)=>{
        spec.min[i%3]=Math.min(spec.min[i%3],v);
        spec.max[i%3]=Math.max(spec.max[i%3],v);
      });
    }
    return accessors.push(spec)-1;
  }
  function encode() {
    scene.buffers=[{byteLength:length}];
    const json=pad(Buffer.from(JSON.stringify(scene)),32);
    return Buffer.concat([words(0x46546c67,2,28+json.length+length,json.length,0x4e4f534a),
      json,words(length,0x004e4942),...chunks]);
  }
  return {texture,accessor,encode};
}
