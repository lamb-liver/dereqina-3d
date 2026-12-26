import { rigMeasurements } from "./rig.mjs"
// Run against trusted PMX files and the creator's existing Three.js exporter.
import { createHash } from 'node:crypto'
import { readFileSync, realpathSync, statSync } from 'node:fs'
import { dirname, resolve, sep } from 'node:path'
import { pathToFileURL } from 'node:url'

const key = name => name.normalize('NFKC').toUpperCase()
const round = n => Math.round(n * 10000) / 10000
const vector = p => p?.map(round) ?? null

export function textureOK(root, name) {
  const relative = name.replaceAll('\\', '/')
  if (/^(\/|[A-Za-z]:)/.test(relative) || relative.split('/').includes('..')) return false
  try {
    const file = realpathSync(resolve(root, relative))
    return file.startsWith(realpathSync(root) + sep) && statSync(file).isFile() && statSync(file).size > 0
  } catch { return false }
}

// The lowest mesh vertex is only a starting point for checking shoe contact.
export function inspect(model, root) {
  const {bones, vertices, materials, faces, textures, rigidBodies, constraints} = model
  const indices = new Map()
  bones.forEach((bone, i) => {
    const k = key(bone.name)
    indices.set(k, indices.has(k) ? null : i)
  })
  const issues = []
  function find(name) {
    const i = indices.get(key(name))
    if (!Number.isInteger(i)) issues.push(name + (i === null ? ' 重名' : ' 缺少'))
    return bones[i]
  }
  const shoe = []
  let offset = 0
  for (const mat of materials) {
    if (/靴|鞋|shoe|boot/i.test(mat.name)) {
      for (let f = offset; f < offset + mat.faceCount; f++) {
        for (const i of faces[f].indices) shoe.push(vertices[i].position)
      }
    }
    offset += mat.faceCount
  }
  if (offset !== faces.length) throw Error('材質與面數不符')
  const head = find('頭')
  const lower = find('下半身')
  const sides = {}
  for (const side of ['左','右']) {
    const [hip,knee,ankle,foot,toe,wrist] =
      ['足','ひざ','足首','足IK','つま先IK','手首'].map(s => find(side + s))
    const ik = foot?.ik
    const chainOK = !!(ankle && knee && hip && ik && bones[ik.effector] === ankle &&
      bones[ik.links[0]?.index] === knee && bones[ik.links[1]?.index] === hip &&
      bones[ankle.parentIndex] === knee && bones[knee.parentIndex] === hip)
    if (!chainOK) issues.push(side + '足 IK 鏈待檢查')
    // PMX left-handed coordinates, +X points to the model's left.
    const sign = side === '左' ? 1 : -1
    let sole = Infinity
    for (const [x,y] of shoe) if (sign * x > 0) sole = Math.min(sole, y)
    if (!Number.isFinite(sole)) issues.push(side + '鞋底待標記')
    sides[side] = {
      chainOK, ankle: vector(ankle?.position), toeIK: vector(toe?.position),
      kneeMin: vector(ik?.links[0]?.lowerLimitationAngle), kneeMax: vector(ik?.links[0]?.upperLimitationAngle),
      shoeMinY: Number.isFinite(sole) ? round(sole) : null,
      ankleAboveSole: ankle && Number.isFinite(sole) ? round(ankle.position[1]-sole) : null,
      wrist: vector(wrist?.position), wristX: vector(wrist?.localXVector), wristZ: vector(wrist?.localZVector)
    }
  }
  const validIndex = (i, list) => Number.isInteger(i) && i >= 0 && i < list.length
  const unbound = rigidBodies.filter(b => b.boneIndex === -1).length
  if (rigidBodies.some(b => b.boneIndex !== -1 && !validIndex(b.boneIndex,bones)))
    issues.push('剛體引用不存在的骨骼')
  if (constraints.some(c => !validIndex(c.rigidBodyIndex1,rigidBodies) ||
                            !validIndex(c.rigidBodyIndex2,rigidBodies)))
    issues.push('關節引用不存在的剛體')
  if (bones.some(b => !b.position.every(Number.isFinite)) ||
      vertices.some(v => !v.position.every(Number.isFinite))) throw Error('座標非有限值')
  const missing = textures.filter(t => !textureOK(root,t)).length
  if (missing) issues.push('貼圖缺檔、空檔或路徑超出模型目錄')
  const sideHairRoots = head ? bones.filter(b => bones[b.parentIndex] === head &&
    /(hair|髪|髮|发)/i.test(b.name) && /左|右|[_-][LR][_-]/i.test(b.name)).length : null
  return { rig:rigMeasurements(bones), space:'PMX rest pose, Y up, native units', bones:bones.length,
    vertices:vertices.length, rigidBodies:rigidBodies.length, unbound, constraints:constraints.length,
    textures:textures.length, missing, head:vector(head?.position), lower:vector(lower?.position),
    sideHairRoots, sides, issues }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [project, file] = process.argv.slice(2)
  if (!project || !file) throw Error('用法：node inspect.mjs <輸出工程> <模型.pmx>')
  const three = resolve(project,'node_modules/three')
  const version = JSON.parse(readFileSync(resolve(three,'package.json'),'utf8')).version
  const {Parser} = await import(pathToFileURL(resolve(three,'examples/jsm/libs/mmdparser.module.js')))
  const data = readFileSync(file)
  if (data.toString('ascii',0,4) !== 'PMX ' || data[9] !== 0)
    throw Error('僅支援現有解析器可讀的 UTF-16LE PMX')
  const model = new Parser().parsePmx(data.buffer.slice(data.byteOffset,data.byteOffset+data.length),false)
  const report = inspect(model,dirname(file))
  console.log(JSON.stringify({three:version, sha256:createHash('sha256').update(data).digest('hex'),...report},null,2))
  if (report.issues.length) process.exitCode=1
}
