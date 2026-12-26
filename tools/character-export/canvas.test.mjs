import {test} from 'node:test'
import assert from 'node:assert/strict'
import {planHeadroom, padMetadata} from './canvas.mjs'

function fixture(w=288,h=312) {
  const clips=['idle','stretch','sit'].map(id=>({id,width:w,height:h,maskWidth:w/2,maskHeight:h/2}))
  const manifest={frameWidth:w,frameHeight:h,maskWidth:w/2,maskHeight:h/2,clips,
    footYFrac:10/h,seatYFrac:101/h,sitXFrac:.42}
  const character={zones:[{name:'head',minX:.3,maxX:.7,standMinY:.78,standMaxY:1,seatMinY:.59,seatMaxY:1}]}
  return {manifest,character}
}
test('enough headroom leaves metadata unchanged',()=>{
  const src=fixture()
  assert.deepEqual(padMetadata(src.manifest,src.character,planHeadroom(288,312,[12,13,8])),src)
})
test('one fixed top extension preserves all bottom anchors, hit zones and native scale',()=>{
  for(const [w,h] of [[288,312],[400,312],[320,406]]) {
    const p=planHeadroom(w,h,[14,10,-25.2,20],10)
    assert.equal(p.added,36)
    const src=fixture(w,h), {manifest:m,character:c}=padMetadata(src.manifest,src.character,p)
    assert.equal(m.sitXFrac,.42)
    assert.equal(m.frameWidth,w)
    for(const clip of m.clips) {
      assert.equal(clip.height,h+36)
      assert.equal(clip.maskHeight*2,clip.height)
      assert.equal(clip.width,w)
    }
    for(const k of ['seatYFrac','footYFrac'])
      assert.ok(Math.abs(m[k]*m.frameHeight-src.manifest[k]*h)<1e-9)
    for(const k of ['standMinY','standMaxY','seatMinY','seatMaxY'])
      assert.ok(Math.abs(c.zones[0][k]*m.frameHeight-src.character.zones[0][k]*h)<1e-9)
    assert.equal(c.zones[0].minX,.3)
    assert.deepEqual(src,fixture(w,h))
  }
})
test('fail closed for incompatible mask, empty or oversized capture',()=>{
  for(const ts of [[],[NaN],[Infinity],[-2000]])assert.throws(()=>planHeadroom(288,312,ts))
  assert.throws(()=>planHeadroom(288,311,[10]))
  const f=fixture()
  f.manifest.clips[1].maskHeight=15
  assert.throws(()=>padMetadata(f.manifest,f.character,planHeadroom(288,312,[0])))
})
