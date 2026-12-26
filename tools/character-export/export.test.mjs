import {test} from 'node:test'
import assert from 'node:assert/strict'
import {planClips} from './export.mjs'
import {accessoryPass} from './accessories.mjs'

const fixture = () => {
  const c={width:288,height:346,maskWidth:144,maskHeight:173,fps:15,id:'idle',frames:2,
    frameFiles:['frames/idle/000.png','frames/idle/001.png'],maskFile:'masks/idle.deflate'}
  return {frameWidth:288,frameHeight:346,maskWidth:144,maskHeight:173,fps:15,alphaThreshold:24,
    clips:[{...c,id:'alias'},c]}
}

test('map based on stored references, including an alias before its source',()=>{
  const {jobs,aliases}=planClips(fixture())
  assert.deepEqual(jobs.map(j=>j.clip.id),['idle'])
  assert.deepEqual(aliases,[{id:'alias',key:'idle',dir:'',frames:2}])
})

test('reject cross-pack aliases, ambiguous clips, path escapes and mismatched counts',()=>{
  for (const patch of [{frames:1},{frameFiles:['frames/idle/000.png','../escape.png']},
    {maskFile:'masks/../idle.deflate'},{fps:30},{id:'IDLE'},{height:312},{maskWidth:72}]) {
    const m=fixture()
    Object.assign(m.clips[0],patch)
    assert.throws(()=>planClips(m))
  }
  const m=fixture(), ex=fixture()
  m.clips.shift()
  ex.clips.pop()
  assert.throws(()=>planClips(m,ex))
  assert.throws(()=>planClips(m,m))
})

// Scalar single-axis rotation in radians, mock the relevant Three.js API.
class Value {
  constructor(x){this.x=x}
  clone(){return new Value(this.x)}
  copy(other){this.x=other.x}
  angleTo(other){return Math.abs(other.x-this.x)}
  slerp(other,t){this.x+=t*(other.x-this.x)}
}
const sha256='a'.repeat(64)
function rig() {
  const bones=['ribbon','spine','knot'].map(name=>({name,position:new Value(1),quaternion:new Value(.5)}))
  return {mesh:{skeleton:{bones},updateMatrixWorld(){}},bones,
    rest:bones.map(()=>({pos:new Value(0),quat:new Value(0)})),
    profile:{sha256,groups:[{names:['ribbon'],gain:.2,maxDegrees:3},{names:['knot'],gain:0,maxDegrees:0}]}}
}

test('damping is local, capped and restored even on a failed draw',()=>{
  const {mesh,bones,rest,profile}=rig()
  const draw=accessoryPass(mesh,rest,sha256,profile)
  const [r,s,k]=bones
  const before=JSON.stringify(bones)
  assert.throws(()=>draw(()=>{
    assert.ok(Math.abs(r.quaternion.x-Math.PI/60)<1e-10)
    assert.equal(r.position.x,0)
    assert.equal(s.position.x,1)
    assert.equal(s.quaternion.x,.5)
    assert.equal(k.quaternion.x,0)
    throw Error('capture')
  }),/capture/)
  assert.equal(JSON.stringify(bones),before)
  r.quaternion.x=.1
  assert.ok(Math.abs(draw(()=>r.quaternion.x)-.02)<1e-10)
  assert.equal(r.quaternion.x,.1)
})

test('unconfigured rigs pass through, bad profiles never touch the pose',()=>{
  const {mesh,bones,rest,profile}=rig()
  const before=JSON.stringify(bones)
  assert.equal(accessoryPass(mesh,rest,sha256)(()=>23),23)
  assert.throws(()=>accessoryPass(mesh,rest,'b'.repeat(64),profile))
  for(const patch of [{names:['absent']},{names:['knot']},{gain:-.1},{maxDegrees:NaN}]) {
    const bad=structuredClone(profile)
    Object.assign(bad.groups[0],patch)
    assert.throws(()=>accessoryPass(mesh,rest,sha256,bad))
  }
  assert.equal(JSON.stringify(bones),before)
})
