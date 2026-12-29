// Build a set of curved eyelid meshes tracking the geometry of this particular head.
import fs from 'node:fs'
export function makeLids({curve,hprofile,eyes,tex,faceZ,tint,lerp,clip,linear}){
 const steps=12, n=60,m=22,all=[]
 const at=(x,y)=>{
   let lo=0,hi=1
   for(let j=0;j<15;j++){
     let b=(lo+hi)*.5
     if(curve(hprofile,b)[1]<y)lo=b;else hi=b
   }
   const [cx,_,rx,rz,cz]=curve(hprofile,(lo+hi)*.5)
   let f=Math.sqrt(Math.max(0,1-((x-cx)/rx)**2))
   return cz+f*(rz+faceZ(x,y))
 }
 for(let step=1;step<=steps;step++){
  const p=[],c=[],indices=[],k=step/steps
  for(let eye=0;eye<2;eye++){
   const [ex,ey]=eyes[eye],dir=eye?1:-1
   for(let side of [-1,1]){
    const start=p.length/3
    for(let i=0;i<=n;i++){
     const q=i/n*2-1,x=ex+q*26.5,arc=Math.sqrt(1-q*q)
     const line=ey+4+4*arc-6*q*dir, extent=side>0?17:28
     for(let j=0;j<=m;j++){
      const v=j/m, d=1-v*k
      const y=line+side*extent*arc*d
      const z=at(x,y)+arc*(2.2+1.5*v)-1.8*(1-v)
      p.push((x-420)/1000,(437-y)/1000,z/1000)
      let base=tint(tex(0,x,y),1.04,8)
      let fur=tex(0,x+.85*Math.sin(i*3.8+j),ey+side*(22+v*6)-4.4*dir*q)
      let tone=lerp(base,tint(fur,side>0?.94:1.04,7),clip(v*6)*clip(arc*3))
      let dark=clip((v-.89)*11)*clip(arc*3)
      tone=lerp(tone,[27,26,29],dark)
      c.push(...tone.map(linear),1)
      if(i&&j){let u=start+i*(m+1)+j;indices.push(u-m-2,u-1,u,u,u-m-1,u-m-2)}
     }
    }
   }
  }
  for(const item of [new Uint32Array([p.length/3,indices.length]),new Float32Array(p),new Float32Array(c),new Uint32Array(indices)])all.push(Buffer.from(item.buffer))
 }
 fs.writeFileSync('work/Lids.bin',Buffer.concat(all))
}
