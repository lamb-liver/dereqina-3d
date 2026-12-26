import test from 'node:test'
import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { inspect, textureOK } from './inspect.mjs'

test('Windows separators, empty files and directory escape', t => {
  const dir = mkdtempSync(join(tmpdir(),'pmx-check-'))
  t.after(() => rmSync(dir,{recursive:true,force:true}))
  const root = join(dir,'模型')
  mkdirSync(join(root,'tex'),{recursive:true})
  writeFileSync(join(root,'tex','顏.png'),'x')
  writeFileSync(join(root,'empty'),'')
  writeFileSync(join(dir,'external.png'),'x')
  symlinkSync(dir,join(root,'outside'),'dir')
  assert.ok(textureOK(root,'tex\\顏.png'))
  for (const name of ['missing','empty','../模型/tex/顏.png','outside/external.png','C:\\temp\\x','/tmp'])
    assert.equal(textureOK(root,name),false)
})

function fixture() {
  const bones = []
  const add = (name, position=[0,0,0], extra={}) => bones.push({name,position,...extra})-1
  const head = add('頭')
  add('下半身')
  add('左横髪',[0,1,0],{parentIndex:head})
  for (const s of ['左','右']) {
    const hip = add(s+'足')
    const knee = add(s+'ひざ',undefined,{parentIndex:hip})
    const ankle = add(s+'足首',[0,1,0],{parentIndex:knee})
    add(s+'足ＩＫ',undefined,{ik:{effector:ankle,links:[{index:knee},{index:hip}]}})
    add(s+'つま先IK')
    add(s+'手首')
  }
  return {bones,textures:[],constraints:[],rigidBodies:[],
    materials:[{name:'鞋',faceCount:1},{name:'衣物',faceCount:1}],
    faces:[{indices:[0,1,2]},{indices:[1,2,3]}],
    vertices:[[1,-1,0],[-1,-2,0],[1,0,0],[1,-9,0]].map(position=>({position}))}
}

test('full-width IK names, hair roots and sole independent of clothing', () => {
  const report = inspect(fixture(),'.')
  assert.deepEqual(report.issues,[])
  assert.equal(report.sideHairRoots,1)
  assert.equal(report.sides.左.ankleAboveSole,2)
  assert.equal(report.sides.右.ankleAboveSole,3)
})

test('ambiguous bones, reversed IK chain and invalid physics references', () => {
  const m=fixture()
  m.bones.push({name:'左手首',position:[0,0,0]})
  m.bones.find(b=>b.name==='右足ＩＫ').ik.links.reverse()
  m.rigidBodies.push({boneIndex:-1},{boneIndex:1000})
  m.constraints.push({rigidBodyIndex1:0,rigidBodyIndex2:2})
  const report=inspect(m,'.')
  assert.equal(report.unbound,1)
  assert.equal(report.sides.右.chainOK,false)
  assert.equal(report.sides.左.wrist,null)
  assert.equal(report.issues.length,4)
})

test('do not serialize invalid coordinates as a successful measurement', () => {
  const m=fixture()
  m.vertices[1].position[1]=NaN
  assert.throws(()=>inspect(m,'.'),/座標/)
})

import { rigMeasurements, cameraOffset } from './rig.mjs'

test('leg, center and arm measurements stay independent of the size label', () => {
  const bones = fixture().bones
  bones.push({name:'センター',position:[0,12,0]})
  for (const side of ['左','右']) {
    bones.find(b => b.name === side+'足').position = [0,10,0]
    bones.find(b => b.name === side+'足首').position = [0,2,-0.1]
    bones.push({name:side+'ひじ',position:[3,4,0]})
  }
  const a = rigMeasurements(bones)
  assert.equal(a.legScale,1)
  assert.equal(a.sides.左.forearm,5)
  assert.equal(a.centerY,12)
  assert.equal(a.grooveY,null)
  for (const label of ['S','M','L',undefined]) {
    const input = {label,bones}
    assert.deepEqual(rigMeasurements(input.bones),a)
  }
  bones.find(b => b.name==='センター').position[1]=14
  assert.equal(rigMeasurements(bones).legScale,1)
  assert.equal(rigMeasurements(bones).centerY,14)
  assert.equal(cameraOffset(a.stanceZ,2.9,90),3)
  assert.equal(cameraOffset(a.stanceZ,2.9,-90),-3)
  assert.throws(()=>cameraOffset(null,2,90))
  bones.push({name:'左足首',position:[0,0,0]})
  assert.equal(rigMeasurements(bones).legScale,null)
})

import { contacts } from './trial.mjs'

test('support intervals end on lift-off, both directions use the same stride', () => {
  for (const [clip,sign] of [['walk',1],['rightwalk',-1]]) {
    const frames=[0,1,2,3,4].map(i=>({
      bounds:{左鞋:[0,0,0,i===2?95:100],右鞋:[0,0,0,90]},
      pts:{左足首:[sign*6*i,80]}
    }))
    const runs=contacts(clip,frames,3,100)
    assert.deepEqual(runs.map(r=>[r.first,r.last,r.ankleDriftPx]),[[0,1,0],[3,4,0]])
    assert.equal(contacts(clip,frames,4,100)[0].ankleDriftPx,2)
    assert.throws(()=>contacts(clip,frames,3,40))
  }
})
