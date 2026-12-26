import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {synthetic,pads,displays} from './fixtures.mjs';
import {validate,padded,layout,place,turn,perch,contacts,nativeRoundTrip,legacySpeed,snapOrigin} from './geometry.mjs';

export function* run(raw) {
  const m=validate(raw);
  const source={sample:m.sample,revision:m.revision,ratio:m.ratio};
  for(const direction of ['left','right']) for(const flip of [false,true])
  for(const zoom of [.75,1,1.5]) for(const display of displays) {
    const ref=layout(m,direction,flip,{zoom});
    const expectedTurn=turn(ref,display.area);
    for(const [left,right] of pads) {
      const model=padded(m,left,right);
      const g=layout(model,direction,flip,{zoom});
      const input={...source,canvas:[model.width,model.height],left,right,direction,flip,zoom,display:display.id};
      const check=(metric,expected,actual,frame=null,tolerance=1)=>{
        const error=typeof actual==='boolean'?Number(expected!==actual):Math.abs(actual-expected);
        return {metric,expected,actual,error,frame,tolerance,pass:error<=tolerance};
      };
      const anchor=[display.area[0]+400,360];
      const project=(v,key)=>place(v.foot,anchor,v[key]);
      const edge=turn(g,display.area);
      const checks=[
        check('height',ref.bodyHeight,g.bodyHeight,0),
        check('advance',ref.distance,g.distance,0),
        check('speed',ref.speed,g.speed,null,1e-8),
        check('start',ref.start.at(-1),g.start.at(-1),g.start.length-2),
        check('braking',expectedTurn.begin,edge.begin,0),
        check('stopped',expectedTurn.end,edge.trace.at(-1),g.stop.length-2),
        check('room',true,edge.fits,null,0)
      ];
      const seated=snapOrigin(g.seat,anchor,display);
      const observations=g.sitting.map(({pose,frame,point})=>{
        const actual=point.map((v,i)=>v+seated.origin.logical[i]);
        const delta=actual.map((v,i)=>v-anchor[i]);
        if(pose==='touch'||pose==='settled')
          for(const i of [0,1]) checks.push(check(pose+'XY'[i],anchor[i],actual[i],frame));
        return {pose,frame,actual,delta};
      });
      const stopped=snapOrigin(g.foot,[edge.trace.at(-1),anchor[1]],display);
      checks.push(check('stoppedNativeX',expectedTurn.end,stopped.actual[0],g.stop.length-2));
      for(const i of [0,1]) checks.push(check('seated'+'XY'[i],anchor[i],seated.actual[i],0));
      g.steps.forEach((v,i)=>checks.push(check('step'+i,ref.steps[i],v,m[direction].steps[i+1]-1)));
      for(const key of ['foot','seat','click']) {
        const p=project(g,key), q=project(ref,key);
        const out=nativeRoundTrip(p,display);
        for(const i of [0,1]) checks.push(check(key+'XY'[i],q[i],out.logical[i],0));
      }
      const centre=anchor[0], span=g.support[1]-g.support[0];
      const ledge=[centre-span,centre+span], small=span/100;
      const longSide=g.seat[0]-g.support[0] >= span/2-1e-9 ? -1 : 1;
      const segment=(side,len)=>[centre,centre+side*len].sort((a,b)=>a-b);
      for(const side of [-1,1]) {
        const room=side<0?ref.seat[0]-ref.support[0]:ref.support[1]-ref.seat[0];
        checks.push(check('corner'+side,room+1e-9>=span/2,
          perch(g,centre,segment(side,span)).ok,0,0));
      }
      const narrow=segment(longSide,span/2);
      const short=segment(longSide,span/2-small);
      const cover=[[centre-span,centre-span/4],[centre+span/4-small,centre+span]];
      const cases=[
        ['exact',true,narrow,[]],['short',false,short,[]],
        ['covered',false,ledge,cover],['blockedCentre',false,ledge,[[centre-small,centre+small]]],
        ['outside',false,[centre+small,centre+span],[]],
        ['distant',false,[centre+span,centre+span*2],[]]
      ];
      for(const [key,ok,line,blocks] of cases)
        checks.push(check(key,ok,perch(g,centre,line,blocks).ok,0,0));
      const contact=contacts(model,direction,flip,g);
      for(const c of contact) checks.push(check(c.phase+'-'+c.foot+'-'+c.first,0,c.error,c.frame));
      const legacyWidth=144*zoom;
      const old={fixedHeight:(model.foot[1]-model.top)*legacyWidth/model.width,
        fixedSpeed:legacySpeed(legacyWidth),matchedHeightSpeed:g.oldSpeed,
        extraPerCycle:(g.oldSpeed-g.speed)*g.period};
      const worst=checks.reduce((a,b)=>a.pass!==b.pass ? (a.pass?b:a) : a.error>=b.error?a:b);
      yield {input,old,windowPt:g.width,scale:g.scale,seconds:g.period,contact,seated,observations,stopped,
        stopTrace:edge.trace,clickNative:nativeRoundTrip(project(g,'click'),display).native,
        checks,worst,pass:checks.every(c=>c.pass)};
    }
  }
}

if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  const args=process.argv.slice(2);
  const detail=args.includes('--jsonl');
  const files=args.filter(x=>x!=='--jsonl');
  const inputs=files.length ? files.map(file=>JSON.parse(readFileSync(file,'utf8').replace(/^\uFEFF/,'')))
    : [1,156/140,167/140].map(synthetic);
  let total=0,failed=0,checks=0,maxError=0;
  for(const data of inputs) for(const row of run(data)) {
    total++;
    checks+=row.checks.length;
    maxError=Math.max(maxError,...row.checks.map(c=>c.error));
    if(!row.pass) failed++;
    if(detail || !row.pass) console.log(JSON.stringify(row));
  }
  console.error(JSON.stringify({total,checks,failed,maxError}));
  if(failed) process.exitCode=1;
}
