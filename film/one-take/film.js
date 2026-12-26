// The whole film is a pure function of time. frame(f) averages many exact moments and lens positions,
// so motion blur and depth of field are real, not filters.
import * as THREE from 'three';
import { BPM, BEATS, FREEZE, APP, LINE, WAITS, WALL, ISLE, FILL } from './script.js';
const { Vector3: V3, Matrix4: M4 } = THREE, v = (x = 0, y = 0, z = 0) => new V3(x, y, z);
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), mix = (a, b, t) => a + (b - a) * t;
const sm = (x, a = 0, b = 1) => { x = clamp((x - a) / (b - a)); return x * x * (3 - 2 * x); }, smr = (x, a = 0, b = 1) => { x = clamp((x - a) / (b - a)); return x * x * x * (x * (x * 6 - 15) + 10); };
const out = x => 1 - (1 - clamp(x)) ** 4, inn = x => clamp(x) ** 3;
const spring = (x, d = 7, w = 9) => x <= 0 ? 0 : 1 - Math.exp(-d * x) * (Math.cos(w * x) + d / w * Math.sin(w * x));
let seed = 7; const rnd = () => { seed = seed + 0x6D2B79F5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
const FONT = '-apple-system,BlinkMacSystemFont,system-ui,sans-serif', INK = v(.86, .93, .95), TEAL = v(.055, .56, .75);
const NOISE = `float h1(float n){return fract(sin(n*127.1)*43758.5453);}float h2(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float vn(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h2(i),h2(i+vec2(1,0)),f.x),mix(h2(i+vec2(0,1)),h2(i+vec2(1,1)),f.x),f.y);}`;

export async function start(canvas, W, H) {
  const R = new THREE.WebGLRenderer({ canvas, antialias: false, alpha: false, preserveDrawingBuffer: true, powerPreference: 'high-performance' });
  R.outputColorSpace = THREE.LinearSRGBColorSpace; R.setPixelRatio(1); R.setSize(W, H, false); R.autoClear = false; R.setTransparentSort((a, b) => a.renderOrder - b.renderOrder || a.id - b.id);
  const gl = R.getContext(); gl.getExtension('EXT_float_blend');
  const RT = (w, h, o = {}) => new THREE.WebGLRenderTarget(w, h, { type: THREE.HalfFloatType, depthBuffer: false, ...o });
  const one = RT(W, H), acc = RT(W, H, { type: THREE.FloatType }), back = RT(W >> 1, H >> 1);
  const U = { uW: { value: new M4() }, uMir: { value: 0 }, uFloor: { value: -3.1 }, uJ: { value: new THREE.Vector2() }, uE: { value: 0 }, uT: { value: 0 }, uRes: { value: new THREE.Vector2(W, H) }, uTeal: { value: TEAL }, uInk: { value: INK } };
  const MIR = `uniform mat4 uW;uniform float uMir,uFloor;uniform vec2 uJ;varying float vM;
  vec4 place(vec3 p){vM=1.;if(uMir>.5){float h=max(0.,p.y-uFloor);vM=.42*exp(-h*.42);p.y=2.*uFloor-p.y;p.xz+=uJ*h*.16;p.y+=uJ.x*h*.10;}return viewMatrix*uW*vec4(p,1.);}`;
  const mat = o => new THREE.ShaderMaterial({ transparent: true, depthTest: false, depthWrite: false, side: THREE.DoubleSide, blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor, ...o, uniforms: { ...U, ...o.uniforms } });
  const quad = new THREE.PlaneGeometry(1, 1), full = new THREE.PlaneGeometry(2, 2), FS = `varying vec2 v;void main(){v=uv;gl_Position=vec4(position.xy,0.,1.);}`;
  const nocull = o => (o.frustumCulled = false, o);

  // ---------- words ----------
  const cv = document.createElement('canvas'), cx = cv.getContext('2d', { willReadFrequently: true }), cache = new Map();
  function type(text, px, weight = 700, track = -.032) { // one-channel texture, exact em metrics
    const key = text + px + weight + track; if (cache.has(key)) return cache.get(key);
    const font = `${weight} ${px}px ${FONT}`; cx.font = font; cx.letterSpacing = track * px + 'px'; const adv = cx.measureText(text).width, pad = Math.ceil(px * .14), w = Math.ceil(adv + pad * 2), h = Math.ceil(px * 1.4);
    cv.width = w; cv.height = h; cx.font = font; cx.letterSpacing = track * px + 'px'; cx.fillStyle = '#fff'; cx.textBaseline = 'alphabetic'; cx.fillText(text, pad, px * 1.03);
    const d = cx.getImageData(0, 0, w, h).data, a = new Uint8Array(w * h); for (let i = 0; i < a.length; i++) a[i] = d[i * 4 + 3];
    const t = new THREE.DataTexture(a, w, h, THREE.RedFormat); t.unpackAlignment = 1; t.generateMipmaps = true; t.minFilter = THREE.LinearMipmapLinearFilter; t.magFilter = THREE.LinearFilter; t.anisotropy = 16; t.needsUpdate = true;
    const r = { t, a, w, h, px, pad, adv: adv / px, qw: w / px, qh: h / px, base: 1.03 }; cache.set(key, r); return r;
  }
  const wordMat = () => mat({ uniforms: { uMap: { value: null }, uA: { value: 1 }, uC: { value: v(1, 1, 1) }, uBurn: { value: 0 }, uSeed: { value: 0 }, uClip: { value: new THREE.Vector4(-1e9, 1e9, 1, 0) } },
    vertexShader: `${MIR} varying vec2 v;varying float vY;void main(){v=vec2(uv.x,1.-uv.y);vec4 p=modelMatrix*vec4(position,1.);vY=p.y;gl_Position=projectionMatrix*place(p.xyz);}`,
    fragmentShader: `${NOISE} uniform sampler2D uMap;uniform float uA,uBurn,uSeed;uniform vec3 uC,uTeal;uniform vec4 uClip;varying vec2 v;varying float vM,vY;
    void main(){float a=texture2D(uMap,v).r*uA*vM;if(uClip.w>.5)a*=smoothstep(uClip.x,uClip.x+uClip.z,vY)*(1.-smoothstep(uClip.y-uClip.z,uClip.y,vY));vec3 c=uC;
    if(uBurn>0.){float k=uBurn*2.1-v.x*.95-vn(v*vec2(13.,7.)+uSeed)*.75;float gone=smoothstep(0.,.1,k),e=smoothstep(-.32,0.,k)*(1.-gone);c=mix(c,uTeal*4.5,e);a*=1.-gone;}
    if(a<.002)discard;gl_FragColor=vec4(c*a,a);}` });
  function word(text, px, scene, weight, track) { const y = type(text, px, weight, track), m = nocull(new THREE.Mesh(quad, wordMat())); m.material.uniforms.uMap.value = y.t; m.material.uniforms.uSeed.value = rnd() * 50; m.matrixAutoUpdate = false; m.y = y; scene.add(m); m.u = m.material.uniforms; return m; }
  // baseline-left origin o, axes X (reading direction) and Y, em size s, optional growth about the centre
  const tmpM = new M4(), Z = v(); function put(m, o, X, Y, s, g = 1, zoff = 0) { const { qw, qh, adv } = m.y; Z.crossVectors(X, Y); const c = o.clone().addScaledVector(X, adv / 2 * s).addScaledVector(Y, (qh / 2 - (qh - m.y.base)) * s).addScaledVector(Z, zoff); m.matrix.makeBasis(X.clone().multiplyScalar(qw * s * g), Y.clone().multiplyScalar(qh * s * g), Z).setPosition(c); m.matrixWorld.copy(m.matrix); m.matrixWorldNeedsUpdate = false; return m; }
  const lay = (words, px, scene, weight, track, gap = .25) => { let x = 0; const r = words.map(o => { const m = word(o.w, px, scene, weight, track), q = { ...o, m, x }; x += m.y.adv + gap; return q; }); r.width = x - gap; return r; };

  // ---------- the line ----------
  const A = new THREE.Scene(), path = s => v(s, 1.2 * Math.sin(s * .11) + .4 * Math.sin(s * .23 + 1), 6.5 * Math.sin(s * .075));
  const PATH = `vec3 path(float s){return vec3(s,1.2*sin(s*.11)+.4*sin(s*.23+1.),6.5*sin(s*.075));}`;
  const fr = s => { const T = path(s + .05).sub(path(s - .05)).normalize(), N = v().crossVectors(T, v(0, 1, 0)).normalize(), B = v().crossVectors(N, T); return { p: path(s), T, N, B }; };
  { let s = 0; LINE.forEach((o, i) => { o.m = word(o.w, i > 18 ? 900 : 640, A); o.s = s; o.c = s + o.m.y.adv / 2; o.f = fr(o.c); o.end = (LINE[i + 1]?.t ?? 33.8); s += o.m.y.adv + (/[.,]$/.test(o.w) ? .75 : .28); }); }
  const stop = LINE.at(-1), O = stop.f.p.clone().addScaledVector(stop.f.B, .2);
  // where the reader is, smoothed so the camera never steps
  const STEP = .05, tab = []; { const key = [[-9, LINE[0].c - 1.6], [14.5, LINE[0].c - .3], ...LINE.map(o => [o.t + .12, o.c]), [200, stop.c]], raw = []; for (let t = 0; t < 60; t += STEP) { let i = 0; while (key[i + 1][0] < t) i++; raw.push(mix(key[i][1], key[i + 1][1], (t - key[i][0]) / (key[i + 1][0] - key[i][0]))); }
    raw.forEach((_, i) => { let a = 0, w = 0; for (let k = -30; k <= 30; k++) { const g = Math.exp(-((k * STEP) ** 2) / .32), j = clamp(i + k, 0, raw.length - 1); a += raw[j] * g; w += g; } tab.push(a / w); }); }
  const sAt = t => { const f = clamp(t / STEP, 0, tab.length - 2), i = f | 0; return mix(tab[i], tab[i + 1], f - i); };
  // the film's own clock for light and dust: it stops when you stop
  const fxClock = t => t < FREEZE[0] ? t : t < FREEZE[1] ? FREEZE[0] + .32 * (1 - Math.exp(-(t - FREEZE[0]) / .32)) + (t - FREEZE[0]) * .01 : t - FREEZE[1] + FREEZE[0] + .38;

  // dust: a waveform that turns into words, words that turn into light
  let dust; {
    const per = 5200, extra = 26000, pos = [], w = [], q = [];
    LINE.forEach((o, i) => { const y = o.m.y, on = []; for (let k = 0; k < y.a.length; k += 7) if (y.a[k] > 128) on.push(k); const last = i === LINE.length - 1, n = Math.round(per * clamp(y.adv / 2.2, .35, 1.6) * (last ? 6 : 1)); for (let j = 0; j < n; j++) { const k = on[rnd() * on.length | 0], x = k % y.w, yy = k / y.w | 0; pos.push(o.s + (x - y.pad) / y.px, y.base - yy / y.px, 0); w.push(o.t, x / y.w, last ? 1 : 0, o.end); q.push(rnd(), rnd(), rnd(), rnd()); } });
    for (let j = 0; j < extra; j++) { pos.push(mix(-26, 8, rnd()), 0, 0); w.push(999, 0, 0, 999); q.push(rnd(), rnd(), rnd(), rnd()); }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.setAttribute('aW', new THREE.Float32BufferAttribute(w, 4)); g.setAttribute('aQ', new THREE.Float32BufferAttribute(q, 4));
    dust = nocull(new THREE.Points(g, mat({ blendDst: THREE.OneFactor, uniforms: { uGo: { value: 0 }, uC0: { value: v() } }, vertexShader: `${MIR}${PATH} attribute vec4 aW,aQ;uniform float uE,uT,uGo;uniform vec2 uRes;uniform vec3 uC0;varying float vA,vH;
      void main(){float s=position.x,t=uE-aW.x;bool amb=aW.x>900.;vec3 T=normalize(path(s+.05)-path(s-.05)),N=normalize(cross(T,vec3(0,1,0))),B=cross(N,T);
      float strand=floor(aQ.x*11.)/10.*2.-1.;float env=.3+.7*pow(sin(s*.21+uE*.3)*.5+.5,1.5);
      float wy=1.25*env*strand*(sin(s*1.25-uE*1.1+strand*.7)+.55*sin(s*2.35+uE*.7)+.28*sin(s*4.9-uE*1.6))+(aQ.y-.5)*.02;
      float form=amb?0.:smoothstep(-7.,-3.9,t+(aQ.z-.5)*1.6);float e=form*(1.-form)*4.;
      float b0=uE-(aW.w+.02+aW.y*mix(.55,.35,aW.z));float life=mix(3.2,6.,aW.z);float b=clamp(b0/life,0.,1.);
      vec3 p=path(s+e*sin(aQ.w*30.+s)*.5)+B*mix(wy,position.y,form)+N*(mix(strand*.7*sin(s*.6+uE*.3),0.,form)+e*(aQ.x-.5)*2.4);
      if(!amb&&b>0.){float qq=1.-exp(-mix(4.,7.,aW.z)*b);vec3 d=vec3(aQ.x-.32,aQ.y-.40,aQ.z*1.15-.35)*mix(vec3(2.6,2.7,3.2),vec3(0.),aW.z)*(.25+aQ.w*aQ.w*1.5);
        if(aW.z>.5){float far=pow(aQ.w,3.);d=vec3((aW.y-.5)*3.6,(position.y-.34)*2.6,0.)*(.7+.6*aQ.y)+(aQ.xyz-vec3(.5,.42,.5))*vec3(.7+10.*far,.5+7.*far,1.6+10.*far);}
        d+=vec3(sin(position.y*5.+aQ.w*6.),cos(s*4.+aQ.z*6.),sin(s*3.+aQ.x*6.))*.5;p+=(T*d.x+B*d.y+N*d.z)*qq;p.y+=b*b*1.1*(1.-aW.z);}
      if(uGo>0.){vec3 r=p-uC0;p+=normalize(r+1e-3)*uGo*(8.+30.*aQ.w);}
      vec4 mv=place(p);float dist=max(-mv.z,.01);
      float pre=amb?1.:1.-smoothstep(-4.2,-2.8,t);float fly=amb?0.:smoothstep(0.,.015,b)*pow(1.-b,mix(1.4,.5,aW.z))*(1.-smoothstep(.55,1.,uGo));
      vA=max(pre*mix(.7,.55,form)*(.3+.7*aQ.w),fly);if(amb)vA*=smoothstep(-26.,-16.,s)*(1.-smoothstep(2.,8.,s))*(1.-smoothstep(17.,21.,uE));
      vA*=smoothstep(.15,.7,dist)*(1.-smoothstep(34.,70.,dist));vH=max(fly*(.55+3.2*pow(aQ.y,6.))*(1.-.45*aW.z),pre*(.35+.4*(1.-abs(strand))));
      float sz=.010+.030*pow(aQ.w,5.);float px=sz*projectionMatrix[1][1]*uRes.y*.5/dist;float mn=uRes.y/900.;if(px<mn){vA*=pow(px/mn,1.4);px=mn;}gl_PointSize=min(px,uRes.y*.05);vA*=vM;
      gl_Position=projectionMatrix*mv;if(vA<.003||mv.z>-.02)gl_Position=vec4(2.,2.,2.,1.);}`,
      fragmentShader: `uniform vec3 uInk,uTeal;varying float vA,vH;void main(){float d=length(gl_PointCoord-.5);float a=smoothstep(.5,.28,d)*vA;gl_FragColor=vec4(mix(uInk*.55,mix(uTeal*1.5,vec3(.75,.97,1.)*2.,smoothstep(1.2,3.,vH)),clamp(vH,0.,1.))*a,a);}` })));
    A.add(dust); }
  const waits = lay(WAITS, 900, A);

  // ---------- the app, as an object you can fly into ----------
  const box = (scene, extra = '') => { const m = nocull(new THREE.Mesh(quad, mat({ uniforms: { uS: { value: new THREE.Vector4(1, 1, .1, .1) }, uA: { value: 1 }, uCa: { value: v() }, uCb: { value: v() }, uRim: { value: .1 } }, vertexShader: `${MIR} varying vec2 v;uniform vec4 uS;void main(){v=(uv-.5)*uS.xy*1.02;vec4 p=modelMatrix*vec4(position.xy*uS.xy*1.02,0.,1.);gl_Position=projectionMatrix*place(p.xyz);}`,
    fragmentShader: `uniform vec4 uS;uniform float uA,uRim;uniform vec3 uCa,uCb;varying vec2 v;varying float vM;float sd(vec2 p,vec2 b,float r){vec2 q=abs(p)-b+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}
    void main(){float r=v.y>0.?uS.w:uS.z;float d=sd(v,uS.xy*.5,r);float w=max(fwidth(d),1e-5);float a=smoothstep(w*.5,-w*.5,d);vec3 c=mix(uCb,uCa,clamp(v.y/uS.y+.5,0.,1.));c+=uRim*smoothstep(uS.y*.006+w,0.,abs(d+uS.y*.003))*vec3(.8,.95,1.);${extra}a*=uA*vM;if(a<.002)discard;gl_FragColor=vec4(c*a,a);}` }))); m.matrixAutoUpdate = false; m.u = m.material.uniforms; scene.add(m); return m; };
  const ICONS = ['M4 4l8 8M12 4l-8 8', 'M1.5 8S4 3.8 8 3.8 14.5 8 14.5 8 12 12.2 8 12.2 1.5 8 1.5 8zM2.5 2.5l11 11M9.8 8a1.8 1.8 0 1 1-3.6 0a1.8 1.8 0 1 1 3.6 0', 'M9.5 6.5L13 3M13 6V3h-3M6.5 9.5L3 13M3 10v3h3', 'M8.5 3H4.5A1.5 1.5 0 0 0 3 4.5v7A1.5 1.5 0 0 0 4.5 13h7a1.5 1.5 0 0 0 1.5-1.5v-4M7 9l6-6', 'M4 5.5A5 5 0 1 1 3 8.5M4 2.5v3h3', 'M6 4a2 2 0 0 1 4 0v3.500a2 2 0 0 1-4 0zM3.8 7.5a4.2 4.2 0 0 0 8.4 0M8 11.7V14'];
  function picture(w, h, draw, scene, mir = true) { const c = document.createElement('canvas'); c.width = w; c.height = h; draw(c.getContext('2d'), w, h); const t = new THREE.CanvasTexture(c); t.anisotropy = 16; t.generateMipmaps = true; t.minFilter = THREE.LinearMipmapLinearFilter; t.premultiplyAlpha = true;
    const m = nocull(new THREE.Mesh(quad, mat({ uniforms: { uMap: { value: t }, uA: { value: 1 } }, vertexShader: `${MIR} varying vec2 v;void main(){v=uv;gl_Position=projectionMatrix*place((modelMatrix*vec4(position,1.)).xyz);}`, fragmentShader: `uniform sampler2D uMap;uniform float uA;varying vec2 v;varying float vM;void main(){vec4 s=texture2D(uMap,v);vec3 c=s.a>0.?pow(s.rgb/s.a,vec3(2.2)):vec3(0.);float a=s.a*uA*vM;if(a<.002)discard;gl_FragColor=vec4(c*a,a);}` }))); m.matrixAutoUpdate = false; m.u = m.material.uniforms; scene.add(m); return m; }
  const dock = (g, w, h) => { const k = h / 32; for (let i = 0; i < 6; i++) { const x = w / 2 + (i - 2.5) * 36 * k; g.fillStyle = '#ffffff1f'; g.beginPath(); g.arc(x, h / 2, 15 * k, 0, 7); g.fill(); g.save(); g.translate(x - 7.5 * k, h / 2 - 7.5 * k); g.scale(15 / 16 * k, 15 / 16 * k); g.strokeStyle = '#fff'; g.lineWidth = 1.5; g.lineCap = g.lineJoin = 'round'; g.stroke(new Path2D(ICONS[i])); g.restore(); } };
  const place = (m, o, X, Y, w = 1, h = 1) => { m.matrix.makeBasis(X.clone().multiplyScalar(w), Y.clone().multiplyScalar(h), v().crossVectors(X, Y)).setPosition(o); m.matrixWorld.copy(m.matrix); };
  function prompter(scene, lines, u, wpt, hpt, fpt, lead) { // u: world units per point
    const P = { bg: box(scene), dock: picture(1920, 128, dock, scene), track: box(scene), fill: box(scene), lv: [0, 1, 2, 3, 4].map(() => box(scene)), lines: lines.map(l => lay(l, 420, scene, 600, -.018, .255)) }, n = lines.flat().length;
    // the app's own scroll: every word moves the page its share of a line, on a critically damped spring
    const marks = []; let q = 0; lines.forEach((l, i) => l.forEach((o, j) => marks.push([o.t, i + (j + 1) / l.length])));
    const target = t => { let y = 0; for (const [a, b] of marks) if (t >= a) y = b; return y; }, sc = []; { let y = 0, vel = 0; const h = .002; for (let t = 0; t < BEATS; t += h / (60 / BPM)) { const w = 4.2; vel += (w * w * (target(t) - y) - 2 * w * vel) * h; y += vel * h; sc.push(y); } } const scr = t => sc[clamp(t * (60 / BPM) / .002 | 0, 0, sc.length - 1)] ?? 0;
    P.show = (t, o, X, Y, a = 1, open = 1, wNow = wpt, hNow = hpt, rTop = 22, hold = 1.05) => { // o: top centre
      const at = (x, y) => o.clone().addScaledVector(X, x * u).addScaledVector(Y, -y * u), on = a > .003;
      for (const m of [P.bg, P.dock, P.track, P.fill, ...P.lv, ...P.lines.flat().map(w => w.m)]) m.visible = on; if (!on) return;
      place(P.bg, at(0, hNow / 2), X, Y); P.bg.u.uS.value.set(wNow * u, hNow * u, Math.min(22, hNow / 2) * u, Math.min(rTop, hNow / 2) * u); P.bg.u.uA.value = a; const c = open;
      place(P.dock, at(0, hNow - 25), X, Y, 480 * u, 32 * u); P.dock.u.uA.value = a * c;
      const L = wNow / 2 - 14, y = scr(t), pr = clamp(marks.filter(m => m[0] <= t).length / n); place(P.track, at(0, hNow - 48), X, Y); P.track.u.uS.value.set(2 * L * u, 2 * u, u, u); P.track.u.uCa.value.set(.05, .055, .06); P.track.u.uCb.value.set(.05, .055, .06); P.track.u.uRim.value = 0; P.track.u.uA.value = a * c;
      const f = Math.max(2, 2 * L * (y / lines.length)); place(P.fill, at(-L + f / 2, hNow - 48), X, Y); P.fill.u.uS.value.set(f * u, 2.4 * u, 1.2 * u, 1.2 * u); P.fill.u.uCa.value.copy(TEAL); P.fill.u.uCb.value.copy(TEAL); P.fill.u.uRim.value = 0; P.fill.u.uA.value = a * c;
      let act = 0; for (const [b] of marks) act = Math.max(act, sm(t, b - .15, b + .02) * (1 - sm(t, b + .25, b + .8))); P.lv.forEach((m, i) => { const h = 3 + act * (7 + 5 * Math.sin(t * 9 + i * 1.9) * Math.cos(t * 5.3 + i)); place(m, at(-L + 2 + i * 5.5, hNow - 25), X, Y); m.u.uS.value.set(3 * u, h * u, 1.5 * u, 1.5 * u); m.u.uCa.value.copy(TEAL); m.u.uCb.value.copy(TEAL); m.u.uRim.value = 0; m.u.uA.value = a * c; });
      const top = 14, roll = Math.max(0, y - hold) * lead; const oy = o.y;
      P.lines.forEach((l, i) => l.forEach(w => { const yy = top + fpt * .98 + i * lead - roll; put(w.m, at(-L + 2 + w.x * fpt, yy), X, Y, fpt * u); const read = sm(t, w.t + .1, w.t + .9), now = sm(t, w.t - .12, w.t + .06) * (1 - sm(t, w.t + .35, w.t + 1)); w.m.u.uA.value = a * c * mix(1, .30, read); w.m.u.uC.value.copy(INK).multiplyScalar(1 + now * .5);
        const cut = yy < top + fpt * .92 ? sm(yy, top + fpt * .2, top + fpt * .9) : 1 - sm(yy, hNow - 66, hNow - 50); w.m.u.uA.value *= cut; })); };
    P.at = at0 => at0; return P; }
  const c0 = LINE[0].c, f0 = fr(c0), a0 = .42, VD = f0.N.clone().multiplyScalar(Math.cos(a0)).addScaledVector(f0.T, -Math.sin(a0)).normalize(); // from the first word toward the camera
  const PX = v().crossVectors(v(0, 1, 0), VD).normalize(), PY = v().crossVectors(VD, PX), PC = f0.p.clone().addScaledVector(f0.B, .3).addScaledVector(VD, 15), pu = 7.6 / 480;
  const app = prompter(A, APP, pu, 480, 236, 33, 45);
  const loud = app.lines[2].at(-1), oh = (() => { cx.font = `600 420px ${FONT}`; cx.letterSpacing = -.018 * 420 + 'px'; return (cx.measureText('l').width + cx.measureText('o').width * .49) / 420; })();

  // ---------- the wall ----------
  const B = new THREE.Scene(), RW = 25, WS = 1.5, GAP = 2.45, rows = 13, wall = [], look = {};
  { const spots = { A: [0, 0], B: [2.25, 3], C: [-1.15, -3], D: [.62, 1] }, lines = {}; for (const k in spots) { const l = WALL[k].map(o => ({ ...o })); let x = 0; l.forEach(o => { o.y = type(o.w, 380, 700); o.x = x; x += o.y.adv + .27; }); l.w = x - .27; lines[k] = l; look[k] = { th: spots[k][0], y: spots[k][1] * GAP }; }
    let n = 0; for (let r = -(rows >> 1); r <= rows >> 1; r++) { const heroes = Object.keys(spots).filter(k => spots[k][1] === r).map(k => ({ k, a: spots[k][0] * RW / WS - lines[k].w / 2, b: spots[k][0] * RW / WS + lines[k].w / 2 })).sort((a, b) => a.a - b.a);
      for (const h of heroes) lines[h.k].forEach(o => wall.push({ y: o.y, x: h.a + o.x, r, t: o.t, k: h.k })); let x = -Math.PI * RW / WS, end = -x; n = (r + 7) * 23 % FILL.length; const starts = FILL.map((w, i) => i).filter(i => !i || /[.?]$/.test(FILL[i - 1])); while (x < end) { const h = heroes.find(h => x < h.b + .3 && x + 5 > h.a); let y = type(FILL[n++ % FILL.length], 150, 700); if (h && x + y.adv + .4 > h.a) { const fit = ['everyone', 'together', 'today', 'again', 'here'].map(w => type(w, 150, 700)).find(y => x + y.adv + .3 < h.a); if (fit) { wall.push({ y: fit, x: h.a - .3 - fit.adv, r, t: null }); } x = h.b + .5; n = starts[(r + 9) % starts.length]; continue; } if (x + y.adv > end) break; wall.push({ y, x, r, t: null }); x += y.adv + .27; } }
    wall.forEach(o => { o.m = nocull(new THREE.Mesh(quad, wordMat())); o.m.matrixAutoUpdate = false; o.m.y = o.y; o.m.u = o.m.material.uniforms; o.m.u.uMap.value = o.y.t; o.q = [rnd(), rnd(), rnd(), rnd()]; o.th = (o.x + o.y.adv / 2) * WS / RW; o.cy = o.r * GAP; B.add(o.m); }); }
  let base = 0; const dir = (th, y = 0) => v(Math.cos(base + th), 0, Math.sin(base + th)).multiplyScalar(RW).setY(y);

  // ---------- the lens, and the Mac it belongs to ----------
  const C = new THREE.Scene(), RL = 1.5, PT = .3; let LC = v(), LX = v(1), LY = v(0, 1), LZ = v(0, 0, 1);
  const lens = nocull(new THREE.Mesh(full, mat({ uniforms: { uR: { value: 0 }, uIris: { value: 0 }, uLook: { value: new THREE.Vector2() }, uFade: { value: 1 } }, vertexShader: `${MIR} varying vec2 v;void main(){v=position.xy*1.04;gl_Position=projectionMatrix*place((modelMatrix*vec4(position.xy*1.04,0.,1.)).xyz);}`,
    fragmentShader: `${NOISE} uniform float uIris,uFade;uniform vec2 uLook;varying vec2 v;const vec3 T=vec3(.27,.784,.886);
    float ring(float r,float a,float w){return smoothstep(w,0.,abs(r-a));}float box(vec2 p,vec2 b,float s){vec2 d=abs(p)-b;return smoothstep(s,-s,max(d.x,d.y));}
    void main(){float r=length(v);float px=fwidth(r)*1.2;float al=smoothstep(1.,1.-px*1.5,r);if(al<=0.)discard;float an=atan(v.y,v.x);vec3 c=vec3(.012,.014,.017);
    float lit=.5+.5*sin(an);float sweep=pow(abs(cos(an-.9)),10.)+.7*pow(abs(cos(an+.75)),16.);float rim=smoothstep(.93,.945,r);
    c+=rim*(vec3(.05,.055,.06)+vec3(.55,.62,.66)*sweep*.55+.18*lit)*(.85+.15*vn(vec2(r*260.,an*3.)));c+=ring(r,.93,.006)*.55*(.25+sweep);c+=ring(r,.985,.008)*.5*(.2+sweep);
    float knurl=smoothstep(.80,.81,r)*(1.-smoothstep(.915,.925,r));c+=knurl*(.018+.10*(.5+.5*sin(an*220.))*(.12+sweep));
    for(int i=0;i<5;i++){float fi=float(i),R=.78-fi*.035;float rr=length(v-uLook*(.02+.02*fi));c+=ring(rr,R,.006)*(.05+.28*sweep)*(1.-fi*.13);}
    vec2 g=v/.76;float gr=length(g);float glass=smoothstep(1.,.985,gr);if(glass>0.){vec3 k=vec3(.004,.007,.010);vec2 q=v-uLook*.13;float R=mix(.06,.40,uIris);float a2=atan(q.y,q.x)+uIris*1.4;float sg=6.28318/9.;float m=mod(a2,sg)-sg*.5;float poly=length(q)*cos(m)/cos(sg*.5);
      float open=smoothstep(R+px,R-px,poly);float bl=.5+.5*sin(a2*4.5+length(q)*16.);k+=(1.-open)*vec3(.030,.040,.046)*(.4+bl)*smoothstep(.66,.3,length(q));k+=ring(poly,R,.006)*vec3(.20,.26,.29);
      vec2 d=v-uLook*.20;k+=open*T*.16*pow(max(0.,1.-abs(length(d)-.22)/.2),1.6);k+=ring(length(d),.15,.012)*open*T*.25;k+=ring(length(d),.23,.006)*open*T*.15;
      k+=pow(gr,5.)*mix(T,vec3(.42,.30,.85),smoothstep(-.6,.8,g.x*.6+g.y*.8))*.34;vec2 n=g*(1.+.55*gr*gr);n.y*=-1.;vec2 lk=uLook*.55;float w1=box(n-vec2(-.34,-.74)-lk,vec2(.42,.14),.03);k+=w1*vec3(.80,.94,1.)*.6;
      vec2 n2=-g*(1.2+.2*gr);k+=box(n2-vec2(-.42,-.62)*.62+lk*.6,vec2(.15,.09),.03)*T*.30;k+=smoothstep(.05,0.,abs(gr-.86))*smoothstep(.35,1.,sin(-an+2.5))*vec3(.45,.72,.8)*.42;c=mix(c,k,glass);}
    al*=uFade;gl_FragColor=vec4(pow(max(c,0.),vec3(1.75))*1.15*al,al);}` }))); lens.matrixAutoUpdate = false;
  const teal = (g, w, h) => { let q = g.createLinearGradient(0, 0, w * .7, h); q.addColorStop(0, '#0a4654'); q.addColorStop(.55, '#062a34'); q.addColorStop(1, '#03161c'); g.fillStyle = q; g.fillRect(0, 0, w, h); q = g.createRadialGradient(w * .22, -h * .1, 0, w * .22, -h * .1, w * .7); q.addColorStop(0, '#2fa9c066'); q.addColorStop(1, '#2fa9c000'); g.fillStyle = q; g.fillRect(0, 0, w, h); q = g.createRadialGradient(w * .95, h * .55, 0, w * .95, h * .55, w * .5); q.addColorStop(0, '#15809566'); q.addColorStop(1, '#15809500'); g.fillStyle = q; g.fillRect(0, 0, w, h); };
  const rr = (g, x, y, w, h, r) => { g.beginPath(); g.roundRect(x, y, w, h, r); };
  const deck = (g, x, y, w, k) => { const h = w * .62; g.save(); g.shadowColor = '#00141c88'; g.shadowBlur = 60 * k; g.shadowOffsetY = 24 * k; g.fillStyle = '#22282b'; rr(g, x, y, w, h, 14 * k); g.fill(); g.restore(); ['#ff5f57', '#febc2e', '#28c840'].forEach((c, i) => { g.fillStyle = c; g.beginPath(); g.arc(x + (20 + i * 20) * k, y + 18 * k, 6 * k, 0, 7); g.fill(); });
    { const q = g.createLinearGradient(x, y, x + w, y + h); q.addColorStop(0, '#10839a'); q.addColorStop(1, '#0a4f60'); g.fillStyle = q; } rr(g, x + 14 * k, y + 36 * k, w - 28 * k, h - 50 * k, 8 * k); g.fill(); g.fillStyle = '#fff'; g.textAlign = 'center'; g.font = `700 ${w * .098}px ${FONT}`; g.letterSpacing = -w * .0035 + 'px'; g.fillText('Three goals', x + w / 2, y + h * .665); g.letterSpacing = '0px'; const b = (w - 28 * k) / 3.5; ['Simple', 'Fast', 'Free'].forEach((s, i) => { const bx = x + w / 2 + (i - 1) * b * 1.08; g.fillStyle = '#ffffff20'; rr(g, bx - b / 2, y + h * .75, b, h * .16, 9 * k); g.fill(); g.fillStyle = '#fff'; g.font = `600 ${w * .036}px ${FONT}`; g.fillText(s, bx, y + h * .845); }); g.textAlign = 'left'; };
  const SW = 1512, SH = 945, scr = (g, w) => { const k = w / SW; teal(g, w, SH * k); g.fillStyle = '#00000030'; g.fillRect(0, 0, w, 33 * k); g.fillStyle = '#fff'; g.font = `700 ${14 * k}px ${FONT}`; let x = 28 * k; ['Keynote', 'File', 'Edit', 'Insert', 'Slide', 'Format'].forEach((s, i) => { g.font = `${i ? 500 : 700} ${14 * k}px ${FONT}`; g.fillText(s, x, 21.5 * k); x += g.measureText(s).width + 20 * k; }); g.textAlign = 'right'; g.fillText('Sat 9:41', w - 24 * k, 21.5 * k); g.textAlign = 'left'; deck(g, (SW / 2 - 280) * k, 100 * k, 560 * k, k); };
  const bez = box(C), bodyEdge = box(C), screen = picture(4536, 2835, (g, w) => scr(g, w), C), notch = box(C), theirs = picture(2100, 2700, (g, w) => { g.save(); g.translate(-(SW / 2 - 350) * 3, 0); scr(g, SW * 3); g.restore(); }, C), tEdge = box(C); theirs.renderOrder = 2; tEdge.renderOrder = 1; bodyEdge.renderOrder = 0; bez.renderOrder = 1; screen.renderOrder = 2; notch.renderOrder = 3;
  const isle = prompter(C, ISLE, PT, 480, 251, 27, 37); for (const m of C.children) if (!m.renderOrder && m !== bodyEdge) m.renderOrder = 4; lens.renderOrder = 9; C.add(lens);
  isle.lines.flat().forEach(w => w.m.renderOrder = 5);
  const you = word('You', 300, C, 600), them = word('Them', 300, C, 600); you.renderOrder = them.renderOrder = 6;

  // ---------- the mark ----------
  const G = new THREE.Scene(), Gd = new THREE.Scene(), marks = new THREE.Group(); G.add(marks); let gdust, quoteGeo; {
    const buf = await (await fetch('quote.bin')).arrayBuffer(), [nv, ni] = new Uint32Array(buf, 0, 2), P = new Int16Array(buf, 8, nv * 4), N = new Int8Array(buf, 8 + nv * 8, nv * 4), pos = new Float32Array(nv * 3), nor = new Float32Array(nv * 3);
    for (let i = 0; i < nv; i++) for (let j = 0; j < 3; j++) { pos[i * 3 + j] = P[i * 4 + j] / 32767 * 1.2; nor[i * 3 + j] = N[i * 4 + j] / 127; }
    const g = quoteGeo = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(pos, 3)); g.setAttribute('normal', new THREE.BufferAttribute(nor, 3)); g.setIndex(new THREE.BufferAttribute(new Uint16Array(buf, 8 + nv * 12, ni), 1));
    [0, 1].forEach(milk => { const m = nocull(new THREE.Mesh(g, new THREE.ShaderMaterial({ transparent: true, depthTest: true, depthWrite: true, blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor, uniforms: { ...U, uBack: { value: back.texture }, uMilk: { value: milk }, uShow: { value: 1 }, uSweep: { value: 0 }, uGrain: { value: 0 } },
      vertexShader: `varying vec3 vN,vV;void main(){vec4 mv=modelViewMatrix*vec4(position,1.);vN=normalMatrix*normal;vV=-mv.xyz;gl_Position=projectionMatrix*mv;}`,
      fragmentShader: `${NOISE} uniform sampler2D uBack;uniform vec2 uRes;uniform float uMilk,uShow,uSweep,uGrain;varying vec3 vN,vV;const vec3 T=vec3(.27,.784,.886);float g1(float x,float w){return exp(-x*x/(w*w));}
      vec3 studio(vec3 r){float top=smoothstep(.45,1.,r.y);float s=g1(r.x+.66-uSweep,.11)*smoothstep(-.75,.25,r.y),s2=g1(r.x-.80-uSweep,.06)*smoothstep(-.9,.1,r.y),low=smoothstep(-.3,-1.,r.y);return vec3(.90,.97,1.)*(top*.75+s*1.6+s2*1.)+T*(.10+low*.55);}
      void main(){vec3 n=normalize(vN),e=normalize(vV);float nv=clamp(dot(n,e),0.,1.);vec2 uv=gl_FragCoord.xy/uRes;float asp=uRes.x/uRes.y,bend=pow(1.-nv,1.35);vec3 c=vec3(0.);float ws=0.;
      for(int i=0;i<12;i++){float f=(float(i)+h2(gl_FragCoord.xy+float(i)*3.1+uGrain))/12.;float a=float(i)*2.4+uGrain;vec2 o=-n.xy*(.05+bend*.42)*(1.+(f-.5)*.24)+vec2(cos(a),sin(a))*sqrt(f)*mix(.0025,.02,uMilk);o.x/=asp;vec3 bg=pow(max(texture2D(uBack,uv+o).rgb,0.),vec3(.4545));vec3 w=clamp(vec3(1.-abs(f*4.-.6),1.-abs(f*4.-2.),1.-abs(f*4.-3.4))+.18,0.,1.);c+=bg*w;ws+=1.;}
      c/=ws*vec3(.30,.34,.30);c*=1.18;vec3 r=reflect(-e,n);float F=.045+.955*pow(1.-nv,4.5);float sh=.5+.5*n.y;vec3 milk=mix(vec3(.60,.79,.83),vec3(.985,1.,1.),smoothstep(.05,.8,sh));
      c=mix(c,mix(T*(.10+.35*sh),milk,uMilk),mix(.12,.70,uMilk)*mix(1.,.72,bend));c+=mix(T,vec3(1.),uMilk*.86)*pow(1.-nv,2.4)*.34;c=mix(c,studio(r),clamp(F*.8+.05,0.,.85));vec3 hv=normalize(e+normalize(vec3(-.45,.85,.6)));c+=pow(max(dot(n,hv),0.),420.)*2.2+pow(max(dot(n,hv),0.),40.)*.12;
      gl_FragColor=vec4(pow(max(c,0.),vec3(2.2))*mix(1.9,1.3,uMilk)*uShow,uShow);}` }))); marks.add(m); });
    // light gathers into the shape of the mark
    const n = 90000, p = [], q = [], nn = []; for (let i = 0; i < n; i++) { const k = rnd() * nv | 0, side = rnd() < .5 ? 0 : 1; p.push(pos[k * 3], pos[k * 3 + 1], pos[k * 3 + 2]); nn.push(side); q.push(rnd(), rnd(), rnd(), rnd()); }
    const d = new THREE.BufferGeometry(); d.setAttribute('position', new THREE.Float32BufferAttribute(p, 3)); d.setAttribute('aS', new THREE.Float32BufferAttribute(nn, 1)); d.setAttribute('aQ', new THREE.Float32BufferAttribute(q, 4));
    gdust = nocull(new THREE.Points(d, mat({ blendDst: THREE.OneFactor, uniforms: { uK: { value: 0 }, uF: { value: 1 }, uM0: { value: new M4() }, uM1: { value: new M4() } }, vertexShader: `attribute float aS;attribute vec4 aQ;uniform float uK,uF,uE;uniform mat4 uM0,uM1;uniform vec2 uRes;varying float vA,vH;void main(){vec3 e=((aS<.5?uM0:uM1)*vec4(position,1.)).xyz;
      float k=clamp(uK*1.5-aQ.w*.5,0.,1.);k=k*k*(3.-2.*k);float an=aQ.x*6.283+(1.-k)*5.;float rad=3.+13.*aQ.y;vec3 s=vec3(cos(an)*rad,sin(an)*rad*.7,(aQ.z-.35)*22.);vec3 p=mix(s,e,k);p+=(1.-k)*k*vec3(sin(aQ.z*20.),cos(aQ.x*20.),0.)*1.5;
      vec4 mv=viewMatrix*vec4(p,1.);float dist=max(-mv.z,.01);vA=uF*smoothstep(0.,.12,uK)*(.25+.75*aQ.z)*smoothstep(.2,1.5,dist);vH=aQ.y;float px=(.012+.03*pow(aQ.w,6.))*projectionMatrix[1][1]*uRes.y*.5/dist;float mn=uRes.y/900.;if(px<mn){vA*=pow(px/mn,1.4);px=mn;}gl_PointSize=min(px,uRes.y*.05);gl_Position=projectionMatrix*mv;if(vA<.003||mv.z>-.05)gl_Position=vec4(2.,2.,2.,1.);}`,
      fragmentShader: `uniform vec3 uTeal;varying float vA,vH;void main(){float a=smoothstep(.5,.28,length(gl_PointCoord-.5))*vA;gl_FragColor=vec4(mix(uTeal*1.3,vec3(.8,.97,1.)*1.6,pow(vH,3.))*a,a);}` }))); Gd.add(gdust); }
  const glow = nocull(new THREE.Mesh(full, mat({ uniforms: { uG: { value: new THREE.Vector4(.5, .5, .5, 0) } }, vertexShader: FS, fragmentShader: `${NOISE} uniform vec4 uG;uniform vec2 uRes;uniform vec3 uTeal;varying vec2 v;void main(){vec2 p=(v-uG.xy)*vec2(uRes.x/uRes.y,1.)/uG.z;float d=length(p*vec2(.8,1.));float g=exp(-d*d*2.1)*.055+exp(-pow(length(p-vec2(.25,-.3))*1.9,2.))*.07;gl_FragColor=vec4(uTeal*g*uG.w,0.);}` })));
  const Gk = new THREE.Scene(); Gk.add(glow); const T = new THREE.Scene(), name = word('TelePrompter', 700, T, 700, -.042), sub = word('Follows your voice. Free for Mac.', 260, T, 500, -.015), url = word('teleprompter-mac.vercel.app', 220, T, 500, -.002), bye = lay('You can stop reading now.'.split(' ').map((w, i) => ({ w, t: 95 + i * .5 })), 300, T, 600, -.02);

  // ---------- air ----------
  const airM = mat({ uniforms: { uInv: { value: new M4() }, uEye: { value: v() }, uAir: { value: 1 }, uLit: { value: 0 } }, vertexShader: `varying vec3 d;uniform mat4 uInv;void main(){vec4 q=uInv*vec4(position.xy,1.,1.);d=q.xyz/q.w;gl_Position=vec4(position.xy,0.,1.);}`, fragmentShader: `varying vec3 d;uniform float uAir,uLit;uniform vec3 uTeal;void main(){vec3 r=normalize(d);float h=abs(r.y);vec3 c=vec3(.0007,.0010,.0012)+uTeal*(.0085*exp(-h*9.)+.0022*exp(-h*2.6))*uAir*(1.+uLit);gl_FragColor=vec4(c,1.);}` });
  const airS = new THREE.Scene(); airS.add(nocull(new THREE.Mesh(full, airM)));

  // ---------- camera ----------
  const cam = new THREE.PerspectiveCamera(36, W / H, .02, 6000), flatCam = new THREE.Camera();
  const lineCam = t => { const s = sAt(t), f = fr(s), fz = clamp((t - FREEZE[0]) / (FREEZE[1] - FREEZE[0])); const a = a0 + (t < 16 ? 0 : (.55 * Math.sin((t - 16) * .30) - .14 * Math.sin((t - 16) * .11)) * sm(t, 16, 18)), orbit = smr(fz, 0, 1) * -1.05, ang = mix(a, .2, sm(t, 31.5, 33.5)) + orbit;
    const D = 5.6 + .7 * Math.sin((t - 16) * .24) * sm(t, 16, 18) - .9 * sm(t, 26, 28) * (1 - sm(t, 30, 32)) + 1.2 * Math.sin(fz * Math.PI), h = .55 + .5 * Math.sin((t - 16) * .21) * sm(t, 16, 19) + 1.5 * Math.sin(fz * Math.PI) ** 2;
    const lead = .35 * sm(t, 16, 18) * (1 - sm(t, 31, 33)), c = f.p.clone().addScaledVector(f.B, .3 - .55 * sm(t, 34.4, 36.4)), e = c.clone().addScaledVector(f.N, D * Math.cos(ang)).addScaledVector(f.T, -D * Math.sin(ang)).addScaledVector(f.B, h);
    return { e, l: c.addScaledVector(f.T, lead), roll: .09 * Math.sin((t - 16) * .33) * sm(t, 17, 19) * (1 - sm(t, 31, 34)), fov: 36, ap: mix(.045, .02, sm(t, 26, 28) * (1 - sm(t, 31, 32))) }; };
  { const e = lineCam(40).e, d = O.clone().sub(e); base = Math.atan2(d.z, d.x); }
  const thD = look.D.th; { const d = dir(thD, look.D.y).normalize(); d.y = 0; d.normalize(); LZ = d.clone().negate(); LX = v().crossVectors(v(0, 1, 0), LZ).normalize(); LY = v(0, 1, 0); LC = O.clone().addScaledVector(d, 13).add(v(0, look.D.y * .5, 0)); }
  const L3 = (x, y, z) => LC.clone().addScaledVector(LX, x).addScaledVector(LY, y).addScaledVector(LZ, z);
  const whip = (t, a, b) => { const x = clamp((t - a) / (b - a)); return x < .42 ? .5 * (x / .42) ** 3.2 : 1 - .5 * ((1 - x) / .58) ** 4; };
  const blend = (p, q, k) => ({ e: p.e.clone().lerp(q.e, k), l: p.l.clone().lerp(q.l, k), roll: mix(p.roll, q.roll, k), fov: mix(p.fov, q.fov, k), ap: mix(p.ap, q.ap, k), foc: q.foc && p.foc ? mix(p.foc, q.foc, k) : k > .5 ? q.foc : p.foc });
  const appCam = t => { const P = (x, y, z) => PC.clone().addScaledVector(PX, x).addScaledVector(PY, y).addScaledVector(VD, z), rd = (a, b, x0, x1) => mix(x0, x1, sm(t, a, b)); const u = pu;
    const x = t < 4 ? rd(.6, 3.9, -2.1, 1.0) : mix(1.0, mix(-2.1, .1, sm(t, 5.4, 7.6)), smr(t, 3.9, 5.5)), y = mix(1.33, .95, smr(t, 3.8, 5.6)), k = smr(t, 7.6, 10.2);
    const near = { e: P(x - 1.15 + .25 * t / 8, y - .55, mix(3.1, 3.5, t / 8)), l: P(x, y, 0) }, wide = { e: P(mix(-.9, 0, sm(t, 9, 13)), mix(-.35, 0, sm(t, 9, 13)), 9.6), l: P(0, 0, 0) };
    return { e: near.e.lerp(wide.e, k), l: near.l.lerp(wide.l, k), roll: mix(-.035, 0, k), fov: 36, ap: mix(.055, .03, k) }; };
  const holeW = t => { const L = 240 - 14, ly = 14 + 33 * .98 + 2 * 45 - Math.max(0, 3 - 1.05) * 45; return PC.clone().addScaledVector(PX, (-L + 2 + (loud.x + oh) * 33) * pu).addScaledVector(PY, (118 - ly + .262 * 33) * pu); };
  const wallCam = t => { const s = [[look.A, 0], [look.B, whip(t, 42.6, 44.1)], [look.C, whip(t, 46.6, 48.05)], [look.D, whip(t, 51.4, 53)]]; let th = s[0][0].th, y = s[0][0].y, near = 0; for (const [q, k] of s.slice(1)) { th = mix(th, q.th, k); y = mix(y, q.y, k); }
    const lost = sm(t, 49.2, 50.5) * (1 - sm(t, 51.6, 52.8)); th += .05 * Math.sin(t * .5) + lost * .12 * Math.sin(t * 1.7); const d = dir(th, y), back = d.clone().setY(0).normalize();
    const e = O.clone().addScaledVector(back, -4 + 3.5 * sm(t, 52, 56)).add(v(0, y * .45, 0)); return { e, l: O.clone().add(d), roll: .05 * Math.sin(t * .8) + lost * .16 * Math.sin(t * 1.3 + 1), fov: 27 + 15 * Math.min(1, [[41.4, 44.2], [46.4, 48.2], [49.2, 53]].reduce((a, [p, q]) => a + Math.sin(clamp((t - p) / (q - p)) * Math.PI) ** 1.4, 0)), ap: .05 }; };
  const macCam = t => { const k = smr(t, 60, 64), out2 = smr(t, 75.6, 78), off = 1 - sm(t, 81.6, 83.3), inn2 = Math.pow(clamp((t - 81) / 3), 2.2); let z = Math.exp(mix(Math.log(4.6), Math.log(190), k)); z = mix(z, 330, out2); const cxp = mix(0, 95, out2), cy = mix(-.215 * z * sm(k, .1, .9), -48, out2); const zz = Math.exp(mix(Math.log(z), Math.log(.12), inn2)), q = Math.pow(zz / z, 1.15) * off;
    return { e: L3((cxp + (1 - k) * 0 + 26 * Math.sin((t - 64) * .12) * k * (1 - out2)) * q, (cy + 10 * k * (1 - out2)) * q, zz), l: L3(cxp * q, cy * q, 0), roll: (1 - k) * .10 * sm(k, 0, .2), fov: 36, ap: mix(.03, .5, k) * Math.min(1, zz / z), foc: null }; };
  const endCam = t => ({ e: v(Math.sin((t - 84) * .05) * .4 * (1 - sm(t, 90, 97)), 0, mix(15.5, 14, out((t - 84) / 8))), l: v(0, 0, 0), roll: 0, fov: 30, ap: 0 });
  function camAt(t) {
    if (t < 11.6) return appCam(t);
    if (t < 16.2) { const p = appCam(t), q = lineCam(Math.max(t, 11.6)), k = clamp((t - 11.6) / 4.6), h = holeW(t), kk = k < .72 ? .5 * Math.pow(k / .72, 2.7) : 1 - .5 * Math.pow((1 - k) / .28, 1.6); // through the "o"
      const e1 = p.e, e2 = q.e, a = kk < .5 ? kk * 2 : 1, b = kk > .5 ? kk * 2 - 1 : 0, aim = sm(k, 0, .55), hz = h.clone().addScaledVector(VD, mix(p.e.clone().sub(h).dot(VD), 0, a)), lat = p.e.clone().addScaledVector(VD, -p.e.clone().sub(h).dot(VD)).lerp(h, aim).sub(h); const e = b > 0 ? h.clone().lerp(e2, b) : hz.add(lat);
      const far = q.l, l = p.l.clone().lerp(h.clone().addScaledVector(VD, -.01), aim).lerp(far, sm(k, .715, .84)); if (kk > .42) { const d1 = VD.clone().negate(), d2 = far.clone().sub(e).normalize(); l.copy(e).addScaledVector(d1.lerp(d2, sm(k, .70, .92)).normalize(), Math.max(1.5, e.distanceTo(far))); } return { e, l, roll: Math.sin(k * Math.PI) * .22, fov: mix(36, 45, Math.sin(clamp(k * 1.15) * Math.PI) ** 2), ap: .02, foc: Math.max(.4, b > 0 ? e.distanceTo(q.l) : e.distanceTo(h)) }; }
    if (t < 40) return lineCam(t); if (t < 42) return blend(lineCam(40), wallCam(t), smr(t, 40, 41.6)); if (t < 56) return wallCam(t); if (t < 60) { const q = macCam(60); q.e = L3(0, 0, 4.6); return blend(wallCam(t), q, smr(t, 55.6, 60)); }
    if (t < 84) return macCam(t); return endCam(t); }
  const UP = v(0, 1, 0), RG = v(), UU = v(), FW = v();

  // ---------- one exact moment ----------
  function scene(t) {
    const E = fxClock(t); U.uE.value = E; U.uT.value = t; const L = { a: t < 42.5, b: t > 39.9 && t < 60.2, c: t > 55 && t < 84, g: t >= 84 };
    if (L.a) { const pa = 1 - sm(t, 14.72, 14.9); app.show(t, PC.clone().addScaledVector(PY, 118 * pu), PX, PY, pa); app.bg.u.uCa.value.set(.0135, .0165, .0185); app.bg.u.uCb.value.set(.007, .009, .010); app.bg.u.uRim.value = .05;
      LINE.forEach((o, i) => { const dt = E - o.t, m = o.m, burn = clamp((E - o.end) / (i === LINE.length - 1 ? .9 : .8)); m.visible = dt > -4.6 && burn < 1 && t > 12; if (!m.visible) return; const f = o.f, now = sm(dt, -.18, .05), pop = 1 + .10 * Math.exp(-Math.max(0, dt) * 4) * now; put(m, f.p.clone().addScaledVector(f.T, -m.y.adv / 2), f.T, f.B, 1, pop, now * -.06); m.u.uA.value = sm(dt, -4.6, -2.8) * mix(.24, 1, now); m.u.uC.value.copy(INK).multiplyScalar(mix(.8, 1.35, now)); m.u.uBurn.value = burn; });
      dust.visible = t > 11; const go = t > 40 ? inn((t - 40) / 2) + .12 * out((t - 40) * 2) : 0; dust.material.uniforms.uGo.value = go; dust.material.uniforms.uC0.value.copy(O);
      const q = lineCam(38.2), F = O.clone().sub(q.e).normalize(), X = v().crossVectors(F, UP).normalize(), Y = v().crossVectors(X, F), s = .74, o = O.clone().addScaledVector(F, -1.5).addScaledVector(X, -waits.width / 2 * s).addScaledVector(Y, -1.48); waits.forEach(w => { const k = sm(t, w.t - .1, w.t + .12), z = clamp((t - 39.95) / .5); w.m.visible = k > 0 && z < 1; put(w.m, o.clone().addScaledVector(X, w.x * s), X, Y, s, 1, z * z * 5); w.m.u.uA.value = k * (1 - z); w.m.u.uC.value.copy(INK).multiplyScalar(1.25); }); }
    if (L.b) { const inW = clamp((t - 39.95) / 1.7), suck = clamp((t - 56) / 3.8), lost = sm(t, 49.05, 49.9) * (1 - spring((t - 52) / 1.1, 8, 7)), lt = t - 49;
      const X = v(), Y = v(), c = v(); for (const o of wall) { const th = base + o.th, q = o.q; c.set(Math.cos(th) * RW, o.cy, Math.sin(th) * RW).add(O); X.set(-Math.sin(th), 0, Math.cos(th)); Y.set(0, 1, 0);
        const i1 = out(inW * 1.5 - q[0] * .5); let a = i1, sc = 1, rot = 0; if (i1 < 1) { c.lerp(v().copy(O).add(v((q[0] - .5) * 60, (q[1] - .5) * 40, (q[2] - .5) * 60)), 1 - i1); }
        if (Math.abs(lost) > .001) { c.x += lost * (Math.sin(lt * .5 + q[0] * 6.3) * 1.2 + (q[0] - .5) * 7); c.y += lost * (Math.cos(lt * .45 + q[1] * 6.3) * 1. + (q[1] - .5) * 7); c.z += lost * (Math.sin(lt * .4 + q[2] * 6.3) * 1.2 + (q[2] - .5) * 7); rot = lost * (q[3] - .5) * 1.5; }
        const s1 = clamp(suck * 1.75 - q[3] * .35 - Math.abs(((o.th - thD + 9.42478) % 6.28319) - 3.14159) * .13), kk = s1 * s1 * s1; if (s1 > 0) { const r = c.clone().sub(LC), z = r.dot(LZ), x = r.dot(LX), y = r.dot(LY), an = kk * (4.5 + q[0] * 2), ca = Math.cos(an), sa = Math.sin(an), w = 1 - kk; c.copy(L3((x * ca - y * sa) * w, (x * sa + y * ca) * w, z * w + Math.sin(s1 * Math.PI) * (3 + 4 * q[1]) + kk * .1)); sc = mix(1, .10, kk); rot += an * .7; X.lerp(LX, sm(s1, 0, .4)).normalize(); a *= 1 - sm(s1, .93, 1); }
        const lit = o.k ? sm(t, o.t - .14, o.t + .05) : 0, after = o.k ? sm(t, o.t + .5, o.t + 1.4) : 0, line = o.k ? sm(t, WALL[o.k][0].t - 1.1, WALL[o.k][0].t - .3) : 0; let al = mix(.065, .115, q[1]); if (o.k) al = mix(mix(al, .45, line), 1, lit); al = mix(al, .75, sm(s1, 0, .25)); if (lost > .02 && !lit) al = mix(al, .3, Math.min(1, lost)); if (o.k === 'C') al *= mix(1, .35, clamp(lost));
        const m = o.m, col = m.u.uC.value.copy(INK); if (o.k) { col.multiplyScalar(1 + .45 * lit); if (o.k === 'D' || o.k === 'B') col.lerp(TEAL.clone().multiplyScalar(1.7), after * .9); }
        if (rot) { const cr = Math.cos(rot), sr = Math.sin(rot), X2 = X.clone().multiplyScalar(cr).addScaledVector(Y, sr), Y2 = Y.clone().multiplyScalar(cr).addScaledVector(X, -sr); X.copy(X2); Y.copy(Y2); }
        const old = o.k && o.k !== 'D' ? sm(t, WALL[o.k].at(-1).t + 1.4, WALL[o.k].at(-1).t + 2.4) : 0; al = mix(al, .14, old); const s = WS * sc; m.visible = a > .003; put(m, c.clone().addScaledVector(X, -o.y.adv / 2 * s).addScaledVector(Y, -.35 * s), X, Y, s, 1 + .06 * Math.exp(-Math.max(0, t - (o.t ?? 0)) * 4) * lit); m.u.uA.value = al * a; } }
    if (L.c) { const zoomed = t > 60, a = zoomed ? 1 : 0, w = SW * PT, h = SH * PT, top = 16 * PT; const mid = L3(0, top - h / 2, -.3);
      const lf = sm(t, 55.3, 57), dy = t < 60 ? 0 : 0; place(lens, L3(0, 0, .05), LX, LY, RL, RL); lens.u = lens.material.uniforms; lens.u.uFade.value = lf; lens.u.uIris.value = clamp(spring((t - 56) / 2.2, 4, 5) * .9 - .75 * sm(t, 59.2, 60.4) + (t > 81 ? .9 * sm(t, 81, 83.5) : .2)); lens.u.uLook.value.set(Math.sin(t * .7) * .35, .25 + Math.cos(t * .5) * .2);
      const parts = [[bodyEdge, w + 26 * PT, h + 26 * PT, 27 * PT, [.16, .17, .18], [.05, .055, .06], .5], [bez, w + 20 * PT, h + 20 * PT, 25 * PT, [0, 0, 0], [0, 0, 0], 0]]; for (const [m, ww, hh, r, ca, cb, rim] of parts) { m.visible = !!a; place(m, mid, LX, LY); m.u.uS.value.set(ww, hh, r, r); m.u.uCa.value.set(...ca); m.u.uCb.value.set(...cb); m.u.uRim.value = rim; }
      screen.visible = !!a; place(screen, mid, LX, LY, w, h); screen.u.uA.value = 1;
      const op = t < 80.6 ? spring((t - 63.2) / 1.9, 7, 6) : 1 - out((t - 80.6) / .9), nw = 185, nh = 33; notch.visible = !!a; place(notch, L3(0, top - nh / 2 * PT + .3, -.1), LX, LY); notch.u.uS.value.set(nw * PT, (nh + 2) * PT, 10 * PT, 0); notch.u.uRim.value = 0; notch.u.uA.value = 1;
      const ww = mix(nw, 480, op), hh = mix(nh, 33 + 218, op); isle.show(t, L3(0, top, -.05), LX, LY, a, sm(op, .75, 1), ww, hh, 0, 1.05); isle.bg.u.uRim.value = 0; if (a) { for (const l of isle.lines) for (const q of l) { q.m.matrix.elements[13] -= 24 * PT; q.m.matrixWorld.copy(q.m.matrix); q.m.visible = q.m.visible && op > .7; } }
      const two = smr(t, 75.6, 78), tw = 700 * PT, th2 = 900 * PT, tc = L3(mix(1500, 634 + 34, two) * PT, top - 450 * PT, .35).addScaledVector(LX, 900 * PT * inn((t - 80.4) / 1.3)); theirs.visible = tEdge.visible = !!a && two > 0.001; const tv = LX; place(theirs, tc, tv, LY, tw, th2); theirs.u.uA.value = t < 81.8 ? 1 : 0; place(tEdge, tc, tv, LY); tEdge.u.uS.value.set(tw + 10 * PT, th2 + 900 * PT, 1 * PT, 1 * PT); tEdge.u.uCa.value.set(.002, .003, .004); tEdge.u.uCb.value.set(.002, .003, .004); tEdge.u.uRim.value = 0; tEdge.u.uA.value = theirs.u.uA.value;
      const lab = sm(t, 77.2, 78) * (1 - sm(t, 80.6, 81.3)); put(you, L3(-you.y.adv * 17 * PT, -478 * PT, .4), LX, LY, 34 * PT); put(them, L3((668 - them.y.adv * 17) * PT, -478 * PT, .4), LX, LY, 34 * PT); you.visible = them.visible = lab > 0; you.u.uA.value = them.u.uA.value = lab; }
    if (L.g) { const k = clamp((t - 84) / 2.6), show = sm(t, 85.7, 86.7), up = smr(t, 86.5, 88.1), s = mix(1.75, 1.12, up), y = mix(.1, 1.42, up), ry = mix(-1.1, 0, out((t - 85) / 4)) + .10 * Math.sin((t - 88) * .35) * sm(t, 88, 90);
      [0, 1].forEach(i => { const m = marks.children[i]; m.position.set((i ? .62 : -.62) * s * (i ? -1 : -1) * -1, y + 0, i ? .25 : -.35); m.position.x = (i ? -.62 : .74) * s * 1.02; m.scale.setScalar(s * .98); m.rotation.set(-.06, ry + (i ? .10 : -.10), 0); m.visible = show > 0; m.material.uniforms.uShow.value = show; m.material.uniforms.uSweep.value = 2.6 * smr(t, 86, 89.5) * (1 - smr(t, 86, 89.5)) * 2 - .2 * Math.sin((t - 88) * .3); m.updateMatrixWorld(true); });
      gdust.material.uniforms.uK.value = k; gdust.material.uniforms.uF.value = 1 - sm(t, 86.2, 87.4); gdust.material.uniforms.uM0.value.copy(marks.children[0].matrixWorld); gdust.material.uniforms.uM1.value.copy(marks.children[1].matrixWorld); gdust.visible = t < 87.5; glow.material.uniforms.uG.value.set(.5, mix(.5, .66, up), .55, .62 * sm(t, 85.3, 87));
      const X = v(1), Y = v(0, 1), ctr = (m, yy, s, a, c = 1) => { m.visible = a > .002; put(m, v(-m.y.adv / 2 * s, yy, 0), X, Y, s); m.u.uA.value = a; m.u.uC.value.copy(INK).multiplyScalar(c); }; const n1 = sm(t, 87.9, 88.4); ctr(name, -.98 - (1 - out((t - 87.9) / 1.2)) * .35, 1.22, n1, 1.1);
      ctr(sub, -1.68, .36, sm(t, 89.9, 90.6) * .78); const byeK = sm(t, 94, 94.6); ctr(url, -2.22, .27, sm(t, 90.9, 91.6)); url.u.uC.value.copy(TEAL).multiplyScalar(1.25); let w0 = bye.width * .33; bye.forEach(b => { const k = sm(t, b.t - .1, b.t + .1); b.m.visible = byeK > 0; put(b.m, v(-w0 / 2 + b.x * .33, -3.14, 0), X, Y, .33); b.m.u.uA.value = byeK * mix(.16, mix(1, .5, sm(t, b.t + .6, b.t + 1.6)), k); b.m.u.uC.value.copy(INK); }); }
    return L; }
  function shoot(t, jx, jy, lx, ly, jm) {
    const L = scene(t), c = camAt(t); cam.fov = c.fov; cam.near = c.ap > 0 && t > 60 && t < 83.9 ? .02 : .02; cam.updateProjectionMatrix(); FW.copy(c.l).sub(c.e).normalize(); RG.crossVectors(FW, UP).normalize(); UU.crossVectors(RG, FW); const cr = Math.cos(c.roll), sr = Math.sin(c.roll), X = RG.clone().multiplyScalar(cr).addScaledVector(UU, sr), Y = UU.clone().multiplyScalar(cr).addScaledVector(RG, -sr), d = c.foc || c.l.distanceTo(c.e);
    cam.position.copy(c.e).addScaledVector(X, lx * c.ap).addScaledVector(Y, ly * c.ap); cam.matrixAutoUpdate = false; cam.matrix.makeBasis(X, Y, FW.clone().negate()).setPosition(cam.position); cam.matrixWorld.copy(cam.matrix); cam.matrixWorldInverse.copy(cam.matrix).invert(); cam.matrixWorldNeedsUpdate = false; const pe = cam.projectionMatrix.elements; pe[8] += -(pe[0] * lx * c.ap / d) + jx * 2 / W; pe[9] += -(pe[5] * ly * c.ap / d) + jy * 2 / H; cam.projectionMatrixInverse.copy(cam.projectionMatrix).invert();
    U.uJ.value.set(jm[0], jm[1]);
    const go = (s, camera = cam) => R.render(s, camera), M = cam.matrixWorld.clone().setPosition(0, 0, 0).multiply(cam.projectionMatrixInverse); airM.uniforms.uInv.value.copy(M); airM.uniforms.uAir.value = L.g ? .0 : t > 56 ? 1 - sm(t, 57, 60) * .55 : 1; airM.uniforms.uLit.value = t > 40 && t < 44 ? 6 * Math.exp(-(t - 40) * 2.4) : 0;
    if (L.g) { U.uMir.value = 0; R.setRenderTarget(back); R.clear(); U.uRes.value.set(W >> 1, H >> 1); go(Gk, flatCam); go(T); U.uRes.value.set(W, H); R.setRenderTarget(one); R.setClearColor(0x000000, 1); R.clear(); go(airS, flatCam); go(Gk, flatCam); go(Gd); marks.children.forEach(m => m.material.uniforms.uGrain.value = jm[0] * 77); if (t > 85.6) go(G); go(T); return; }
    R.setRenderTarget(one); R.clear(); go(airS, flatCam); if (L.a) { if (t < 40.6) { U.uMir.value = 1; const d = dust.visible; dust.visible = d && t < 33.6; go(A); dust.visible = d; } U.uMir.value = 0; go(A); } U.uMir.value = 0; if (L.b && L.c && t < 60) { go(C); go(B); } else { if (L.b) go(B); if (L.c) go(C); } }

  // ---------- developing the picture ----------
  const pass = (fs, uniforms, blending) => { const s = new THREE.Scene(), m = new THREE.ShaderMaterial({ uniforms, vertexShader: FS, fragmentShader: fs, depthTest: false, depthWrite: false, transparent: !!blending, ...(blending || {}) }); s.add(nocull(new THREE.Mesh(full, m))); s.u = uniforms; return s; };
  const add = pass(`uniform sampler2D a;uniform float k;varying vec2 v;void main(){gl_FragColor=vec4(min(texture2D(a,v).rgb,vec3(24.))*k,1.);}`, { a: { value: one.texture }, k: { value: 1 } }, { blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneFactor });
  const bl = [1, 2, 3, 4, 5, 6].map(i => [RT(W >> i, H >> i), RT(W >> i, H >> i)]), down = pass(`uniform sampler2D a;uniform vec2 d;varying vec2 v;void main(){vec3 c=vec3(0.);float w=0.;for(int i=-5;i<=5;i++){float f=float(i),g=exp(-f*f/9.);c+=texture2D(a,v+d*f).rgb*g;w+=g;}gl_FragColor=vec4(c/w,1.);}`, { a: { value: null }, d: { value: new THREE.Vector2() } });
  const dev = pass(`${NOISE} uniform sampler2D a,b1,b2,b3,b4,b5,b6;uniform float f,fade;uniform vec2 r;varying vec2 v;vec3 S(vec3 c){return mix(c*12.92,1.055*pow(max(c,0.),vec3(1./2.4))-.055,step(.0031308,c));}
    void main(){vec3 c=texture2D(a,v).rgb;vec3 b=texture2D(b1,v).rgb*.10+texture2D(b2,v).rgb*.14+texture2D(b3,v).rgb*.18+texture2D(b4,v).rgb*.2+texture2D(b5,v).rgb*.2+texture2D(b6,v).rgb*.18;c=c+b*.16;
    float l=max(c.r,max(c.g,c.b));float m=l<.75?l:.75+(1.-exp(-(l-.75)/.25))*.25;c*=l>0.?m/l:1.;c=mix(c,vec3(m),smoothstep(1.,5.,l)*.6);vec2 q=(v-.5)*vec2(r.x/r.y,1.);c*=1.-.22*smoothstep(.45,1.05,length(q));c*=fade;c=S(c);
    vec2 gp=floor(v*r/max(1.,r.y/1440.));float g=h2(gp+fract(f*.6180339)*917.)+h2(gp*1.37+fract(f*.7548777)*613.)-1.;c+=g*.011;gl_FragColor=vec4(c,1.);}`, { a: { value: acc.texture }, ...Object.fromEntries(bl.map((b, i) => ['b' + (i + 1), { value: b[0].texture }])), f: { value: 0 }, fade: { value: 1 }, r: { value: new THREE.Vector2(W, H) } });
  const halton = (i, b) => { let f = 1, r = 0; while (i > 0) { f /= b; r += f * (i % b); i = Math.floor(i / b); } return r; };
  const probe = v(), camSpeed = f => { const a = camAt(f), b = camAt(f + BPM / 3600); const da = a.l.clone().sub(a.e).normalize(), db = b.l.clone().sub(b.e).normalize(); return da.angleTo(db) + a.e.distanceTo(b.e) / Math.max(.8, a.l.distanceTo(a.e)); };
  function frame(f, n = 32) { const per = BPM / 3600, t0 = f * per, shutter = .5; if (n > 8) n = Math.round(clamp(n + camSpeed(t0) * 520 + (t0 > 56.6 && t0 < 60 ? n * 3.5 : t0 > 51.9 && t0 < 52.7 ? n * 2 : 0), n, n * 5));
    R.setRenderTarget(acc); R.setClearColor(0, 0); R.clear(); add.u.k.value = 1 / n; for (let i = 0; i < n; i++) { const u1 = halton(i + 1, 2), u2 = halton(i + 1, 3), rad = Math.sqrt(halton(i + 1, 5)), an = halton(i + 1, 7) * 6.28318, r2 = Math.sqrt(-2 * Math.log(1 - .98 * halton(i + 1, 11))), a2 = halton(i + 1, 13) * 6.28318; let t = t0 + per * shutter * ((i + .5) / n - .5); if (t0 >= 84 !== t >= 84) t = t0; if (n === 1) t = t0; shoot(Math.max(0, t), n === 1 ? 0 : u1 - .5, n === 1 ? 0 : u2 - .5, n === 1 ? 0 : rad * Math.cos(an), n === 1 ? 0 : rad * Math.sin(an), [r2 * Math.cos(a2) * .5, r2 * Math.sin(a2) * .5]); R.setRenderTarget(acc); R.render(add, flatCam); }
    let src = acc.texture; bl.forEach(([a, b], i) => { down.u.a.value = src; down.u.d.value.set(1 / a.width, 0); R.setRenderTarget(b); R.render(down, flatCam); down.u.a.value = b.texture; down.u.d.value.set(0, 1 / a.height); R.setRenderTarget(a); R.render(down, flatCam); src = a.texture; });
    dev.u.f.value = f; dev.u.fade.value = sm(t0, 0, .8) * (1 - sm(t0, BEATS - 1.6, BEATS - .3)); R.setRenderTarget(null); R.render(dev, flatCam); gl.finish(); return n; }
  return { frame, frames: Math.round(BEATS * 3600 / BPM), camAt };
}
const p = new URLSearchParams(location.search), k = +(p.get('h') || 1080); const c = document.querySelector('canvas'); c.width = k * 16 / 9; c.height = k; window.ready = start(c, k * 16 / 9, k).then(f => (window.film = f, true));
