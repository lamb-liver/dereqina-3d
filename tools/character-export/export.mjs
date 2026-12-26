// Offline pack assembly from trusted, pre-reviewed metadata + numbered captures.
// No model, renderer, account data or app installation is needed.
import {execFileSync} from 'node:child_process'
import {existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, statSync, writeFileSync} from 'node:fs'
import {dirname, join, resolve} from 'node:path'
import {fileURLToPath, pathToFileURL} from 'node:url'
import {deflateRawSync, inflateRawSync} from 'node:zlib'

export function planClips(main, extras) {
  const jobs = new Map(), ids = new Set(), aliases = []
  const {frameWidth:w,frameHeight:h} = main
  const dimension = n => Number.isInteger(n) && n>=2 && n<=2048 && !(n%2)
  if (!dimension(w) || !dimension(h)) throw Error('invalid frame dimensions')
  for (const [dir,m] of [['',main],['Extras',extras]]) {
    if (m === undefined) continue
    if (m.frameWidth!==w || m.frameHeight!==h || m.maskWidth!==w/2 || m.maskHeight!==h/2 ||
        m.fps!==15 || m.alphaThreshold!==24 || !Array.isArray(m.clips) || !m.clips.length)
      throw Error('unexpected canvas or timing')
    for (const c of m.clips) {
      const {id,frames,frameFiles,maskFile} = c
      if (typeof id!=='string' || !/^[a-zA-Z0-9_-]+$/.test(id) || ids.has(id.toLowerCase()))
        throw Error('invalid or duplicate clip ID')
      ids.add(id.toLowerCase())
      if (!Number.isInteger(frames) || frames<1 || frames>600 || c.fps!==15 ||
          c.width!==w || c.height!==h || c.maskWidth!==w/2 || c.maskHeight!==h/2 ||
          !Array.isArray(frameFiles) || frameFiles.length!==frames) throw Error('invalid clip '+id)
      const key = /^masks\/([a-zA-Z0-9_-]+)\.deflate$/.exec(maskFile)?.[1]
      if (!key || frameFiles.some((file,i)=>file!=='frames/'+key+'/'+String(i).padStart(3,'0')+'.png'))
        throw Error('unexpected asset paths for '+id)
      if (id===key) jobs.set(id,{dir,clip:c})
      else aliases.push({id,key,dir,frames})
    }
  }
  for (const {key,dir,frames} of aliases) {
    const original=jobs.get(key)
    if (!original || original.dir!==dir || original.clip.frames!==frames) throw Error('invalid alias for '+key)
  }
  return {jobs:[...jobs.values()],aliases}
}

function assemble(template, output, roots) {
  const files = new Map()
  for (const file of ['character.json','manifest.json','Extras/manifest.json','dialogue.json']) {
    const p=join(template,file)
    if (existsSync(p)) files.set(file,readFileSync(p))
  }
  const load = f => JSON.parse(files.get(f))
  load('character.json')
  if (files.has('dialogue.json')) load('dialogue.json')
  const {jobs,aliases}=planClips(load('manifest.json'), files.has('Extras/manifest.json') ? load('Extras/manifest.json') : undefined)
  if (existsSync(output)) throw Error('destination must be new')
  const tmp=mkdtempSync(join(dirname(output),'.export-'))
  const pack=join(tmp,'pack'), report={aliases,clips:Object.create(null)}
  try {
    for (const [name,data] of files) {
      const path=join(pack,name)
      mkdirSync(dirname(path),{recursive:true})
      writeFileSync(path,data,{flag:'wx'})
    }
    for (const tool of ['prepare','masks']) {
      const src=fileURLToPath(new URL(tool+'.swift',import.meta.url))
      execFileSync('swiftc',['-O',src,'-o',join(tmp,tool)])
    }
    for (const {dir,clip:c} of jobs) {
      const {id,width,height,frames}=c
      const candidates=roots.map(r=>join(r,id)).filter(p=>existsSync(join(p,'0.png')))
      if (candidates.length!==1) throw Error('need exactly one source for '+id)
      const names=new Set(readdirSync(candidates[0]).filter(n=>n.endsWith('.png')))
      for (let i=0;i<frames;i++) if (!names.has(i+'.png')) throw Error('missing frame '+id+'/'+i)
      if (names.size!==frames) throw Error('extra PNG in '+id)
      const work=mkdtempSync(join(tmp,'frames-')), raw=join(work,'raw')
      execFileSync(join(tmp,'prepare'),[width,height,frames,candidates[0],work].map(String))
      const qa=JSON.parse(execFileSync(join(tmp,'masks'),[work,String(frames),raw]))
      if (qa.edgeFrames.length || qa.isolatedPixelFrames.length) throw Error(id+': '+JSON.stringify(qa))
      const mask=readFileSync(raw), deflated=deflateRawSync(mask)
      if (mask.length!==frames*c.maskWidth*c.maskHeight || !inflateRawSync(deflated).equals(mask))
        throw Error('invalid mask '+id)
      const dest=join(pack,dir)
      mkdirSync(join(dest,'masks'),{recursive:true})
      writeFileSync(join(dest,c.maskFile),deflated,{flag:'wx'})
      mkdirSync(join(dest,'frames',id),{recursive:true})
      let pngBytes=0
      for (const [i,name] of c.frameFiles.entries()) {
        const path=join(dest,name)
        renameSync(join(work,i+'.png'),path)
        pngBytes+=statSync(path).size
      }
      report.clips[id]={frames,width,height,fps:c.fps,loop:c.loop,pngBytes,maskBytes:deflated.length,...qa}
    }
    // Only remove our own staging directory on failure. Never replace an existing pack.
    mkdirSync(output)
    renameSync(pack,output)
    return report
  } finally {
    rmSync(tmp,{recursive:true,force:true})
  }
}

if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  const args=process.argv.slice(2).map(s=>resolve(s))
  if (args.length<3) throw Error('usage: node export.mjs TEMPLATE NEW_PACK FRAME_ROOT [FRAME_ROOT...]')
  console.log(JSON.stringify(assemble(args[0],args[1],args.slice(2)),null,2))
}
