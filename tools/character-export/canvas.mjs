// Coordinates are in native frame pixels, measured downward from the old top.
// Include the pre-clipping extrema of every animation, then use one camera
// for the whole pack. Horizontal scale and the bottom edge stay fixed.
export function planHeadroom(width, height, tops, clearance = 8) {
  if (![width, height].every(n => Number.isSafeInteger(n) && n > 0 && n <= 2048 && n % 2 === 0) ||
      !Number.isSafeInteger(clearance) || clearance < 0 ||
      !Array.isArray(tops) || !tops.length) throw new RangeError('invalid frame or headroom inputs')
  let top = Infinity
  for (const y of tops) {
    if (!Number.isFinite(y)) throw new RangeError('missing or invalid vertical extent')
    top = Math.min(y, top)
  }
  // With the 2:1 coverage mask, padding must align to complete mask rows.
  const added = 2 * Math.ceil(Math.max(0, clearance - top) / 2)
  if (height + added > 2048) throw new RangeError('pack exceeds frame height limit')
  return {width, height: height + added, added, maskWidth: width/2, maskHeight: (height + added)/2}
}

// Pack anchors and hit zones are measured up from the bottom.
export function padMetadata(manifest, character, plan) {
  const {width, height, added, maskWidth, maskHeight} = plan
  const h = manifest.frameHeight
  if (width !== manifest.frameWidth || h + added !== height || added < 0 ||
      maskWidth*2 !== width || maskHeight*2 !== height || manifest.maskHeight*2 !== h ||
      manifest.maskWidth*2 !== width || height > 2048 ||
      ![width,height,h,maskWidth,maskHeight].every(n=>Number.isSafeInteger(n) && n>0))
    throw new RangeError('incompatible source or plan')
  const fraction = y => {
    if (!Number.isFinite(y) || y < 0 || y > 1) throw new RangeError('invalid anchor')
    return added ? (y*h)/height : y
  }
  const clips = manifest.clips.map(c => {
    if (c.width!==width || c.height!==h || c.maskWidth!==maskWidth || c.maskHeight*2!==h)
      throw new RangeError('inconsistent source dimensions')
    return {...c, height, maskHeight}
  })
  const out = {...manifest, frameHeight:height, maskHeight, clips,
    seatYFrac:fraction(manifest.seatYFrac), footYFrac:fraction(manifest.footYFrac)}
  const info = {...character}
  if (info.zones) info.zones = info.zones.map(zone => {
    const copy = {...zone}
    for (const key of ['standMinY','standMaxY','seatMinY','seatMaxY'])
      if (key in copy) copy[key]=fraction(copy[key])
    return copy
  })
  return {manifest:out,character:info}
}
