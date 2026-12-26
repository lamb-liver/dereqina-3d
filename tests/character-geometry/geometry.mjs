import assert from 'node:assert/strict';

export const fps = 15;
const finite = x => Number.isFinite(x);
const positive = x => finite(x) && x > 0;
const interval = a => Array.isArray(a) && a.length === 2 && a.every(finite) && a[0] < a[1];
const pair = a => Array.isArray(a) && a.length === 2 && a.every(finite);
export const legacySpeed = width => 50.6 * width / 144;

export function validate(m) {
  assert(m.sample && m.revision, 'sample and revision required');
  assert(Number.isInteger(m.width) && Number.isInteger(m.height) && m.width > 0 && m.height > 0, 'canvas');
  assert(m.fps === fps && positive(m.ratio), '15 fps and a single positive height ratio required');
  for (const key of ['body', 'support']) {
    const a = m[key];
    assert(interval(a) && a[0] >= 0 && a[1] <= m.width, key);
  }
  for (const key of ['foot', 'seat', 'click']) {
    const p = m[key];
    assert(pair(p) && p[0] >= 0 && p[0] <= m.width && p[1] >= 0 && p[1] <= m.height, key);
  }
  assert(finite(m.top) && m.top >= 0 && m.top < m.foot[1], 'standing top');
  assert(m.body[0] < m.foot[0] && m.foot[0] < m.body[1], 'foot outside body');
  assert(m.support[0] < m.seat[0] && m.seat[0] < m.support[1], 'seat outside support');
  assert(Array.isArray(m.sitting) && m.sitting.length===4 &&
    ['before','touch','settled','rise'].every((pose,i)=>{
      const s=m.sitting[i];
      return s.pose===pose && Number.isInteger(s.frame) && s.frame>=0 &&
        (!i || s.frame>m.sitting[i-1].frame) && pair(s.point) &&
        s.point[0]>=0 && s.point[0]<=m.width && s.point[1]>=0 && s.point[1]<=m.height;
    }), 'sitting observations');
  for (const d of ['left', 'right']) {
    const gait = m[d];
    for (const phase of ['start','walk','stop']) {
      const a = gait?.[phase];
      assert(Array.isArray(a) && a.length >= 2 && a[0] === 0 && a.every(finite)
        && a.every((x,i) => !i || x >= a[i-1]) && a.at(-1)>0, d+' '+phase+' displacement');
    }
    assert(Array.isArray(gait.contacts) && ['start','walk','stop'].every(
      phase=>gait.contacts.some(c=>c.phase===phase)), d+' contacts');
    const steps=gait.steps;
    assert(Array.isArray(steps) && steps.length>=2 && steps[0]===0 &&
      steps.at(-1)===gait.walk.length-1 &&
      steps.every((v,i)=>Number.isInteger(v) && (!i || v>steps[i-1])),d+' step boundaries');
    for (const c of gait.contacts) {
      const track = gait[c.phase];
      assert(['start','walk','stop'].includes(c.phase) && ['left','right'].includes(c.foot), 'contact identity');
      assert(Number.isInteger(c.first) && c.first >= 0 && Array.isArray(c.points) && c.points.length >= 2
        && c.first+c.points.length <= track.length-1, 'contact frame range');
      assert(c.points.every(p => pair(p) && p[0]>=0 && p[0]<=m.width && p[1]>=0 && p[1]<=m.height), 'contact point');
    }
  }
  return m;
}

// All point coordinates describe continuous boundaries. Pixel i has centre i+0.5.
export const mirror = (width, x) => width-x;
export const mirrorIndex = (width, i) => width-1-i;
export function padded(input, left, right) {
  assert([left,right].every(x => Number.isInteger(x) && x>=0));
  const m = structuredClone(input);
  m.width += left + right;
  for(const s of m.sitting) s.point[0]+=left;
  for (const k of ['foot','seat','click']) m[k][0] += left;
  for (const k of ['body','support']) m[k] = m[k].map(x=>x+left);
  for (const d of ['left','right']) for (const c of m[d].contacts)
    for (const p of c.points) p[0] += left;
  return m;
}

export function layout(m, direction, flip, {basePt=130, zoom=1, limit=Infinity, oldWidth=144}={}) {
  assert([basePt,zoom,oldWidth].every(positive) && (limit===Infinity || positive(limit)), 'scale');
  if (m == null) return {width:oldWidth, speed:legacySpeed(oldWidth), legacy:true};
  validate(m);
  assert(['left','right'].includes(direction));
  const height = m.foot[1]-m.top;
  const scale = Math.min(basePt*m.ratio*zoom/height, limit/m.width);
  const gait = m[direction];
  const sign = (direction==='left' ? -1 : 1)*(flip ? -1 : 1);
  const x = v => (flip ? mirror(m.width,v) : v)*scale;
  const range = a => a.map(x).sort((a,b)=>a-b);
  const point = p => [x(p[0]),p[1]*scale];
  const foot = point(m.foot), seat = point(m.seat);
  const period = (gait.walk.length-1)/fps;
  const distance = gait.walk.at(-1)*scale;
  return {scale, sign, width:m.width*scale, height:m.height*scale, bodyHeight:height*scale,
    body:range(m.body), support:range(m.support), foot, seat, click:point(m.click),
    sitting:m.sitting.map(s=>({...s,point:point(s.point)})),
    period, distance, speed:distance/period,
    steps:gait.steps.slice(1).map((end,i)=>(gait.walk[end]-gait.walk[gait.steps[i]])*scale),
    start:gait.start.map(v=>v*scale),
    stop:gait.stop.map(v=>v*scale), oldSpeed:legacySpeed(m.width*scale)};
}

export function place(anchor, target, point) {
  return point.map((v,i)=>target[i]+v-anchor[i]);
}

export function turn(g, area) {
  assert(interval(area) && g.body[1]-g.body[0]<=area[1]-area[0], 'body does not fit');
  const i = g.sign>0 ? 1 : 0;
  const end = area[i]-(g.body[i]-g.foot[0]);
  const begin = end-g.sign*g.stop.at(-1);
  const from = begin-g.sign*g.start.at(-1);
  // A short work area may require a shorter motion. Never force a full step through an edge.
  const fits = from+g.body[0]-g.foot[0]>=area[0] && from+g.body[1]-g.foot[0]<=area[1];
  return {begin,end,fits, trace:g.stop.map(d=>begin+g.sign*d)};
}

// Use the contiguous visible segment containing the centre. Never bridge a covered gap.
export function perch(g, centre, ledge, covers=[]) {
  assert(finite(centre) && interval(ledge) && covers.every(interval), 'ledge');
  let [lo,hi] = ledge;
  const [l,r] = g.support.map(v=>centre+v-g.seat[0]);
  const minimum=(r-l)/2;
  for(const [a,b] of covers) {
    if(a<=centre && centre<=b) return {ok:false,overlap:0,minimum};
    if(b<centre) lo=Math.max(lo,b);
    if(a>centre) hi=Math.min(hi,a);
  }
  const overlap=Math.max(0,Math.min(r,hi)-Math.max(l,lo));
  return {ok:lo<=centre && centre<=hi && overlap+1e-9>=minimum,overlap,minimum};
}

export function contacts(m,direction,flip,g) {
  const gait=m[direction];
  return gait.contacts.map(({phase,first,foot,points})=>{
    const offset=gait[phase];
    const deltas=points.map(([x,y],i)=>{
      const local=(flip?-1:1)*(x-points[0][0]);
      // Cruise at the candidate constant speed, retaining measured start/stop profiles.
      const travel=phase==='walk' ? i*offset.at(-1)/(offset.length-1) : offset[first+i]-offset[first];
      const dx=(local+g.sign*travel)*g.scale;
      const dy=(y-m.foot[1])*g.scale;
      return {frame:first+i,dx,dy,error:Math.hypot(dx,dy)};
    });
    const worst=deltas.reduce((a,b)=>a.error>=b.error?a:b);
    return {phase,foot,first,last:first+points.length-1,...worst};
  });
}

// Explicit per-display origins avoid multiplying a global coordinate by the wrong DPI.
export function nativeRoundTrip(p,display) {
  const axis=[display.dpi,display.dpi*display.ySign];
  const native=p.map((v,i)=>Math.round((v-display.origin[i])*axis[i]+display.native[i]));
  return {native,logical:native.map((v,i)=>(v-display.native[i])/axis[i]+display.origin[i])};
}

export function snapOrigin(anchor,target,display) {
  const origin=nativeRoundTrip(target.map((v,i)=>v-anchor[i]),display);
  return {origin,actual:anchor.map((v,i)=>v+origin.logical[i])};
}

// Diagnostics only. A platform clamp must never feed back into turn().
export function inspectPanel(g,footX,area,control,accessory) {
  const x=footX-g.foot[0];
  const clamped=Math.max(area[0],Math.min(x,area[1]-g.width));
  return {x,clampShift:clamped-x,
    reachable:x+control[0]>=area[0] && x+control[1]<=area[1],
    clipped:x+accessory[0]<area[0] || x+accessory[1]>area[1]};
}
