// node render.mjs stills music.json out.png beat1 beat2 ...   |   node render.mjs movie music.json out.mp4 [workers]
// Drives headless Chrome frame by frame. Needs Google Chrome and ffmpeg; no packages.
import {spawn,execFileSync} from 'node:child_process';import {mkdtempSync,readFileSync,rmSync,writeFileSync} from 'node:fs';import {tmpdir} from 'node:os';import {join,dirname} from 'node:path';import {fileURLToPath,pathToFileURL} from 'node:url';
const here=dirname(fileURLToPath(import.meta.url)),FPS=60,[mode,json,out,...rest]=process.argv.slice(2),MUSIC=readFileSync(json,'utf8'),{bpm,beats}=JSON.parse(MUSIC),DUR=beats*60/bpm,tmp=mkdtempSync(join(tmpdir(),'tpfilm-'));
const url=pathToFileURL(join(here,'film.html')).href;
const chrome=spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',['--headless=new','--remote-debugging-port=0',`--user-data-dir=${tmp}/p`,'--hide-scrollbars','--no-first-run','--force-color-profile=srgb','--allow-file-access-from-files','about:blank'],{stdio:['ignore','ignore','pipe']});
const ws=await new Promise(r=>{let s='';chrome.stderr.on('data',d=>{s+=d;const m=s.match(/ws:\/\/\S+/);if(m)r(m[0])})});
const sock=new WebSocket(ws);await new Promise(r=>sock.onopen=r);let id=0;const wait=new Map();
sock.onmessage=e=>{const m=JSON.parse(e.data);if(m.id){const [a,b]=wait.get(m.id);wait.delete(m.id);m.error?b(Error(m.error.message)):a(m.result)}};
const call=(method,params={},sessionId)=>new Promise((a,b)=>{wait.set(++id,[a,b]);sock.send(JSON.stringify({id,method,params,sessionId}))});
async function page(){const {browserContextId}=await call('Target.createBrowserContext');const {targetId}=await call('Target.createTarget',{url:'about:blank',browserContextId,width:1920,height:1080});const {sessionId:s}=await call('Target.attachToTarget',{targetId,flatten:true});
 await call('Emulation.setDeviceMetricsOverride',{width:1920,height:1080,deviceScaleFactor:1,mobile:false},s);await call('Page.navigate',{url},s);
 const ev=async x=>{const r=await call('Runtime.evaluate',{expression:x,awaitPromise:true,returnByValue:true},s);if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));return r.result.value};
 for(let i=0;i<100&&!(await ev('!!window.ready'));i++)await new Promise(r=>setTimeout(r,50));await ev('ready.then(()=>1)');await ev(`load(${MUSIC}),1`);
 return{ev,shot:async(t,o={format:'png',optimizeForSpeed:true})=>{await ev(`seek(${t})`);return Buffer.from((await call('Page.captureScreenshot',o,s)).data,'base64')}}}
try{
 if(mode=='stills'){const p=await page();let i=0;for(const t of rest)writeFileSync(join(tmp,`s${String(i++).padStart(3,'0')}.jpg`),await p.shot(+t*60/bpm,{format:'jpeg',quality:92}));
  execFileSync('ffmpeg',['-v','error','-y','-i',join(tmp,'s%03d.jpg'),'-vf',`scale=480:-1,tile=5x${Math.ceil(rest.length/5)}:padding=6`,'-frames:v','1',out])}
 else{const n=+(rest[0]||6),f0=0,f1=Math.round(DUR*FPS),step=Math.ceil((f1-f0)/n);
  const segs=await Promise.all([...Array(n).keys()].map(async i=>{const p=await page(),f=join(tmp,`v${i}.mp4`),a=f0+i*step,b=Math.min(f1,a+step);
   const ff=spawn('ffmpeg',['-v','error','-y','-f','image2pipe','-framerate','60','-c:v','png','-i','-','-vf','scale=out_color_matrix=bt709:out_range=tv,format=yuv420p','-c:v','libx264','-threads','2','-preset','medium','-crf','15','-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709',f],{stdio:['pipe','inherit','inherit']});
   for(let k=a;k<b;k++){const buf=await p.shot(k/FPS);if(!ff.stdin.write(buf))await new Promise(r=>ff.stdin.once('drain',r))}
   ff.stdin.end();await new Promise(r=>ff.on('close',r));return f}));
  writeFileSync(join(tmp,'l.txt'),segs.map(f=>`file '${f}'`).join('\n'));execFileSync('ffmpeg',['-v','error','-y','-f','concat','-safe','0','-i',join(tmp,'l.txt'),'-c','copy',out])}
}finally{sock.close();const gone=new Promise(r=>chrome.exitCode===null&&chrome.signalCode===null?chrome.on('exit',r):r());chrome.kill();await Promise.race([gone,new Promise(r=>setTimeout(r,3000))]);chrome.kill('SIGKILL');rmSync(tmp,{recursive:true,force:true,maxRetries:5,retryDelay:200})}
process.exit(0);
