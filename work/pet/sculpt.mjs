import fs from 'node:fs'
const {sin,cos,PI,abs,min,max,sqrt,exp,pow,hypot,floor}=Math
const clip=(x,l=0,h=1)=>max(l,min(x,h)),mix=(a,b,w)=>a+(b-a)*w
const maps=[0,1,2,3,4].map(i=>({...JSON.parse(fs.readFileSync('work/maps/'+i+'.json')),rgba:fs.readFileSync('work/maps/'+i+'.rgba')}))
const tex=(i,x,y)=>{
 let {width:w,height:h,rgba:d}=maps[i]
 if(i!=2){x*=2;y*=2}
 x=clip(x,0,w-2);y=clip(y,0,h-2)
 let a=floor(x),b=floor(y),j=(b*w+a)*4,u=x-a,v=y-b
 return [0,1,2].map(k=>mix(mix(d[j+k],d[j+k+4],u),mix(d[j+4*w+k],d[j+4*w+k+4],u),v))
}
let seed=431
const rnd=()=>((seed=Math.imul(1664525,seed)+1013904223>>>0)/4294967296)
const scale=(a,d)=>a.map(n=>n*d)
const tint=(a,f=1,b=0)=>a.map(x=>clip(x*f+b,0,255))
const add=(a,b)=>a.map((n,i)=>n+b[i])
const sub=(a,b)=>a.map((n,i)=>n-b[i])
const lerp=(a,b,q)=>a.map((n,i)=>mix(n,b[i],q))
const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a]
const dot=(a,b)=>a.reduce((s,n,i)=>s+n*b[i],0)
const unit=(a)=>scale(a,1/(hypot(...a)||1))
const G=(x,y,u,v,s,t)=>exp(-((x-u)**2/s**2+(y-v)**2/t**2))
const curve=(k,t)=>{
 const x=clip(t)*(k.length-1),j=min(k.length-2,floor(x)),u=x-j
 return k[j].map((a,b)=>{
   let l=k[max(0,j-1)][b],r=k[j+1][b],e=k[min(k.length-1,j+2)][b]
   return a+.5*u*(r-l+u*(2*l-5*a+4*r-e+u*(3*(a-r)+e-l)))
 })
}
const gltf={asset:{version:'2.0',generator:'MewLife / photo-guided manual fitting 0.6'},extensionsUsed:['KHR_materials_unlit'],scene:0,scenes:[{nodes:[]}],nodes:[],meshes:[],materials:[{name:'Baked coat',doubleSided:true,pbrMetallicRoughness:{metallicFactor:0,roughnessFactor:1},extensions:{KHR_materials_unlit:{}}}],buffers:[],bufferViews:[],accessors:[]}
const chunks=[];let offset=0,total=0
function store(a,type,target=34962) {
 const n={SCALAR:1,VEC3:3,VEC4:4}[type]
 const data=Buffer.from(a.buffer)
 const view=gltf.bufferViews.push({buffer:0,byteOffset:offset,byteLength:data.length,target})-1
 const attr={bufferView:view,componentType:a instanceof Uint32Array?5125:5126,count:a.length/n,type}
 if(type==='VEC3'){
   attr.min=[Infinity,Infinity,Infinity];attr.max=[-Infinity,-Infinity,-Infinity]
   a.forEach((q,i)=>{if(!isFinite(q))throw Error('invalid mesh');attr.min[i%3]=min(attr.min[i%3],q);attr.max[i%3]=max(attr.max[i%3],q)})
 }
 chunks.push(data);offset+=data.length
 return gltf.accessors.push(attr)-1
}
const world=([x,y,z])=>[(x-640)/1000,(481-y)/1000,(z+100)/1000]
const linear=x=>pow(clip(x/255),2.2)
let current
function group(name,pivot=[640,481,-100],parent){
 const k={name,children:[],translation:sub(world(pivot),parent?world(parent.pivot):[0,0,0])}
 const id=gltf.nodes.push(k)-1
 ;(parent?(parent.k.children??=[]):gltf.scenes[0].nodes).push(id)
 return current={k,pivot,p:[],c:[],f:[]}
}
const vertex=(v,col)=>{let {p,c,pivot}=current;p.push(...sub(world(v),world(pivot)));c.push(...col.map(linear),1);return p.length/3-1}
function finish(){
 let {k,p,c,f}=current
 if(!k.children.length)delete k.children
 if(!p.length)return
 const indices=store(new Uint32Array(f),'SCALAR',34963)
 const POSITION=store(new Float32Array(p),'VEC3'),COLOR_0=store(new Float32Array(c),'VEC4')
 k.mesh=gltf.meshes.push({name:k.name,primitives:[{attributes:{POSITION,COLOR_0},indices,material:0}]})-1
 total+=f.length/3
}
function skin(n,m,fn,fur){
 let base=current.p.length/3,samples=[]
 for(let j=0;j<=m;j++)for(let i=0;i<n;i++){
    const a=2*PI*i/n-PI, t=j/m
    const [v,c,dir]=fn(a,t)
    vertex(v,c)
    if(fur && dir && rnd()<fur) samples.push([v,c,dir])
    if(j){
      const b=base+(j-1)*n,i1=b+i,i2=b+(i+1)%n
      current.f.push(i1,i1+n,i2,i2,i1+n,i2+n)
    }
 }
 for(let [v,c,dir] of samples){
    let plume=['Tail'].includes(current.k.name)
    let s=scale(dir,plume ? .36+rnd()**1.5*.94:.24+rnd()**2*.92)
    if(plume){
       s[0]+=rnd()*8-4;s[1]+=rnd()*9-4
       let width=0.27+rnd()*.76
       let side=scale(unit(cross(s,[rnd()-.5,rnd()-.5,rnd()-.5])),width)
       if(current.k.name==='Tail'){
          const puff=clip((920-v[0])/94)
          s[1]+=puff*Math.tanh((v[1]-652)/32)*(5+10*rnd())
          s[0]-=puff*(9+17*rnd())
          s[2]+=puff*11
       }
       const mid=add(v,scale(s,.55)),tip=add(v,s)
       mid[1]-=2.7+1.4*sin(v[0]*.06+v[1]*.05)
       const highlight=tint(c,.72+.6*rnd(),rnd()*12)
       let i=vertex(add(v,side),c)
       vertex(sub(v,side),c);vertex(add(mid,scale(side,.65)),highlight)
       vertex(sub(mid,scale(side,.65)),highlight);vertex(tip,tint(highlight,1.11,3))
       current.f.push(i,i+1,i+2,i+2,i+1,i+3,i+2,i+3,i+4)
       continue
    }
    let side=scale(unit(cross(s,[rnd()-.5,rnd()-.5,rnd()-.5])),(current.k.name==="Ruff"||current.k.name==="Body" ? .16+rnd()*.48:.33+rnd()*1.35))
    const a=vertex(add(v,side),c)
    vertex(sub(v,side),c)
    vertex(add(v,add(s,[rnd()*6-3,rnd()*6-3,rnd()*6-3])),tint(c,.82+.42*rnd(),rnd()*11))
    current.f.push(a,a+1,a+2)
 }
}
function fiber(path,thick,color,end=0.08,n=10){
 let prev
 for(let i=0;i<=n;i++){
    const v=curve(path,i/n),r=mix(thick,end,i/n)
    for(let j=0;j<4;j++)vertex(add(v,[0,r*cos(j*PI/2),r*sin(j*PI/2)]),color)
    let here=current.p.length/3-4
    if(i) for(let j=0;j<4;j++){
      const a=prev+j,b=prev+(j+1)%4
      current.f.push(a,b,a+4,b,b+4,a+4)
    }
    prev=here
 }
}
let head=group('Head',[420,437,0])
const hprofile=[[420,303,0,1,-8],[420,306,34,40,-7],[420,323,72,73,-4],[420,349,95,90,0],[419,381,104,97,0],[419,405,109,95,1],[421,428,103,90,2],[423,451,85,79,5],[426,475,54,58,9],[427,488,29,37,16],[427,492,0,0,20]]
let kp=maps[0].poses[0], nx=kp.nose.x*1024, ny=kp.nose.y*768
const eyes=[[kp.right_eye.x*1024-1,kp.right_eye.y*768-3],[kp.left_eye.x*1024-1,kp.left_eye.y*768-4]]
function faceZ(x,y){
   let z=30*G(x,y,nx,ny-3,27,30)+11*G(x,y,426,403,20,49)+24*G(x,y,402,446,27,21)+24*G(x,y,449,446,27,21)+24*G(x,y,426,471,30,17)
   for(let [u,v] of eyes)z+=6*G(x,y,u,v-17,24,11)-6*G(x,y,u,v,26,16)+9*G(x,y,u,v,15,12)
   return z
}
skin(480,232,(a,t)=>{
 let [cx,y,rx,rz,cz]=curve(hprofile,t),x=cx+sin(a)*rx, f=cos(a)
 let z=cz+rz*f+max(0,f)*faceZ(x,y)
 let c=tint(tex(0,x,y),1.04,8)
 for(let [u,v] of eyes){
   let iris=G(x,y,u,v,13,12)
   if(iris>.04 && c[1]>c[0]+2)c=lerp(c,[c[0]*1.4+8,c[1]*1.42+10,c[2]*1.1],clip(1.7*iris))
   if((x-u+4)**2+(y-v+5)**2<2.3)c=[239,245,249]
 }
 let hair=tex(1,290+sin(a*2)*46,252+t*193)
 if (y<325)c=lerp(c,tint(tex(0,x,341+0.38*(y-325)),.93),clip((325-y)/13))
 c=lerp(c,tint(hair,.82),clip((.35-f)*2.4))
 const r=abs(sin(a))
 c=lerp(c,tint(tex(0,472+sin(2*a)*29,475+43*t),1.14,9),clip((y-467)/21)*.38)
 return [[x,y,z],c,r>.79||f<0 ? [sin(a)*11,3+10*t,f*8] : null]
},.29)
for(let sign of [-1,1]){
 for(let i=0;i<12;i++){
    let j=i%8,dy=(j/7-.5)*64
    let x=429+sign*(23+rnd()*22),y=436+(rnd()-.5)*14,z=121+rnd()*6
    let reach=sign*(91+rnd()*74)
    fiber([[x,y,z],[x+reach*.4,y-5+dy*.35,z+9],[x+reach*.72,y-3+dy*.8,z+20],[x+reach,y+5+dy*1.5,z+26]],.28+rnd()*.21,i%4==0?[62,60,61]:[210,207,205])
 }
}
finish()
for(let sign of [-1,1]){
 group(sign==1?'EarL':'EarR',[420+sign*76,339,-5],head)
 let profile=sign<0?[[309,238,0,0],[317,245,9,9],[330,262,22,16],[345,285,32,21],[355,310,39,24],[362,333,43,29],[363,355,37,24],[367,371,0,0]]:[[521,234,0,0],[516,242,9,8],[502,260,21,16],[490,282,31,22],[479,310,40,23],[476,329,44,28],[476,347,39,27],[473,364,0,0]]
 skin(132,96,(a,t)=>{
    let [cx,y,r,d]=curve(profile,t),x=cx+r*sin(a),f=cos(a),z=-19+t*31+d*f-12*max(f,0)**6
    let c=tint(tex(0,cx+r*sin(a)*.75,y),1.02,3)
    c=lerp(c,tint(tex(1,345+sin(a)*27,200+t*73),.66),clip((.25-f)*2))
    return [[x,y,z],c,[sign*(2+3*rnd()),-3-rnd()*9,cos(a)*4]]
 },.25)
 for(let i=0;i<85;i++){
   let x=profile[0][0]+(rnd()-.5)*11-sign*4,y=242+rnd()*8,l=24+rnd()*27
   let c=99+rnd()*69,z=-12+rnd()*9
   fiber([[x,y,z],[x+sign*6,y-l*.54,z+3],[x+sign*(7+rnd()*19),y-l,z+7]],.38,[c,c,c+3],.04,5)
 }
 finish()
}
group('Ruff',[423,520,-28])
// Keep the camera-facing coat registered to the reference in image coordinates.
// Off-axis surfaces use the second portrait and the lateral view.
const mane=[[420,365,0,0,-28],[416,385,100,63,-33],[417,417,117,98,-23],[421,458,136,117,-36],[421,503,150,123,-43],[417,548,157,118,-55],[415,575,152,101,-55],[422,588,118,68,-52],[422,592,0,0,-52]]
skin(478,242,(a,t)=>{
 const [cx,y,r,d,cz]=curve(mane,t),f=cos(a),b=sin(a),x=cx+r*b,z=cz+f*d
 const ux=clip(x,282+max(0,471-y)*.75,558)
 let c=tex(0,ux,clip(y,374,568))
 if(y>556){
    const layer=tex(1,clip(460+(x-421)*1.12,290,640),505+(y-555)*1.21)
    c=lerp(c,tint(layer,.74),clip((y-556)/30))
 }
 if(y<489 && abs(b)<.62){
   const fill=tex(0,421+112*b,490+(489-y)*.75)
   c=lerp(c,fill,clip((494-y)/32)*clip((.62-abs(b))*8))
 }
 const other=tex(1,clip(462+(x-420)*1.2,279,632),clip(465+(y-475),370,561))
 c=lerp(c,tint(other,.78),max(clip((.35-f)*2.8),clip((426-y)/26)*clip((abs(b)-.45)*5)))
 const shadow=G(x,y,430,489,75,25)
 c=tint(c,1.02-.27*shadow+.04*rnd(),2)
 const edge=clip((abs(b)-.65)*3)+clip((y-564)/30)
 return [[x,y,z],c,[b*(4+edge*15)+4*sin(y*.083),5+edge*19+5*sin(x*.09),6*f]]
},.32)
finish()
group('Body',[681,580,-163])
const torso=[[403,481,0,1,-112],[458,478,86,88,-105],[519,481,101,122,-105],[571,485,104,137,-119],[632,492,101,145,-133],[685,494,96,139,-139],[732,492,92,131,-151],[768,492,90,121,-160],[804,497,79,107,-165],[850,511,62,96,-175],[892,526,44,64,-188],[926,534,0,0,-190]]
skin(364,403,(a,t)=>{
 const [x,cy,r,d,cz]=curve(torso,t),b=sin(a),f=cos(a)
 const y=cy+r*b,z=cz+d*f
 const u=clip(x,521,905)
 let c=tex(0,u,clip(y,391,574))
 if(x>798 && y<474) c=lerp(c,tex(0,764+(x-800)*.32,432+0.5*(y-425)),clip((x-798)/14)*clip((475-y)/16))
 const behind=tex(3,clip(483-(x-545)*1.14,189,473),359+92*(b+1))
 const hidden=clip((y-490)/52)*clip((695-x)/28)*clip((x-573)/12)
 c=lerp(c,tint(behind,.70),max(hidden,clip((.27-f)*3)))
 c=tint([c[1]*.994,c[1],c[1]*1.024],1.018-.21*G(x,y,609,549,65,50)-.19*G(x,y,778,578,122,25)+.04*rnd())
 return [[x,y,z],c,[10+5*rnd(),5+13*b+5*sin(x*.086),7*f]]
},.28)
finish()
function sweep(name,path,m,n,fn,pivot,amount=.56){
 group(name,pivot)
 skin(n,m,(a,t)=>{
   let [x,y,z,r,d]=curve(path,t)
   let [dx,dy]=sub(curve(path,t+.001),curve(path,t-.001))
   let l=hypot(dx,dy)||1,ex=dy/l,ey=-dx/l
   let s=sin(a),f=cos(a)
   const p=[x+ex*s*r,y+ey*s*r,z+f*d]
   let [c,h]=fn(t,s,f,p)
   if(name==='PawL' && t>.68){
     const groove=G(t,abs(s),.923,.35,.073,.068)
     p[2]-=groove*6
     p[1]-=groove*3
     c=tint(c,1-.55*groove)
   }
   return [p,c,h ?? [ex*s*9,ey*s*10+9,f*10]]
 },amount)
 finish()
}
// Match the dropped foreleg in the frontal pose. Use a continuous
// correspondence at the wrist and retain the original toe stripes.
const arm=[[558,464,-79,0,0],[596,507,-33,48,47],[619,546,4,52,53],[632,582,41,53,52],[649,615,77,47,43],[662,650,104,41,43],[668,679,126,45,41],[675,699,142,46,40],[679,721,153,40,37],[681,734,158,27,25],[682,740,159,0,0]]
const sourceArm=[[568,477,5],[587,511,35],[624,550,44],[634,587,49],[649,614,47],[665,649,40],[673,677,43],[681,703,43],[686,730,38],[689,749,27],[691,762,0]]
sweep('PawL',arm,229,216,(t,s,f,p)=>{
 const [u,v,r]=curve(sourceArm,t)
 const x=u+s*r*.91,y=v-10*s
 let c=tex(0,x,min(759,y))
 if(y>594 && c[0]>161)c=tex(0,u+s*r*.67,min(v,756))
 const occlusion=1-.24*G(t,abs(s),.91,.33,.1,.09)-.27*clip((.31-t)*7)-.19*(1-f)
 return [tint(c,1.01*occlusion,2),[3*s,4+3*rnd(),4*f]]
},[610,512,0],.38)
sweep('PawR',[[409,494,-105,0,0],[399,542,-66,37,42],[385,557,-17,39,43],[373,570,-6,35,39],[353,581,1,34,40],[338,593,14,31,35],[326,597,23,22,26],[313,598,30,0,0]],93,130,(t,s,f)=>{
 let c=tex(1,clip(524+t*130,560,651),clip(598+s*37,570,637))
 return [tint([c[1],c[1],c[1]*1.02],.7+.13*f),[-6,4+5*s,7*f]]
},[398,516,-74])
sweep('Haunch',[[783,459,-168,0,0],[818,492,-126,54,55],[853,522,-115,48,61],[891,542,-91,40,58],[931,557,-71,31,40],[967,564,-58,33,41],[973,569,-53,24,31],[990,573,-54,0,0]],146,156,(t,s,f,p)=>{
 let [x,y]=p
 let leg=tex(0,clip(x,770,999),clip(y,473,573))
 if(x>914 && leg[1]>139)leg=tex(0,925+(x-914)*.46,557+s*12)
 return [tint(leg,.84+.1*f),[13,9*s,12*f]]
},[821,466,-146],.42)
const tail=[[837,476,-216,0,0],[891,505,-194,31,37],[947,541,-157,26,42],[989,567,-48,33,45],[986,597,-16,40,55],[954,619,30,45,57],[907,631,67,49,58],[865,636,86,52,56],[821,642,98,51,54],[787,646,105,36,36],[765,649,112,1,1]]
const tuv=[[849,417,9],[920,422,21],[966,452,28],[976,503,34],[948,546,36],[910,578,40],[862,602,46],[826,630,49],[785,657,43],[754,683,25],[733,705,4]]
sweep('Tail',tail,249,183,(t,s,f,p)=>{
 const [u,v,r]=curve(tuv,t)
 const hair=tex(2,u+r*s*clip(1.25-t*1.45),v+s*r*clip((t-.24)*3))
 const tinting=.72+.10*f-.11*s-.17*clip((t-.79)*5)-.23*exp(-((t-.27)**2)/.025)+.09*cos(t*30+1.2*s)
 const gray=(hair[0]+hair[1]+hair[2])/3
 const fine=tex(3,422-184*t+8*s,442+75*s)
 const l=gray*tinting+.29*(fine[1]-112)
 return [tint([l*.992,l,l*1.02],.92+.13*rnd()),[23*cos(t*PI)-6,23*s+9,18*f]]
},[855,445,-235],.74)
gltf.buffers=[{byteLength:offset}]
let json=Buffer.from(JSON.stringify(gltf));json=Buffer.concat([json,Buffer.alloc((-json.length)&3,32)])
const header=Buffer.alloc(20),bin=Buffer.alloc(8)
header.write('glTF');header.writeUInt32LE(2,4); header.writeUInt32LE(28+json.length+offset,8); header.writeUInt32LE(json.length,12);header.write('JSON',16)
bin.writeUInt32LE(offset);bin.write('BIN',4)
fs.writeFileSync('work/cat.glb',Buffer.concat([header,json,bin,...chunks]))
console.log('mesh count:',gltf.nodes.length,'triangles:',total,'bytes:',offset)

import {makeLids} from './Lids.mjs'
makeLids({curve,hprofile,eyes,tex,faceZ,tint,lerp,clip,linear})
