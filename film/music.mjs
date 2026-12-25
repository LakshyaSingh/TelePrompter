// node music.mjs <track> out.wav out.json   Cuts a song to the film's beats and measures it so the graphics can move to it.
import {execFileSync} from 'node:child_process';import {writeFileSync} from 'node:fs';import {dirname,join} from 'node:path';import {fileURLToPath} from 'node:url';
export const BEATS=62;
// zero: seconds to the first downbeat. cuts: [film beat, song bar], all on section starts.
export const TRACKS={
 boulevard:{bpm:108,zero:.486,cuts:[[0,0],[8,8],[24,28],[32,36],[40,64]]},
 pool:{bpm:129,zero:.04,cuts:[[0,0],[8,8],[24,24],[32,32],[40,68]]},
 horizons:{bpm:123,zero:.018,cuts:[[0,0],[8,24],[24,56],[32,72],[40,92]]}};
if(process.argv[1]===fileURLToPath(import.meta.url)){
const [,,name,wav,json]=process.argv,T=TRACKS[name],SR=48000,beat=60/T.bpm,N=Math.round(BEATS*beat*SR),here=dirname(fileURLToPath(import.meta.url));
const raw=execFileSync('ffmpeg',['-v','error','-i',join(here,'music',name+'.mp3'),'-ac','2','-ar',''+SR,'-f','f32le','-'],{maxBuffer:1<<30}),src=new Float32Array(raw.buffer,raw.byteOffset,raw.length>>2),out=new Float32Array(N*2),X=Math.round(.008*SR),LEAD=Math.round(.006*SR);
T.cuts.forEach(([at,bar],k)=>{const a=Math.round(at*beat*SR)-LEAD,b=Math.round((T.cuts[k+1]?.[0]??BEATS)*beat*SR)-LEAD+X,s=Math.round((T.zero+bar*4*beat)*SR)-LEAD;
 for(let i=Math.max(0,a);i<Math.min(N,b);i++){const g=Math.min(1,k?(i-a)/X:1,(b-i)/X),j=(s+i-a)*2;for(let c=0;c<2;c++)out[i*2+c]+=(src[j+c]||0)*g}});
// a real pause: nothing between beat 5.5 and the drop. Then a clean ending.
const q0=5.5*beat*SR,q1=8*beat*SR-LEAD-X,end=N-.05*SR;for(let i=0;i<N;i++){let g=1;if(i>q0&&i<q1)g=Math.max(0,1-(i-q0)/(.09*SR));g*=Math.min(1,Math.max(0,(end-i)/(2.5*beat*SR)));out[i*2]*=g;out[i*2+1]*=g}
const buf=Buffer.alloc(44+N*8);buf.write('RIFF');buf.writeUInt32LE(36+N*8,4);buf.write('WAVEfmt ',8);buf.writeUInt32LE(16,16);buf.writeUInt16LE(3,20);buf.writeUInt16LE(2,22);buf.writeUInt32LE(SR,24);buf.writeUInt32LE(SR*8,28);buf.writeUInt16LE(8,32);buf.writeUInt16LE(32,34);buf.write('data',36);buf.writeUInt32LE(N*8,40);Buffer.from(out.buffer).copy(buf,44);writeFileSync(wav,buf);
// 16 frequency bands, 60 times a second, each scaled to its own range
const B=16,F=2048,frames=Math.ceil(N/SR*60),M=Array.from({length:B},()=>new Float32Array(frames)),w=Float32Array.from({length:F},(_,i)=>.5-.5*Math.cos(2*Math.PI*i/F));
const re=new Float64Array(F),im=new Float64Array(F);function fft(){for(let i=1,j=0;i<F;i++){let b=F>>1;for(;j&b;b>>=1)j^=b;j^=b;if(i<j)[re[i],re[j]]=[re[j],re[i]]}im.fill(0);for(let l=2;l<=F;l<<=1){const a=-2*Math.PI/l;for(let i=0;i<F;i+=l)for(let k=0;k<l/2;k++){const c=Math.cos(a*k),s=Math.sin(a*k),p=i+k,q=p+l/2,x=re[q]*c-im[q]*s,y=re[q]*s+im[q]*c;re[q]=re[p]-x;im[q]=im[p]-y;re[p]+=x;im[p]+=y}}}
for(let f=0;f<frames;f++){const c=Math.round(f/60*SR);for(let i=0;i<F;i++){const j=c-F/2+i;re[i]=j>=0&&j<N?(out[j*2]+out[j*2+1])*w[i]:0}fft();for(let k=0;k<B;k++){const a=45*(11000/45)**(k/B)*F/SR,b=45*(11000/45)**((k+1)/B)*F/SR;let s=0,n=0;for(let i=Math.max(1,Math.floor(a));i<=Math.max(Math.floor(a),Math.ceil(b)-1);i++){s+=re[i]**2+im[i]**2;n++}M[k][f]=10*Math.log10(s/n+1e-6)}}
const bands=M.map(r=>{const s=[...r].sort((a,b)=>a-b),hi=s[Math.floor(s.length*.97)],lo=hi-26;let y=0;return[...r].map(v=>{const x=Math.min(1,Math.max(0,(v-lo)/(hi-lo)));y=x>y?y+(x-y)*.8:y+(x-y)*.2;return+y.toFixed(3)})});
writeFileSync(json,JSON.stringify({name,bpm:T.bpm,beats:BEATS,bands}));}
