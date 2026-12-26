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
