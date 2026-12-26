import test from 'node:test';
import assert from 'node:assert/strict';
import {synthetic,displays,pads} from './fixtures.mjs';
import {layout,padded,turn,perch,place,mirror,mirrorIndex,snapOrigin,inspectPanel,validate} from './geometry.mjs';
import {run} from './run.mjs';

const close=(a,b)=>assert(Math.abs(a-b)<1e-8,a+' != '+b);
const base=synthetic();
const right=layout(base,'right',false);

test('matrix, input immutability and independent reference values',()=>{
  const original=structuredClone(base);
  for(const ratio of [1,156/140,167/140]) {
    const rows=[...run(ratio===1?base:synthetic(ratio))];
    assert.equal(rows.length,180);
    for(const row of rows) {
      assert(row.pass,JSON.stringify(row.worst));
      const factor=ratio*row.input.zoom;
      const value=name=>row.checks.find(c=>c.metric===name).actual;
      close(value('height'),130*factor);
      close(value('speed'),50.6*factor);
      close(value('step0'),30.36*factor);
      close(value('step1'),30.36*factor);
      close(value('start'),10.5*factor);
    }
  }
  assert.deepEqual(base,original);
});

test('legacy width, unchanged fallback and matched-height error',()=>{
  assert.deepEqual(layout(null,'right',false,{oldWidth:288}),{legacy:true,width:288,speed:101.2});
  for(const row of run(base)) {
    if(row.input.zoom!==1) continue;
    const i=[288,400,512].indexOf(row.input.canvas[0]);
    close(row.old.fixedHeight,[130,93.6,73.125][i]);
    close(row.old.fixedSpeed,50.6);
    close(row.old.extraPerCycle,[0,23.613333333333,47.226666666667][i]);
  }
});

test('labels do not affect any result',()=>{
  const ref=[...run(base)];
  for(const size of ['S','M','L','other']) assert.deepEqual([...run({...base,size})],ref);
  assert.deepEqual(layout({...base,sample:'other'},'right',false),right);
});

test('turn from either side, mirrored pixel and asymmetric margin',()=>{
  assert.equal(mirrorIndex(288,103),184);
  assert.equal(mirror(288,103.5),184.5);
  for(const pad of pads) {
    const m=padded(base,...pad);
    for(const [d,f,start,end] of [
      ['right',false,1232,1242.5],['left',false,43,32.5],
      ['right',true,48,37.5],['left',true,1237,1247.5]
    ]) {
      const g=layout(m,d,f);
      const t=turn(g,[0,1280]);
      close(t.begin,start);
      close(t.end,end);
      close(t.trace.at(-1),end);
      const click=place(g.foot,[400,360],g.click);
      close(click[0],f?416.75:383.25);
      close(click[1],256.75);
    }
  }
});

test('narrow display shrinks all distances together and rejects impossible motion',()=>{
  const g=layout(padded(base,112,112),'right',false,{limit:160});
  close(g.width,160);
  close(g.bodyHeight,81.25);
  close(g.speed,31.625);
  close(g.stop.at(-1),6.5625);
  close(g.click[0]-g.foot[0],-10.46875);
  close(perch(g,400,[400,410]).minimum,9.375);
  assert.equal(turn(g,[0,50]).fits,false);
  assert.throws(()=>turn(g,[0,42]),/body does not fit/);
});

test('contact requires visible support, even with a wing or transparent overlap',()=>{
  const g=layout(padded(base,0,112),'right',false);
  const centre=400;
  const x=centre-g.seat[0];
  for(const part of [[150,165],[180,195]]) {
    const ledge=part.map(v=>x+v);
    assert(ledge[0]>centre+15 && ledge[1]<=x+g.width);
    assert.equal(perch(g,centre,ledge).ok,false);
  }
  for(const line of [[385,400],[400,415],[390,410]]) assert(perch(g,centre,line).ok);
  assert(!perch(g,centre,[380,420],[[392,394],[406,408]]).ok);
  assert(perch(g,centre,[380,420],[[380,390],[405,420]]).ok);
  assert(!perch(g,centre,[380,420],[[380,390],[404.99,420]]).ok);
  const skew={...base,support:[102,162]};
  for(const flip of [false,true]) {
    const a=layout(skew,'left',flip);
    assert.equal(perch(a,centre,[380,400]).ok,!flip);
    assert.equal(perch(a,centre,[400,420]).ok,flip);
  }
});

test('same seat across the west seam, 1x and 2x with either y convention',()=>{
  for(const pad of pads) for(const flip of [true,false]) {
    const g=layout(padded(base,...pad),'left',flip);
    for(const x of [-.25,0,.25]) {
      const target=[x,300.25];
      const points=displays.map(d=>snapOrigin(g.seat,target,d).actual);
      for(const p of points) for(const i of [0,1]) {
        assert(Math.abs(p[i]-target[i])<=.5);
        assert(Math.abs(p[i]-points[0][i])<=1);
      }
    }
  }
});

test('whole-panel clamping would shift the body even if controls fit',()=>{
  for(const [pad,expected] of [[[0,0],-38],[[0,112],-94],[[112,0],-38]]) {
    const g=layout(padded(base,...pad),'right',false);
    const area=[0,1280], end=turn(g,area).end;
    const a=inspectPanel(g,end,area,g.body,[g.body[1],g.body[1]+12]);
    close(a.clampShift,expected);
    assert(a.reachable && a.clipped);
    const b=inspectPanel(g,end,area,[g.width-10,g.width],g.body);
    assert(!b.reachable && !b.clipped);
  }
});

test('injected 4 px drift identifies walk frame 12 and fails both mirrors',()=>{
  const bad=synthetic();
  bad.right.contacts[2].points[3][0]+=4;
  const failures=[...run(bad)].filter(row=>!row.pass);
  assert.equal(failures.length,90);
  for(const row of failures) {
    assert.equal(row.worst.metric,'walk-right-9');
    assert.equal(row.worst.frame,12);
    close(row.worst.actual,2*row.input.zoom);
  }
});

test('seat contact error is signed and tied to its observed frame',()=>{
  const bad=synthetic();
  bad.sitting[2].point[1]+=8;
  const row=run(bad).next().value;
  assert(!row.pass);
  assert.equal(row.worst.metric,'settledY');
  assert.equal(row.worst.frame,10);
  assert(row.observations[2].delta[1]>0);
});

test('incomplete measurement is never reported as a successful sample',()=>{
  for(const change of [
    m=>delete m.revision,m=>m.ratio=0,m=>m.top='pending',m=>m.left.stop=[0],
    m=>m.right.contacts.pop(),m=>m.left.steps=[0,19],m=>m.left.contacts[0].first=1
  ]) {
    const m=synthetic();
    change(m);
    assert.throws(()=>validate(m));
  }
});
