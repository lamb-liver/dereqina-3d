// Compile once for a verified model, then wrap only the synchronous render call.
// Keep simulation, retargeting, and captures for transition anchors unmodified.
export function accessoryPass(mesh, bindPose, modelSha256, profile) {
  if (!profile) return draw => draw()
  if (!/^[a-f0-9]{64}$/.test(modelSha256) || modelSha256!==profile.sha256)
    throw Error('profile does not match PMX')
  const bones=mesh.skeleton.bones, selected=new Map()
  for (const {names,gain,maxDegrees} of profile.groups) {
    if (!Array.isArray(names) || !names.length || !Number.isFinite(gain) || gain<0 || gain>1 ||
        !Number.isFinite(maxDegrees) || maxDegrees<0 || maxDegrees>180) throw Error('invalid damping')
    for (const name of names) {
      const i=bones.findIndex(b=>b.name===name)
      if (!name || i<0 || !bindPose[i]?.pos || !bindPose[i].quat || selected.has(name) ||
          bones.some((b,j)=>j!==i && b.name===name)) throw Error('unknown or ambiguous bone '+name)
      const bone=bones[i]
      selected.set(name,{bone,ref:bindPose[i],gain,limit:maxDegrees*Math.PI/180,
        pos:bone.position.clone(),quat:bone.quaternion.clone()})
    }
  }
  return draw => {
    for (const {bone,pos,quat} of selected.values()) {
      pos.copy(bone.position)
      quat.copy(bone.quaternion)
    }
    try {
      for (const {bone,ref,gain,limit} of selected.values()) {
        bone.position.copy(ref.pos)
        const q=bone.quaternion
        if (!gain) q.copy(ref.quat)
        else q.slerp(ref.quat,1-Math.min(gain,limit/Math.max(1e-8,q.angleTo(ref.quat))))
      }
      mesh.updateMatrixWorld(true)
      return draw()
    } finally {
      for (const {bone,pos,quat} of selected.values()) {
        bone.position.copy(pos)
        bone.quaternion.copy(quat)
      }
      mesh.updateMatrixWorld(true)
    }
  }
}
