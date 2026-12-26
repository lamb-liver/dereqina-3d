import {fps} from './geometry.mjs';

// Synthetic distances at frame boundaries, including the endpoint (N+1 values).
function gait(sign) {
  const start=[0,1,3,6,10,15,21];
  const walk=Array.from({length:19},(_,i)=>121.44*i/18);
  const stop=[0,6,11,15,18,20,21];
  const contacts=[];
  function mark(phase,track,foot,first,count) {
    const points=Array.from({length:count},(_,i)=>[
      137+sign*(20-(track[first+i]-track[first])),288
    ]);
    contacts.push({phase,foot,first,points});
  }
  mark('start',start,'left',0,6);
  mark('walk',walk,'left',0,9);
  mark('walk',walk,'right',9,9);
  mark('stop',stop,'right',0,6);
  return {start,walk,steps:[0,9,18],stop,contacts};
}
export function synthetic(ratio=1) {
  return {sample:'fixture',revision:'s1',width:288,height:312,fps,ratio,
    top:28,body:[72,212],foot:[137,288],seat:[142,210],support:[112,172],
    sitting:['before','touch','settled','rise'].map((pose,i)=>({
      pose,frame:i*5,point:[142,[190,210,210,195][i]]
    })),
    click:[103.5,81.5],left:gait(-1),right:gait(1)};
}
export const pads=[[0,0],[56,56],[112,0],[0,112],[112,112]];
export const displays=[
  {id:'main',origin:[0,0],native:[0,0],dpi:1,ySign:1,area:[0,1280]},
  {id:'retina',origin:[0,0],native:[0,1800],dpi:2,ySign:-1,area:[0,1280]},
  {id:'west',origin:[-960,0],native:[-1920,0],dpi:2,ySign:1,area:[-960,0]},
];
