// Offline bridge from B's local FIO-01 pose projections to C. No media emitted.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {inflateRawSync} from 'node:zlib';
import {createHash} from 'node:crypto';
import {validate} from './geometry.mjs';

const root = process.argv[2];
assert(root, 'Pass the local B measurement directory');
const read = (...parts) => readFileSync(join(root,...parts));
const json = (...parts) => JSON.parse(read(...parts));
const pack = 'lift-fio/ready/phoenix-fantasy';
const m = json(pack,'manifest.json');
const {frameWidth:width,frameHeight:height,fps} = m;
const pngSize = b => [b.readUInt32BE(16), b.readUInt32BE(20)];
const [w,h] = pngSize(read('bow-fix/frames/idle/0.png'));
assert.deepEqual([w,h,width,height,fps],[288,312,288,346,15]);
const pad = height-h;
const hash = createHash('sha256');
const extras = json(pack,'Extras/manifest.json');
const clip = id => m.clips.find(c => c.id===id) ?? extras.clips.find(c => c.id===id);
function load(folder,id) {
  const source = json(folder,id+'.json');
  const exact = json('bow-fix',folder,id+'.json');
  const c = clip(id);
  assert.equal(source.frames.length,c.frames);
  assert.equal(exact.frames.length,c.frames);
  assert.equal(c.fps,fps);
  for (const [i,f] of source.frames.entries()) {
    for(const key of ['pts','support','bounds']) {
      assert.deepEqual(f[key],exact.frames[i][key],id+' '+i+' '+key);
      hash.update(JSON.stringify(f[key]));
    }
    const frame = read(pack,extras.clips.includes(c)?'Extras':'',c.frameFiles[i]);
    assert.deepEqual(pngSize(frame),[width,height]);
    hash.update(frame);
  }
  return source;
}
const idle = load('study-gesture','idle');
const stand = idle.frames[0];
const floor = Math.max(stand.bounds.左鞋[3],stand.bounds.右鞋[3]);
const mid = (a,b) => (a+b)/2;
const foot = [mid(stand.pts.左足首[0],stand.pts.右足首[0]),floor+pad];
const click = [0,1].map(i=>Math.floor(mid(stand.pts.左目[i],stand.pts.右目[i]))+.5);
click[1]+=pad;
const mask = inflateRawSync(read(pack,clip('idle').maskFile));
assert.equal(mask.length,m.maskWidth*m.maskHeight*idle.frames.length);
const alpha = mask[Math.floor(click[1]*m.maskHeight/height)*m.maskWidth+Math.floor(click[0]*m.maskWidth/width)];
assert(alpha>=m.alphaThreshold);

const sit = load('fix-seat','sit').frames;
const perch = load('study-seat','perch').frames;
const rise = load('fix-seat','rise').frames;
const seat = [m.sitXFrac*width,(1-m.seatYFrac)*height];
const support = perch[0].support.slice(0,2);
function observation(pose,seq,idx,base) {
  assert(idx>=0,pose);
  const [a,b,y] = seq[idx].support;
  return {pose,frame:base+idx,point:[mid(a,b),y+pad]};
}
const sitting = [
  observation('before',sit,0,0),
  observation('touch',sit,sit.findIndex(f=>f.support[2]+pad>=seat[1]),0),
  observation('settled',perch,0,sit.length),
  observation('rise',rise,rise.findIndex(f=>f.support[2]+pad<seat[1]-1),sit.length+perch.length)
];

// Same positive 30 Hz authoring curve as B's tools/character-export/trial.mjs.
// Independently compare with the projected ankle velocity during cruise below.
const step = .19*idle.rigScale*h/idle.frame;
function travel(phase,i) {
  const t = 2*i;
  if(phase==='start') {
    const u = Math.max(0,t-14);
    return (u<=16 ? u*u/32 : u-8)*step;
  }
  if(phase==='stop') {
    const u = Math.min(20,t);
    return (u-u*u/40)*step;
  }
  return t*step;
}
const bodyFrames = [stand];
function gait(prefix) {
  const out = {contacts:[]};
  for(const phase of ['start','walk','stop']) {
    const src = load(phase==='walk'?'fix-cruise':'fix-walk',prefix+phase);
    assert.equal(src.frame,idle.frame);
    assert.equal(src.rigScale,idle.rigScale);
    const fs = src.frames;
    if(phase!=='walk') out[phase+'Heading'] = fs.map(f=>f.contact.heading);
    bodyFrames.push(...fs);
    out[phase] = Array.from({length:fs.length+1},(_,i)=>travel(phase,i));
    const starts = new Set([0]);
    const slopes = [];
    for(const [side,foot] of [['左','left'],['右','right']]) {
      let points = [];
      for(let i=0;i<=fs.length;i++) {
        const f = fs[i];
        const y = f?.bounds[side+'鞋'][3];
        if(f && Math.abs(y-floor)<=1) {
          points.push([f.pts[side+'足首D'][0],y+pad]);
        } else if(points.length) {
          const first = i-points.length;
          if(points.length>=2) {
            out.contacts.push({phase,foot,first,points});
            starts.add(first);
            for(let j=1;j<points.length;j++)
              slopes.push((points[j][0]-points[j-1][0])*(prefix ? -1 : 1));
          }
          points = [];
        }
      }
    }
    if(phase==='walk') {
      out.steps = [...starts].sort((a,b)=>a-b).concat(fs.length);
      out.measuredCycle = slopes.sort((a,b)=>a-b)[Math.floor(slopes.length/2)]*fs.length;
    }
  }
  return out;
}
const left = gait(''), right = gait('right');
const materials = bodyFrames.flatMap(f=>Object.entries(f.bounds)
  .filter(([name])=>!['前发','后发'].includes(name)).map(([,v])=>v));
const body = [Math.min(...materials.map(v=>v[0])),Math.max(...materials.map(v=>v[2]))];
const sample = validate({sample:'FIO-01',revision:'lift-fio-'+hash.digest('hex').slice(0,12),
  width,height,fps,ratio:156/140,top:stand.bounds.后发[1]+pad,body,foot,seat,support,click,
  alpha,sitting,left,right});
const rounded = (k,v)=>typeof v==='number' && k!=='ratio' ? +v.toFixed(9) : v;
console.log(JSON.stringify(sample,rounded,2).replace(/\[\s*[-.\d]+(?:,\s*[-.\d]+)*\s*\]/g,a=>a.replace(/\s/g,'')));
