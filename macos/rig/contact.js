// Offsets on top of the user's sampled PMX pose. Skinning, occlusion,
// lighting and alpha are all produced by the same 3-D renderer.
export function pose(T,mesh,kind,i,n){
 const rot=(name,x,y,z)=>mesh.skeleton.getBoneByName(name).quaternion.multiply(new T.Quaternion().setFromEuler(new T.Euler(...[x,y,z].map(a=>a*Math.PI/180),'YXZ')))
 const morph=(name,w)=>{const j=mesh.morphTargetDictionary[name];if(j!==undefined)mesh.morphTargetInfluences[j]=w}
 const S=t=>{t=Math.min(1,Math.max(0,t));return t*t*(3-2*t)}
 const wave=(a,b,c,d)=>S((i-a)/(b-a))*(1-S((i-c)/(d-c)))
 const sides=[['左',1],['右',-1]]
 if(kind==='stretch'){
   // Open both raised arms in the camera plane. Keep feet, head and camera fixed.
   const q=wave(14,26,43,55)
   for(const [side,d] of sides){
     const arm=mesh.skeleton.getBoneByName(side+'腕')
     const parent=arm.parent.getWorldQuaternion(new T.Quaternion())
     const world=new T.Quaternion().setFromAxisAngle(new T.Vector3(0,0,1),-d*(39+6*wave(28,35,39,45))*q*Math.PI/180)
     arm.quaternion.premultiply(parent.clone().invert().multiply(world).multiply(parent))
   }
   mesh.updateMatrixWorld(true)
   return
 }
 if(kind==='swing'||kind==='seatpat'){
   const pat=kind==='seatpat'
   const q=pat?wave(0,6,14,23):wave(0,8,57,74)
   const yaw=pat?-18*q: -43*wave(5,21,32,51)+10*wave(46,57,60,74)
   const v=pat?Math.sin(i/23*Math.PI*2):Math.sin(i/23*Math.PI*2+0.42*Math.sin(i*0.13))
   rot('首',2*q,yaw*0.36,3*q)
   rot('頭',pat?8*q:4*q*v,yaw*0.64,pat?9*q:3*q*v)
   for(const [s,d] of sides){
     rot(s+'目',0,yaw*0.13,0)
     const reach=(d*v+1)*0.5
     rot(s+'ひざD',q*(7-36*reach),0,0)
     rot(s+'足首D',q*(8*d*Math.sin(i*0.27-0.62)-4),0,0)
   }
   if(pat){morph('笑い',q);morph('口角上げ',q)}
   else{morph('まばたき',Math.max(wave(7,8,9,11),wave(46,47,48,50)));morph('口角上げ',0.6*q)}
 }else if(kind.endsWith('boot')){
   const q=wave(0,6,15,29), kick=wave(1,7,11,23)
   const d=kind==='boot'?1:-1, side=d===1?'右':'左'
   rot('首',7*q,-5*d*q,0)
   rot('頭',11*q,-9*d*q,-7*d*q)
   rot('上半身',4*q,0,-4*d*q)
   rot(side+'足D',-18*kick,0,-5*d*kick)
   rot(side+'ひざD',44*kick,0,0)
   rot(side+'足首D',-20*kick,0,0)
   for(const [s,d] of sides) rot(s+'腕',0,0,d*14*q)
   morph('びっくり',0.5*q);morph('お',0.4*q)
 }else if(kind==='wind'){
   const p=2*Math.PI*(i%24)/24
   const a=Math.sin(p), b=Math.cos(p)
   rot('首',8,8*a,2*b)
   rot('頭',6,6*a,-6*b)
   rot('上半身',-3,5*a,3*b)
   for(const [s,d] of [['左',1],['右',-1]]){
     const kick=(1+Math.sin(p*2+d*Math.PI/2))/2
     rot(s+'腕',-6,0,d*(26+10*Math.sin(2*p+d)))
     rot(s+'ひじ',0,-d*(12+6*b),0)
     rot(s+'手首',8*a,0,d*9*b)
     rot(s+'足D',-11-15*kick,0,d*(4+3*b))
     rot(s+'ひざD',18+24*kick,0,0)
     rot(s+'足首D',7+5*b,0,0)
   }
   morph('びっくり',0.45)
   morph('お',0.36+0.14*a)
   // Nine horizontal hair/skirt combinations (neutral uses the base
   // wriggle clip) and two vertical extremes. Keep the roots attached.
   const k=Math.floor(i/24)
   const grid=k>=4?k+1:k
   const h=k<8?grid%3-1:0, hem=k<8?Math.floor(grid/3)-1:0
   const lift=k<8?0:k===8?1:-1
   for(const b of mesh.skeleton.bones){
     const m=/^Ctr_([LR])_HairE_01_(\d+)$/.exec(b.name)
     if(m && +m[2]>=3){
       const side=m[1]==='L'?1:-1
       rot(b.name,-0.36*lift,0,(1.42*h+side*0.76*lift)*(+m[2]/9))
     }
     const sk=/^Ctr_([FLR])_Skirt[A-C]?_0(\d)(?:·(\d))?$/.exec(b.name)
     if(sk){
       const side=sk[1]==='L'?1:sk[1]==='R'?-1:0
       const gain=+sk[2]===1?0.22:1
       rot(b.name,0,0,(hem*1.35+lift*side*0.8)*gain)
     }
   }
 }
 mesh.updateMatrixWorld(true)
}
