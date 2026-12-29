import fs from 'node:fs'
const points=JSON.parse(fs.readFileSync('work/cat/9.json','utf8')).flatMap(({poses,width,height,seconds})=>{
 if(poses.length!==1)return []
 const {left_eye:a,right_eye:b,nose:n}=poses[0]
 if (!a||!b||!n||Math.min(a.confidence,b.confidence,n.confidence)<.45)return []
 const dx=a.x-b.x, dy=(a.y-b.y)*height/width
 if(dx<.03)return []
 const angle=Math.atan2(dy,dx)
 const x=(n.x-(a.x+b.x)/2),y=(n.y-(a.y+b.y)/2)*height/width
 return [[seconds,angle,(x*dx+y*dy)/(dx*dx+dy*dy),(y*dx-x*dy)/(dx*dx+dy*dy)]]
})
const count=points.length
if(count<8)throw Error('Not enough facial keypoints')
const avg=[1,2,3].map(j=>points.reduce((a,p)=>a+p[j]/count,0))
const smoothed=points.map((p,i)=>[p[0],...avg.map((x,j)=>{
 const val=[1,3,5,3,1].reduce((r,w,q)=>r+w*points[(i+q-2+count)%count][j+1]/13,0)-x
 return +val.toFixed(6)
})])
fs.writeFileSync('work/Motion.json',JSON.stringify(smoothed))
