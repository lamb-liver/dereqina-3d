// Only rest-pose measurements. No body-size category, VMD or character-specific defaults.
export function rigMeasurements(bones) {
  const byName = new Map()
  for (const {name,position} of bones) {
    const id = name.normalize('NFKC').toUpperCase()
    byName.set(id, byName.has(id) ? null : position)
  }
  const xyz = id => byName.get(id) ?? null
  const height = id => xyz(id)?.[1] ?? null
  const length = (a,b) => a && b ? Math.hypot(...a.map((x,i) => x-b[i])) : null
  const sides = {}
  for (const side of ['左','右']) {
    const bone = id => xyz(side+id)
    const hip = bone('足'), ankle = bone('足首')
    const legY = hip && ankle ? hip[1]-ankle[1] : null
    sides[side] = {
      legY, thigh:length(hip,bone('ひざ')), shin:length(bone('ひざ'),ankle),
      upperArm:length(bone('腕'),bone('ひじ')), forearm:length(bone('ひじ'),bone('手首')),
      wristToIndex3:length(bone('手首'),bone('人指3')), ankleZ:ankle?.[2] ?? null
    }
  }
  const pair = key => [sides.左[key],sides.右[key]]
  const mean = v => v.every(Number.isFinite) ? (v[0]+v[1])/2 : null
  const leg = mean(pair('legY'))
  return { centerY:height('センター'), grooveY:height('グルーブ'), pelvisY:height('下半身'),
    shoulderSpan:length(xyz('左腕'),xyz('右腕')), stanceZ:mean(pair('ankleZ')),
    legScale:leg != null && leg > 0 ? leg/8 : null, sides }
}

// Orthographic projection: keep the bind-pose ankle midpoint at the same x when yaw changes.
export function cameraOffset(stanceZ, meshZ, yaw) {
  if (![stanceZ,meshZ,yaw].every(Number.isFinite)) throw Error('缺少站姿或取景量測')
  // PMX +Z is reversed by the Three.js loader.
  return (meshZ-stanceZ)*Math.sin(yaw*Math.PI/180)
}
