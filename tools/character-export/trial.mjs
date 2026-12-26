// Aggregate point samples from the local 288 x 312, 15 fps renderer.
// Coordinates use the top-left origin; travel is positive in the direction of motion.
import {readFileSync, statSync} from 'node:fs'
import {join} from 'node:path'
import {pathToFileURL} from 'node:url'

const range = values => [Math.min(...values),Math.max(...values)]
const spread = values => Math.max(...values)-Math.min(...values)
const rounded = (_,v) => {
  if (typeof v !== 'number') return v
  if (!Number.isFinite(v)) throw Error('Missing or non-finite measurement')
  return Math.round(v*10000)/10000
}

// Reference travel in units of one 30 Hz step, from shared/physics.hpp.
function travel(clip, i) {
  const frame = 2*i
  if (clip==='start') {
    const t = Math.max(0,frame-14)
    return t<=16 ? t*t/32 : t-8
  }
  if (clip==='stop') {
    const t = Math.min(20,frame)
    return t-t*t/40
  }
  return frame
}

export function contacts(clip, frames, stepPx, floorY, tolerance=1) {
  const sign = clip.startsWith('right') ? 1 : -1
  const phase = clip.replace(/^right/,'')
  const runs=[]
  for (const side of ['左','右']) {
    let x=[]
    for (let i=0;i<=frames.length;i++) {
      const f=frames[i]
      if (f && Math.abs(f.bounds[side+'鞋'][3]-floorY)<=tolerance) {
        x.push(f.pts[side+'足首'][0]+sign*stepPx*travel(phase,i))
      } else if (x.length) {
        runs.push({side,first:i-x.length,last:i-1,ankleDriftPx:spread(x)})
        x=[]
      }
    }
  }
  if (!runs.some(r=>r.last>r.first)) throw Error('No measurable support interval')
  return runs
}

export function summarize(dir) {
  const load = id => JSON.parse(readFileSync(join(dir,id+'.json'),'utf8'))
  const idle=load('idle')
  const anchor=idle.frames[0]
  const floorY=Math.max(...['左','右'].map(s=>anchor.bounds[s+'鞋'][3]))
  const stepPx=0.19*idle.rigScale*312/idle.frame
  const clips={}
  for (const id of ['idle','start','walk','stop','rightstart','rightwalk','rightstop','sit','perch','rise','twirl']) {
    const data=load(id)
    const {frames}=data
    if (data.id!==id || !frames.length || data.frame!==idle.frame || data.rigScale!==idle.rigScale)
      throw Error('Inconsistent trial '+id)
    const info=clips[id]={frames:frames.length,yaw:data.angle,seconds:frames.length/15,
      pngBytes:frames.reduce((n,_,i)=>n+statSync(join(dir,id,i+'.png')).size,0),renderSeconds:data.seconds}
    if (/start|walk|stop/.test(id)) {
      info.travelPx=stepPx*travel(id.replace(/^right/,''),frames.length)
      info.contacts=contacts(id,frames,stepPx,floorY)
      info.defaultSpeedContacts=contacts(id,frames,50.6*2/30,floorY)
      info.groundDeltaPx=range(frames.map(f=>Math.max(f.bounds.左鞋[3],f.bounds.右鞋[3])-floorY))
    }
    if (['sit','perch','rise'].includes(id)) {
      info.seatY=data.seat
      info.supportDeltaPx=frames.map(f=>f.support[2]-data.seat)
      if(id==='perch')info.supportFrame0=frames[0].support
    }
    if (id==='twirl') {
      info.crossings=frames.flatMap((f,i)=>f.contact.cross.some(Boolean)?[i]:[])
      const near=frames.slice(15,33).map(f=>f.contact.nearest)
      if(near.length!==18 || !near.every(Number.isFinite))throw Error('Missing finger measurements')
      info.nearestVertexDistanceModelUnits=range(near)
    }
  }
  return {width:288,height:312,fps:15,stepPx,floorY,
    ankleCenterX:(anchor.pts.左足首[0]+anchor.pts.右足首[0])/2,clips}
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href)
  console.log(JSON.stringify(summarize(process.argv[2]),rounded,2))
