// Source-filter style chirrup with a short attack and a falling fundamental.
import fs from 'node:fs'
const rate=44100,n=Math.floor(rate*.76),b=Buffer.alloc(44+n*2)
b.write('RIFF');b.writeUInt32LE(b.length-8,4);b.write('WAVEfmt ',8)
b.writeUInt32LE(16,16);b.writeUInt16LE(1,20);b.writeUInt16LE(1,22)
b.writeUInt32LE(rate,24);b.writeUInt32LE(rate*2,28);b.writeUInt16LE(2,32);b.writeUInt16LE(16,34);b.write('data',36);b.writeUInt32LE(n*2,40)
let ph=0,seed=31
const exp=(v,c,s)=>Math.exp(-(((v-c)/s)**2))
for(let i=0;i<n;i++){
 let t=i/n;
 seed=(1664525*seed+1013904223)>>>0
 const f=465+298*exp(t,.37,.25)-157*t+7*Math.sin(t*42)+9*(seed/4294967296-.5)
 ph+=f/rate*Math.PI*2
 const env=Math.min(1,t*10)*Math.min(1,(1-t)*4)*(.29+.69*exp(t,.455,.35))
 let value=0
 for(let k=1;k<15;k++){
  const level=(.44/k+exp(f*k,730+500*exp(t,.45,.24),470)*.56+exp(f*k,2950-1900*t,435)*.34+exp(f*k,4350,600)*.11)
  value+=level*Math.sin(k*ph+.04*k*k)
 }
 b.writeInt16LE(Math.round(21000*env*Math.tanh(value*.92)),44+i*2)
}
fs.writeFileSync('work/Chirp.wav',b)
