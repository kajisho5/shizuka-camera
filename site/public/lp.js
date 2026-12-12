/* Sotto の LP（おまかせ・Pro）の動く板。site/src/build.py が site/public/lp.js に写す。外の部品は使わない。
   試作は design/lp/live（omakase.html・pro.html）。 */
(function () {
'use strict';
const EN = (document.documentElement.lang || 'ja').slice(0, 2) === 'en';
const TX = EN ? {
  pause: 'Pause animation', resume: 'Resume animation', restart: 'Restarting the display…',
  noGL: 'WebGL is not available in this browser, so the live sample can’t be shown.',
  noGLLut: 'WebGL is not available in this browser, so the LUT sample can’t be shown. The color swatches are listed below.',
  noGLVf: 'WebGL is not available in this browser, so the live viewfinder can’t be shown.',
  split: (n) => `Left ${n}% shows the original`, sep: ': ', meters: ' meters', clip: 'Clipped ',
} : {
  pause: '動きを止める', resume: '動きを再開する', restart: '表示の準備をやり直しています…',
  noGL: 'このブラウザでは WebGL が使えないため、動く見本を表示できません。',
  noGLLut: 'このブラウザでは WebGL が使えないため、LUT の見本を表示できません。色見本は下の一覧で見られます。',
  noGLVf: 'このブラウザでは WebGL が使えないため、ライブのファインダーを表示できません。',
  split: (n) => `左 ${n}% が元の画`, sep: '：', meters: ' メートル', clip: '白とび ',
};
/* ---- 共通：WebGL の小道具と、画面に入っている板だけを動かす仕組み ---- */
const RM = window.matchMedia('(prefers-reduced-motion: reduce)');
const DPR = () => Math.min(window.devicePixelRatio || 1, 2);

function glCreate(canvas, opts) {
  const o = Object.assign({ antialias: false, depth: false, stencil: false, premultipliedAlpha: false, powerPreference: 'default' }, opts || {});
  let gl = null;
  try { gl = canvas.getContext('webgl2', o) || canvas.getContext('webgl', o) || canvas.getContext('experimental-webgl', o); } catch (e) { gl = null; }
  return gl;
}

function glProgram(gl, vsSrc, fsSrc) {
  const sh = (type, src) => {
    const s = gl.createShader(type);
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS) && !gl.isContextLost()) {
      throw new Error('shader: ' + gl.getShaderInfoLog(s));
    }
    return s;
  };
  const p = gl.createProgram();
  gl.attachShader(p, sh(gl.VERTEX_SHADER, vsSrc));
  gl.attachShader(p, sh(gl.FRAGMENT_SHADER, fsSrc));
  gl.bindAttribLocation(p, 0, 'aP');
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS) && !gl.isContextLost()) throw new Error('link: ' + gl.getProgramInfoLog(p));
  const u = {};
  const n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS) || 0;
  for (let i = 0; i < n; i++) {
    const info = gl.getActiveUniform(p, i);
    const name = info.name.replace(/\[0\]$/, '');
    u[name] = gl.getUniformLocation(p, info.name);
  }
  return { p, u };
}

const QUAD_VS = 'attribute vec2 aP; varying vec2 vUv; void main(){ vUv = aP * 0.5 + 0.5; gl_Position = vec4(aP, 0.0, 1.0); }';

function glQuad(gl) {
  const b = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, b);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  return () => {
    gl.bindBuffer(gl.ARRAY_BUFFER, b);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
}

/* RGBA8 の描き先（WebGL 1 でも 2 でも使える） */
function glTarget(gl, w, h, old) {
  if (old) { gl.deleteTexture(old.tex); gl.deleteFramebuffer(old.fbo); }
  const tex = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, tex);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  const fbo = gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, tex, 0);
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  return { tex, fbo, w, h };
}

/* 板の集まり。rAF は 1 本だけ。画面に入っていない板・止めた板は描かない */
const Plates = {
  list: [],
  running: false,
  io: null,
  register(p) {
    if (!this.io) {
      this.io = new IntersectionObserver((es) => {
        for (const e of es) {
          const pl = this.list.find((x) => x.el === e.target);
          if (!pl) continue;
          pl.visible = e.isIntersecting;
          if (pl.visible) pl.request();
        }
      }, { rootMargin: '80px 0px' });
      RM.addEventListener && RM.addEventListener('change', () => this.list.forEach((p) => { p.onMotionPref(); p.request(); }));
      document.addEventListener('visibilitychange', () => { if (!document.hidden) this.list.forEach((p) => { p.lastNow = 0; p.request(); }); });
    }
    this.list.push(p);
    this.io.observe(p.el);
  },
  kick() {
    if (this.running) return;
    this.running = true;
    requestAnimationFrame((t) => this.tick(t));
  },
  tick(now) {
    this.running = false;
    let again = false;
    for (const p of this.list) {
      if (!p.ok || !p.visible) continue;
      const live = p.isLive();
      if (live || p.dirty) {
        p.dirty = false;
        try { p.frame(now, live); } catch (e) { console.error(e); p.fail(); }
      }
      if (live) again = true;
    }
    if (again) this.kick();
  },
};

class Plate {
  constructor(el, o) {
    this.el = el;
    this.canvas = el.querySelector('canvas');
    this.msg = el.querySelector('.msg');
    this.animated = !!o.animated;
    this.scale = o.scale || 1;
    this.minScale = o.minScale || 0.5;
    this.maxScale = o.maxScale || 1;
    this.visible = false;
    this.paused = false;
    this.ok = false;
    this.dirty = true;
    this.time = o.startTime || 0;
    this.lastNow = 0;
    this.ema = 16.7;
    this.nFrames = 0;
    this.needResize = true;
    this.canvas.addEventListener('webglcontextlost', (e) => {
      e.preventDefault();
      this.ok = false;
      this.say(TX.restart);
    });
    this.canvas.addEventListener('webglcontextrestored', () => this.start());
    new ResizeObserver(() => { this.needResize = true; this.request(); }).observe(this.canvas);
    const pp = el.querySelector('.pp');
    if (pp) {
      this.pp = pp;
      pp.addEventListener('click', () => {
        this.paused = !this.paused;
        pp.setAttribute('aria-pressed', String(this.paused));
        pp.setAttribute('aria-label', this.paused ? TX.resume : TX.pause);
        pp.dataset.state = this.paused ? 'paused' : 'playing';
        this.lastNow = 0;
        this.request();
      });
    }
    Plates.register(this);
  }
  say(t) {
    if (!this.msg) return;
    this.msg.textContent = t || '';
    this.msg.hidden = !t;
  }
  isLive() { return this.animated && !this.paused && !RM.matches && !document.hidden; }
  onMotionPref() {}
  start() {
    let gl = null;
    try { gl = glCreate(this.canvas, this.glOptions || {}); } catch (e) { gl = null; }
    if (!gl) { this.fallback(); return; }
    this.gl = gl;
    try {
      this.init(gl);
      this.ok = true;
      this.say(null);
      this.needResize = true;
      this.request();
    } catch (e) {
      console.error(e);
      this.fail();
    }
  }
  fail() { this.ok = false; this.fallback(); }
  fallback() { this.say(TX.noGL); }
  request() { this.dirty = true; Plates.kick(); }
  fit() {
    const c = this.canvas;
    const w = Math.max(1, Math.round(c.clientWidth * DPR() * this.scale));
    const h = Math.max(1, Math.round(c.clientHeight * DPR() * this.scale));
    if (c.width !== w || c.height !== h) { c.width = w; c.height = h; return true; }
    return false;
  }
  /* 遅いコマが続いたら解像度を下げ、速ければ少し戻す */
  adapt(now) {
    if (this.lastNow) {
      const dt = now - this.lastNow;
      if (dt < 250) {
        this.ema = this.ema * 0.9 + dt * 0.1;
        this.nFrames++;
        if (this.nFrames > 24 && this.ema > 26 && this.scale > this.minScale) {
          this.scale = Math.max(this.minScale, this.scale * 0.8); this.nFrames = 0; this.needResize = true;
        } else if (this.nFrames > 240 && this.ema < 18 && this.scale < this.maxScale) {
          this.scale = Math.min(this.maxScale, this.scale * 1.12); this.nFrames = 0; this.needResize = true;
        }
      }
    }
    this.lastNow = now;
  }
  frame(now, live) {
    let dt = 0;
    if (live) {
      dt = this.lastNow ? Math.min((now - this.lastNow) / 1000, 0.1) : 0;
      this.adapt(now);
      this.time += dt;
    } else {
      this.lastNow = 0;
    }
    if (this.needResize) { this.needResize = false; this.resize(); }
    this.draw(dt, live);
  }
}

/* ---- 静物の見本（レイマーチング）。窓の光・桃（肌に近い色）・カップ・レモン・ギンガムの布・緑の花瓶・木目 ----
   1 枚目：色（sRGB）と距離（a に 0〜1、7m まで）。2 枚目：被写界深度（距離からボケの大きさを出して集める） */
const SCENE_FAR = 7.0;
const SCENE_FS = `
precision highp float;
varying vec2 vUv;
uniform vec2 uRes;
uniform float uTime;
uniform vec3 uJit;
uniform float uExpo;
#define FAR 7.0

float hash12(vec2 p){ vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vnoise(vec2 p){ vec2 i = floor(p), f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y); }
float fbm(vec2 p){ float a = 0.5, s = 0.0; for (int i = 0; i < 4; i++) { s += a * vnoise(p); p = p * 2.03 + 17.1; a *= 0.5; } return s; }

float sdBox(vec3 p, vec3 b){ vec3 q = abs(p) - b; return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0); }
float sdCyl(vec3 p, float r, float h){ vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h); return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)); }
float sdEll(vec3 p, vec3 r){ float k0 = length(p / r), k1 = length(p / (r * r)); return k0 * (k0 - 1.0) / k1; }

const vec3 PEACH = vec3(-0.12, 0.066, 0.95);
const vec3 CUP = vec3(0.2, 0.07, 1.34);
const vec3 LEMON = vec3(0.04, 0.034, 1.12);
const vec3 VASE = vec3(0.55, 0.0, 2.1);
const vec3 CLOTH = vec3(-0.06, 0.005, 0.62);
const float WALLZ = 2.9;
const vec3 SUNL = vec3(-0.4472, 0.4174, 0.7903); // 光の来る向き（窓から）

vec3 clothLocal(vec3 p){ vec3 q = p - CLOTH; float a = 0.35; float c = cos(a), s = sin(a); return vec3(c * q.x - s * q.z, q.y, s * q.x + c * q.z); }

vec2 map(vec3 p){
  vec2 r = vec2(p.y, 1.0);                       // 机（木）
  float wall = WALLZ - p.z; if (wall < r.x) r = vec2(wall, 2.0);
  float pe = sdEll(p - PEACH, vec3(0.07, 0.066, 0.07)); if (pe < r.x) r = vec2(pe, 3.0);
  vec3 c = p - CUP;
  float cup = max(sdCyl(c, 0.06, 0.07) - 0.003, -sdCyl(c - vec3(0.0, 0.012, 0.0), 0.052, 0.07));
  vec3 h = c - vec3(0.068, 0.005, 0.0);
  cup = min(cup, length(vec2(length(h.xy) - 0.028, h.z)) - 0.0075);
  if (cup < r.x) r = vec2(cup, 4.0);
  float cof = sdCyl(c - vec3(0.0, 0.035, 0.0), 0.0525, 0.003); if (cof < r.x) r = vec2(cof, 6.0);
  vec3 l = p - LEMON; float la = 0.6; l.xz = mat2(cos(la), -sin(la), sin(la), cos(la)) * l.xz;
  float lem = sdEll(l, vec3(0.055, 0.034, 0.036)); if (lem < r.x) r = vec2(lem, 8.0);
  vec3 v = p - VASE;
  float hy = clamp(v.y / 0.34, 0.0, 1.0);
  float rad = 0.04 + 0.06 * sin(hy * 2.6 + 0.25) + 0.0022 * sin(atan(v.z, v.x) * 30.0);
  float vase = max(length(v.xz) - rad, max(-v.y, v.y - 0.34)) * 0.7; if (vase < r.x) r = vec2(vase, 7.0);
  float cl = sdBox(clothLocal(p), vec3(0.17, 0.003, 0.1)) - 0.002; if (cl < r.x) r = vec2(cl, 5.0);
  return r;
}

vec3 calcNormal(vec3 p){
  const vec2 k = vec2(1.0, -1.0); const float e = 0.0006;
  return normalize(k.xyy * map(p + k.xyy * e).x + k.yyx * map(p + k.yyx * e).x + k.yxy * map(p + k.yxy * e).x + k.xxx * map(p + k.xxx * e).x);
}

float march(vec3 ro, vec3 rd, out float mat){
  float t = 0.02; mat = 0.0;
  for (int i = 0; i < 110; i++) {
    vec2 h = map(ro + rd * t);
    if (h.x < 0.0003 * t) { mat = h.y; return t; }
    t += h.x;
    if (t > FAR) break;
  }
  return FAR;
}

/* 窓の形（壁の上の点）。桟と外の木の葉で光がまだらになる。葉はゆっくり揺れる */
const vec4 WIN = vec4(-1.75, 0.34, -0.25, 1.7); // x0 y0 x1 y1
float windowMask(vec2 w, float soft){
  float m = smoothstep(WIN.x - soft, WIN.x + soft, w.x) * smoothstep(WIN.z + soft, WIN.z - soft, w.x)
          * smoothstep(WIN.y - soft, WIN.y + soft, w.y) * smoothstep(WIN.w + soft, WIN.w - soft, w.y);
  float bar = min(abs(w.x - (-1.0)) - 0.025, abs(w.y - 1.0) - 0.025);
  m *= smoothstep(-soft, soft, bar);
  return m;
}
float leaves(vec2 w){
  float n = fbm(w * 3.2 + vec2(uTime * 0.12, sin(uTime * 0.3) * 0.15));
  return smoothstep(0.48, 0.62, n);
}

float sunVis(vec3 p){
  float t = (WALLZ - p.z) / SUNL.z;
  vec2 w = (p + SUNL * t).xy;
  float m = windowMask(w, 0.012 + 0.006 * t);
  m *= 1.0 - 0.85 * leaves(w);
  return m;
}

float softShadow(vec3 ro, vec3 rd){
  float tmax = min(1.4, (WALLZ - ro.z) / rd.z - 0.05);
  float res = 1.0, t = 0.012;
  for (int i = 0; i < 36; i++) {
    vec3 q = ro + rd * t;
    vec2 h = map(q);
    float d = (h.y == 2.0) ? 1.0 : h.x;
    res = min(res, 12.0 * d / t);
    t += clamp(d, 0.004, 0.06);
    if (res < 0.003 || t > tmax) break;
  }
  return clamp(res, 0.0, 1.0);
}

float ao(vec3 p, vec3 n){
  float o = 0.0, s = 1.0;
  for (int i = 1; i <= 4; i++) { float h = 0.012 * float(i); o += (h - map(p + n * h).x) * s; s *= 0.6; }
  return clamp(1.0 - 9.0 * o, 0.0, 1.0);
}

vec3 sky(vec2 w){
  float g = clamp((w.y - WIN.y) / (WIN.w - WIN.y), 0.0, 1.0);
  vec3 c = mix(vec3(5.0, 5.2, 5.4), vec3(1.6, 2.1, 3.0), g);
  float cl = smoothstep(0.45, 0.75, fbm(w * vec2(1.6, 3.0) + vec2(uTime * 0.02, 0.0)));
  c = mix(c, vec3(6.0), cl);
  float lf = leaves(w * 0.9 + vec2(0.4, 0.0));
  c = mix(c, vec3(0.05, 0.09, 0.05) * (0.6 + vnoise(w * 60.0)), lf * smoothstep(1.2, 0.45, w.y));
  return c;
}

vec3 aces(vec3 x){ return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0); }

void main(){
  vec2 uv = (gl_FragCoord.xy - 0.5 * uRes) / uRes.y;
  vec3 ro = vec3(0.0, 0.34, 0.0) + uJit;
  vec3 ta = vec3(0.08, 0.08, 1.25) + uJit * 0.3;
  vec3 fw = normalize(ta - ro);
  vec3 rt = normalize(cross(vec3(0.0, 1.0, 0.0), fw));
  vec3 up = cross(fw, rt);
  vec3 rd = normalize(uv.x * rt + uv.y * up + 1.18 * fw);
  float mat;
  float t = march(ro, rd, mat);
  vec3 p = ro + rd * t;
  vec3 col;
  if (mat == 2.0 && windowMask(p.xy, 0.004) > 0.5) {
    col = sky(p.xy);
  } else if (mat == 0.0) {
    col = vec3(0.0);
  } else {
    vec3 n = calcNormal(p);
    vec3 alb = vec3(0.5); float spec = 0.0, shin = 32.0, wrap = 0.0;
    if (mat == 1.0) {
      float g = fbm(vec2(p.x * 2.0, p.z * 26.0));
      float lines = 0.5 + 0.5 * sin(p.z * 170.0 + g * 9.0 + p.x * 3.0);
      alb = vec3(0.3, 0.17, 0.095) * (0.62 + 0.55 * lines) * (0.85 + 0.3 * vnoise(p.xz * vec2(8.0, 120.0)));
      spec = 0.12; shin = 40.0;
    } else if (mat == 2.0) {
      alb = vec3(0.74, 0.71, 0.66) * (0.9 + 0.12 * fbm(p.xy * 18.0));
      vec2 w = p.xy; vec2 dd = max(vec2(WIN.x - w.x, WIN.y - w.y), vec2(w.x - WIN.z, w.y - WIN.w));
      alb *= 1.0 + 0.0 * dd.x;
      col = alb * (0.22 + 0.9 * exp(-3.0 * max(max(dd.x, dd.y), 0.0)));
      // 窓枠（逆光で暗い）
      if (windowMask(p.xy, 0.004) <= 0.5 && max(dd.x, dd.y) < 0.05) col *= 0.25;
    } else if (mat == 3.0) {
      vec3 q = normalize(p - PEACH);
      float blush = smoothstep(-0.2, 0.9, dot(q, normalize(vec3(-0.6, 0.4, -0.5)))) * (0.75 + 0.25 * fbm(q.xy * 9.0));
      alb = mix(vec3(0.93, 0.62, 0.45), vec3(0.78, 0.27, 0.24), blush) * (0.94 + 0.08 * vnoise(q.xz * 140.0));
      wrap = 0.35; spec = 0.06; shin = 12.0;
    } else if (mat == 4.0) {
      alb = vec3(0.86, 0.85, 0.82); spec = 1.4; shin = 90.0;
    } else if (mat == 5.0) {
      vec3 q = clothLocal(p);
      float a = step(0.5, fract(q.x / 0.022)), b = step(0.5, fract(q.z / 0.022));
      vec3 cream = vec3(0.88, 0.84, 0.75), ind = vec3(0.13, 0.19, 0.4);
      alb = mix(cream, ind, (a + b) * 0.5);
      alb *= 0.88 + 0.12 * sin(q.x * 2400.0) * sin(q.z * 2400.0);
      wrap = 0.2;
    } else if (mat == 6.0) {
      alb = vec3(0.07, 0.035, 0.02); spec = 1.0; shin = 160.0;
    } else if (mat == 7.0) {
      alb = vec3(0.1, 0.33, 0.24) * (0.9 + 0.2 * vnoise(p.xy * 40.0)); spec = 0.9; shin = 70.0;
    } else if (mat == 8.0) {
      alb = vec3(0.95, 0.74, 0.12) * (0.9 + 0.12 * vnoise(p.xz * 260.0)); spec = 0.25; shin = 24.0; wrap = 0.15;
    }
    if (mat != 2.0) {
      float sv = sunVis(p + n * 0.002);
      float sh = sv > 0.001 ? softShadow(p + n * 0.003, SUNL) : 0.0;
      float o = ao(p, n);
      float dif = clamp((dot(n, SUNL) + wrap) / (1.0 + wrap), 0.0, 1.0);
      vec3 sun = vec3(3.3, 2.85, 2.3) * dif * sv * sh;
      vec3 amb = mix(vec3(0.15, 0.13, 0.11), vec3(0.28, 0.32, 0.38), 0.5 + 0.5 * n.y) * o;
      vec3 fill = vec3(0.16, 0.14, 0.12) * max(dot(n, -rd), 0.0) * o;
      col = alb * (sun + amb + fill);
      vec3 hv = normalize(SUNL - rd);
      col += spec * pow(max(dot(n, hv), 0.0), shin) * vec3(4.5, 4.0, 3.4) * sv * sh;
      col += spec * 0.08 * pow(1.0 - max(dot(n, -rd), 0.0), 4.0) * vec3(0.5, 0.6, 0.75) * o;
    }
  }
  col = aces(col * uExpo);
  col = pow(col, vec3(1.0 / 2.2));
  col += (hash12(gl_FragCoord.xy + fract(uTime) * 91.0) - 0.5) / 255.0;
  gl_FragColor = vec4(col, clamp(t / FAR, 0.0, 1.0));
}`;

/* 被写界深度。ボケの大きさ（px）＝ K × |1/ピント − 1/距離|。後ろの点が手前ににじまないよう、後ろの点は中心のボケで抑える */
const DOF_FS = `
precision highp float;
varying vec2 vUv;
uniform sampler2D uTex;
uniform vec2 uPx;
uniform float uFocus, uK, uMaxR;
float coc(float a){ float d = max(a * 7.0, 0.05); return min(uK * abs(1.0 / uFocus - 1.0 / d), uMaxR); }
void main(){
  vec4 c0 = texture2D(uTex, vUv);
  float k0 = coc(c0.a);
  vec3 acc = c0.rgb * c0.rgb; float ws = 1.0;
  for (int i = 0; i < 40; i++) {
    float fi = float(i) + 0.5;
    float r = sqrt(fi / 40.0) * uMaxR;
    float a = fi * 2.39996323;
    vec4 s = texture2D(uTex, vUv + vec2(cos(a), sin(a)) * r * uPx);
    float ks = coc(s.a);
    if (s.a > c0.a) ks = min(ks, k0);
    float w = smoothstep(r - 1.0, r + 0.5, ks);
    acc += s.rgb * s.rgb * w; ws += w;
  }
  gl_FragColor = vec4(sqrt(acc / ws), c0.a);
}`;

/* ---- 内蔵の LUT 20 種。App/Camera/LUT.swift の BuiltinLUT.transform をそのまま移した（式・係数・順番が同じ）。
   アプリでは 33³ の格子にしてから Core Image で補間して当てる。ここでは画素ごとに式を直接計算する（違いは格子の補間の分だけ）。
   名前と説明も LUT.swift の name・detail と同じ（4 つ目は英語ページ用の説明）。LUT.swift を変えたらここも合わせる */
const LUTS = [
  ['shizuka', 'Sotto', 'コントラストと色を少し抑える', 'Slightly softer contrast and color'],
  ['warm', 'Warm', '赤・黄に寄せる', 'Toward red and yellow'],
  ['cool', 'Cool', '青に寄せる', 'Toward blue'],
  ['film', 'Film', '黒を浮かせて少し色あせ', 'Lifted blacks, slightly faded'],
  ['crisp', 'Crisp', 'コントラストと色を強める', 'Stronger contrast and color'],
  ['mono', 'Mono', '白黒', 'Black and white'],
  ['tealOrange', 'Teal & Orange', '影を青緑、肌と明るい所を橙に', 'Teal shadows, orange skin and highlights'],
  ['bleach', 'Bleach', '色を抜いてコントラストを強く', 'Desaturated with strong contrast'],
  ['cross', 'Cross', '緑と黄に寄せ、影を浅く', 'Toward green and yellow, lighter shadows'],
  ['faded', 'Faded', '黒を大きく浮かせて淡く', 'Strongly lifted blacks, pale'],
  ['golden', 'Golden', '夕方の金色', 'Golden evening light'],
  ['night', 'Night', '青く沈んだ夜の色', 'Deep blue night tones'],
  ['sepia', 'Sepia', '茶色の単色', 'Brown monochrome'],
  ['noir', 'Noir', '強いコントラストの白黒', 'High-contrast black and white'],
  ['pastel', 'Pastel', '明るく淡い色', 'Bright, soft colors'],
  ['vivid', 'Vivid', '色を強く鮮やかに', 'Strong, vivid colors'],
  ['matte', 'Matte', '白と黒を抑えた落ち着いた色', 'Muted whites and blacks, calm colors'],
  ['emerald', 'Emerald', '緑を深く、影を緑に', 'Deep greens, green shadows'],
  ['rose', 'Rose', '赤紫に寄せたやわらかい色', 'Soft, toward magenta'],
  ['tobacco', 'Tobacco', '茶に寄せた渋い色', 'Subdued, toward brown'],
];

const LUT_GLSL = `
// App/Camera/LUT.swift の BuiltinLUT と同じ式（mirrors LUT.swift）。番号は LUTS の並び＝ CaseIterable の順
float lLuma(vec3 c){ return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b; }
vec3 lSat(vec3 c, float s){ float y = lLuma(c); return vec3(y) + (c - vec3(y)) * s; }
float lCrv(float x, float k){ float s = x * x * (3.0 - 2.0 * x); return x + (s - x) * k; }
vec3 lCrv3(vec3 c, float k){ return vec3(lCrv(c.r, k), lCrv(c.g, k), lCrv(c.b, k)); }
vec3 lSplit(vec3 c, vec3 sh, vec3 hi){ float y = clamp(lLuma(c), 0.0, 1.0); float ws = (1.0 - y) * (1.0 - y), wh = y * y; return c + sh * ws + hi * wh; }
float lRng(float x, float lift, float top){ return lift + x * (top - lift); }
vec3 applyLUT(int id, vec3 c){
  float r = c.r, g = c.g, b = c.b; vec3 v;
  if (id == 0) { v = lSat(c, 0.82); r = 0.035 + v.r * 0.93; g = 0.035 + v.g * 0.93; b = 0.04 + v.b * 0.93; }
  else if (id == 1) { r = r * 1.06 + 0.01; g = g * 1.01; b = b * 0.9; }
  else if (id == 2) { r = r * 0.92; g = g * 0.99; b = b * 1.06 + 0.01; }
  else if (id == 3) { v = lSat(c, 0.86); r = lCrv(v.r, 0.35); g = lCrv(v.g, 0.35); b = lCrv(v.b, 0.3);
    r = 0.07 + r * 0.88; g = 0.075 + g * 0.87; b = 0.06 + b * 0.86; }
  else if (id == 4) { v = lSat(lCrv3(c, 0.55), 1.18); r = v.r; g = v.g; b = v.b; }
  else if (id == 5) { float y = lCrv(lLuma(c), 0.3); r = y; g = y; b = y; }
  else if (id == 6) { v = lCrv3(c, 0.3); v = lSplit(v, vec3(-0.05, 0.02, 0.06), vec3(0.06, 0.015, -0.05)); v = lSat(v, 1.1); r = v.r; g = v.g; b = v.b; }
  else if (id == 7) { v = lCrv3(lSat(c, 0.45), 0.7); r = v.r; g = v.g; b = v.b; }
  else if (id == 8) { r = lCrv(r, 0.5); g = lCrv(g, 0.25) * 1.03 + 0.01; b = lRng(b, 0.08, 0.86); v = lSat(vec3(r, g, b), 1.1); r = v.r; g = v.g; b = v.b; }
  else if (id == 9) { v = lSat(c, 0.8); r = lRng(v.r, 0.12, 0.95); g = lRng(v.g, 0.12, 0.95); b = lRng(v.b, 0.13, 0.95); }
  else if (id == 10) { r = r * 1.06 + 0.02; g = g * 1.02 + 0.01; b = b * 0.86;
    v = lSplit(vec3(r, g, b), vec3(0.01, 0.0, -0.02), vec3(0.03, 0.015, -0.03)); v = lSat(v, 1.05); r = v.r; g = v.g; b = v.b; }
  else if (id == 11) { v = lSat(c, 0.6); r = v.r * 0.78; g = v.g * 0.86; b = v.b * 0.98 + 0.03; r = lCrv(r, 0.2); g = lCrv(g, 0.2); b = lCrv(b, 0.2); }
  else if (id == 12) { float y = lCrv(lLuma(c), 0.2); r = y * 1.07 + 0.03; g = y * 0.95 + 0.02; b = y * 0.78 + 0.01; }
  else if (id == 13) { float y = lCrv(lCrv(lLuma(c), 0.8), 0.5); float w = lRng(y, 0.02, 1.0); r = w; g = w; b = w; }
  else if (id == 14) { v = lSat(c, 0.7); r = lRng(v.r, 0.12, 1.0) + 0.01; g = lRng(v.g, 0.12, 1.0); b = lRng(v.b, 0.12, 1.0) + 0.015; }
  else if (id == 15) { v = lSat(lCrv3(c, 0.25), 1.35); r = v.r; g = v.g; b = v.b; }
  else if (id == 16) { r = lCrv(r, 0.2); g = lCrv(g, 0.2); b = lCrv(b, 0.2);
    r = lRng(r, 0.06, 0.92); g = lRng(g, 0.06, 0.92); b = lRng(b, 0.065, 0.92); v = lSat(vec3(r, g, b), 0.9); r = v.r; g = v.g; b = v.b; }
  else if (id == 17) { r = lCrv(r, 0.3); g = lCrv(g, 0.3) * 1.03; b = lCrv(b, 0.3) * 0.97;
    v = lSplit(vec3(r, g, b), vec3(-0.02, 0.035, 0.01), vec3(0.0, 0.01, -0.01)); v = lSat(v, 0.95); r = v.r; g = v.g; b = v.b; }
  else if (id == 18) { r = r * 1.04 + 0.02; g = g * 0.97; b = b + 0.02;
    v = lSplit(vec3(r, g, b), vec3(0.01, -0.01, 0.02), vec3(0.02, -0.01, 0.02)); v = lSat(v, 0.9); r = v.r; g = v.g; b = v.b; }
  else if (id == 19) { v = lSat(c, 0.75); r = v.r * 1.05 + 0.02; g = v.g * 0.98 + 0.01; b = v.b * 0.84;
    r = lCrv(r, 0.35); g = lCrv(g, 0.35); b = lCrv(b, 0.35); }
  return clamp(vec3(r, g, b), 0.0, 1.0);
}`;

/* 色見本だけは JS でも同じ式で出す（LUT.swift の swatch：transform(0.55, 0.5, 0.45)） */
const LUTJS = (() => {
  const luma = (r, g, b) => 0.2126 * r + 0.7152 * g + 0.0722 * b;
  const sat = (r, g, b, s) => { const y = luma(r, g, b); return [y + (r - y) * s, y + (g - y) * s, y + (b - y) * s]; };
  const crv = (x, k) => { const s = x * x * (3 - 2 * x); return x + (s - x) * k; };
  const split = (r, g, b, sh, hi) => { const y = Math.min(Math.max(luma(r, g, b), 0), 1); const ws = (1 - y) * (1 - y), wh = y * y; return [r + sh[0] * ws + hi[0] * wh, g + sh[1] * ws + hi[1] * wh, b + sh[2] * ws + hi[2] * wh]; };
  const rng = (x, l, t) => l + x * (t - l);
  return function (id, r, g, b) {
    switch (id) {
      case 'shizuka': [r, g, b] = sat(r, g, b, 0.82); r = 0.035 + r * 0.93; g = 0.035 + g * 0.93; b = 0.04 + b * 0.93; break;
      case 'warm': r = r * 1.06 + 0.01; g = g * 1.01; b = b * 0.9; break;
      case 'cool': r = r * 0.92; g = g * 0.99; b = b * 1.06 + 0.01; break;
      case 'film': [r, g, b] = sat(r, g, b, 0.86); r = crv(r, 0.35); g = crv(g, 0.35); b = crv(b, 0.3); r = 0.07 + r * 0.88; g = 0.075 + g * 0.87; b = 0.06 + b * 0.86; break;
      case 'crisp': r = crv(r, 0.55); g = crv(g, 0.55); b = crv(b, 0.55); [r, g, b] = sat(r, g, b, 1.18); break;
      case 'mono': { const y = crv(luma(r, g, b), 0.3); r = g = b = y; break; }
      case 'tealOrange': r = crv(r, 0.3); g = crv(g, 0.3); b = crv(b, 0.3); [r, g, b] = split(r, g, b, [-0.05, 0.02, 0.06], [0.06, 0.015, -0.05]); [r, g, b] = sat(r, g, b, 1.1); break;
      case 'bleach': [r, g, b] = sat(r, g, b, 0.45); r = crv(r, 0.7); g = crv(g, 0.7); b = crv(b, 0.7); break;
      case 'cross': r = crv(r, 0.5); g = crv(g, 0.25) * 1.03 + 0.01; b = rng(b, 0.08, 0.86); [r, g, b] = sat(r, g, b, 1.1); break;
      case 'faded': [r, g, b] = sat(r, g, b, 0.8); r = rng(r, 0.12, 0.95); g = rng(g, 0.12, 0.95); b = rng(b, 0.13, 0.95); break;
      case 'golden': r = r * 1.06 + 0.02; g = g * 1.02 + 0.01; b = b * 0.86; [r, g, b] = split(r, g, b, [0.01, 0, -0.02], [0.03, 0.015, -0.03]); [r, g, b] = sat(r, g, b, 1.05); break;
      case 'night': [r, g, b] = sat(r, g, b, 0.6); r = r * 0.78; g = g * 0.86; b = b * 0.98 + 0.03; r = crv(r, 0.2); g = crv(g, 0.2); b = crv(b, 0.2); break;
      case 'sepia': { const y = crv(luma(r, g, b), 0.2); r = y * 1.07 + 0.03; g = y * 0.95 + 0.02; b = y * 0.78 + 0.01; break; }
      case 'noir': { const y = crv(crv(luma(r, g, b), 0.8), 0.5); r = g = b = rng(y, 0.02, 1); break; }
      case 'pastel': [r, g, b] = sat(r, g, b, 0.7); r = rng(r, 0.12, 1) + 0.01; g = rng(g, 0.12, 1); b = rng(b, 0.12, 1) + 0.015; break;
      case 'vivid': r = crv(r, 0.25); g = crv(g, 0.25); b = crv(b, 0.25); [r, g, b] = sat(r, g, b, 1.35); break;
      case 'matte': r = crv(r, 0.2); g = crv(g, 0.2); b = crv(b, 0.2); r = rng(r, 0.06, 0.92); g = rng(g, 0.06, 0.92); b = rng(b, 0.065, 0.92); [r, g, b] = sat(r, g, b, 0.9); break;
      case 'emerald': r = crv(r, 0.3); g = crv(g, 0.3) * 1.03; b = crv(b, 0.3) * 0.97; [r, g, b] = split(r, g, b, [-0.02, 0.035, 0.01], [0, 0.01, -0.01]); [r, g, b] = sat(r, g, b, 0.95); break;
      case 'rose': r = r * 1.04 + 0.02; g = g * 0.97; b = b + 0.02; [r, g, b] = split(r, g, b, [0.01, -0.01, 0.02], [0.02, -0.01, 0.02]); [r, g, b] = sat(r, g, b, 0.9); break;
      case 'tobacco': [r, g, b] = sat(r, g, b, 0.75); r = r * 1.05 + 0.02; g = g * 0.98 + 0.01; b = b * 0.84; r = crv(r, 0.35); g = crv(g, 0.35); b = crv(b, 0.35); break;
    }
    const c = (x) => Math.min(Math.max(x, 0), 1);
    return [c(r), c(g), c(b)];
  };
})();

const LUTVIEW_FS = `
precision highp float;
varying vec2 vUv;
uniform sampler2D uImg;
uniform int uLut;
uniform float uStrength, uSplit, uDpr;
uniform vec2 uRes;
${LUT_GLSL}
void main(){
  vec3 c = texture2D(uImg, vUv).rgb;
  vec3 o = c;
  if (vUv.x >= uSplit) o = mix(c, applyLUT(uLut, c), uStrength);  // 強さ＝ CIDissolveTransition と同じ混ぜ方
  float px = abs(gl_FragCoord.x - uSplit * uRes.x);
  o = mix(o, vec3(1.0), 1.0 - smoothstep(0.6 * uDpr, 1.4 * uDpr, px));
  gl_FragColor = vec4(o, 1.0);
}`;

/* LUT の板：静物を 1 回だけ描いて取っておき、LUT・強さ・比べる位置が変わったときだけ最後の 1 枚を描き直す */
class LutPlate extends Plate {
  constructor(el) {
    super(el, { animated: false, scale: 1 });
    this.glOptions = { alpha: false };
    this.lut = LUTS.findIndex((l) => l[0] === (el.dataset.default || 'tealOrange'));
    this.strength = 1;
    this.split = 0.5;
    this.sceneDirty = true;
    this.buildUI();
    this.start();
  }
  buildUI() {
    const el = this.el;
    const chips = el.querySelector('.chips');
    const detail = el.querySelector('.lutdetail');
    const tag = el.querySelector('.tag.r');
    chips.innerHTML = '';
    this.chipEls = LUTS.map(([id, name, d], i) => {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'chip';
      b.setAttribute('role', 'radio');
      b.setAttribute('aria-describedby', detail.id);
      const s = LUTJS(id, 0.55, 0.5, 0.45);
      const sw = document.createElement('i');
      sw.setAttribute('aria-hidden', 'true');
      sw.style.background = `rgb(${s.map((x) => Math.round(x * 255)).join(',')})`;
      b.append(sw, document.createTextNode(name));
      b.addEventListener('click', () => this.pick(i, true));
      b.addEventListener('keydown', (e) => {
        const k = e.key;
        let j = -1;
        if (k === 'ArrowRight' || k === 'ArrowDown') j = (i + 1) % LUTS.length;
        if (k === 'ArrowLeft' || k === 'ArrowUp') j = (i - 1 + LUTS.length) % LUTS.length;
        if (k === 'Home') j = 0;
        if (k === 'End') j = LUTS.length - 1;
        if (j >= 0) { e.preventDefault(); this.pick(j, true); this.chipEls[j].focus(); }
      });
      chips.appendChild(b);
      return b;
    });
    this.pick(this.lut, false);
    const st = el.querySelector('.strength');
    const stv = el.querySelector('.strength-v');
    st.addEventListener('input', () => { this.strength = st.value / 100; stv.textContent = st.value + '%'; this.request(); });
    // 比べる位置：画面を引くか、つまみを矢印キーで
    const stage = el.querySelector('.stage');
    const handle = el.querySelector('.handle');
    const setSplit = (v) => {
      this.split = Math.min(Math.max(v, 0.04), 0.96);
      handle.style.left = (this.split * 100) + '%';
      handle.setAttribute('aria-valuenow', String(Math.round(this.split * 100)));
      handle.setAttribute('aria-valuetext', TX.split(Math.round(this.split * 100)));
      this.request();
    };
    this.setSplit = setSplit;
    let drag = false;
    const fromEvent = (e) => { const r = stage.getBoundingClientRect(); setSplit((e.clientX - r.left) / r.width); };
    stage.addEventListener('pointerdown', (e) => { drag = true; stage.setPointerCapture(e.pointerId); fromEvent(e); });
    stage.addEventListener('pointermove', (e) => { if (drag) fromEvent(e); });
    stage.addEventListener('pointerup', () => { drag = false; });
    stage.addEventListener('pointercancel', () => { drag = false; });
    handle.addEventListener('keydown', (e) => {
      const step = e.shiftKey ? 0.1 : 0.02;
      if (e.key === 'ArrowLeft' || e.key === 'ArrowDown') { e.preventDefault(); setSplit(this.split - step); }
      if (e.key === 'ArrowRight' || e.key === 'ArrowUp') { e.preventDefault(); setSplit(this.split + step); }
      if (e.key === 'Home') { e.preventDefault(); setSplit(0); }
      if (e.key === 'End') { e.preventDefault(); setSplit(1); }
    });
    setSplit(0.5);
    this.tagEl = tag;
    this.detailEl = detail;
  }
  pick(i, user) {
    this.lut = i;
    this.chipEls.forEach((b, j) => {
      b.setAttribute('aria-checked', String(i === j));
      b.tabIndex = i === j ? 0 : -1;
    });
    this.el.querySelector('.tag.r').textContent = LUTS[i][1];
    this.el.querySelector('.lutdetail').textContent = `${LUTS[i][1]}${TX.sep}${LUTS[i][EN ? 3 : 2]}`;
    if (user) this.chipEls[i].scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: RM.matches ? 'auto' : 'smooth' });
    else { const row = this.chipEls[i].parentElement; if (row.scrollWidth > row.clientWidth) row.scrollLeft = this.chipEls[i].offsetLeft - row.offsetLeft - 20; }
    this.request();
  }
  init(gl) {
    this.quad = glQuad(gl);
    this.pScene = glProgram(gl, QUAD_VS, SCENE_FS);
    this.pDof = glProgram(gl, QUAD_VS, DOF_FS);
    this.pView = glProgram(gl, QUAD_VS, LUTVIEW_FS);
    this.tScene = this.tDof = null;
    this.sceneDirty = true;
  }
  resize() {
    const gl = this.gl;
    this.fit();
    const w = Math.round(this.canvas.width * 0.75), h = Math.round(this.canvas.height * 0.75);
    if (!this.tScene || this.tScene.w !== w || this.tScene.h !== h) {
      this.tScene = glTarget(gl, w, h, this.tScene);
      this.tDof = glTarget(gl, w, h, this.tDof);
      this.sceneDirty = true;
    }
  }
  draw() {
    const gl = this.gl;
    if (this.sceneDirty) {
      this.sceneDirty = false;
      const { w, h } = this.tScene;
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.tScene.fbo);
      gl.viewport(0, 0, w, h);
      gl.useProgram(this.pScene.p);
      gl.uniform2f(this.pScene.u.uRes, w, h);
      gl.uniform1f(this.pScene.u.uTime, 3.0);
      gl.uniform3f(this.pScene.u.uJit, 0, 0, 0);
      gl.uniform1f(this.pScene.u.uExpo, 1.0);
      this.quad();
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.tDof.fbo);
      gl.useProgram(this.pDof.p);
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, this.tScene.tex);
      gl.uniform1i(this.pDof.u.uTex, 0);
      gl.uniform2f(this.pDof.u.uPx, 1 / w, 1 / h);
      const maxR = h * 0.016;
      gl.uniform1f(this.pDof.u.uFocus, 1.0);
      gl.uniform1f(this.pDof.u.uK, maxR * 1.2);
      gl.uniform1f(this.pDof.u.uMaxR, maxR);
      this.quad();
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    gl.useProgram(this.pView.p);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, this.tDof.tex);
    gl.uniform1i(this.pView.u.uImg, 0);
    gl.uniform1i(this.pView.u.uLut, this.lut);
    gl.uniform1f(this.pView.u.uStrength, this.strength);
    gl.uniform1f(this.pView.u.uSplit, this.split);
    gl.uniform1f(this.pView.u.uDpr, DPR());
    gl.uniform2f(this.pView.u.uRes, this.canvas.width, this.canvas.height);
    this.quad();
  }
  fallback() {
    this.say(TX.noGLLut);
  }
}

/* ---- Pro の冒頭：ライブのファインダー ----
   1. 静物を描く（距離を a に）  2. 被写界深度（ピントの距離で変わる）  3. 画面に出す：ピーキング（ラプラシアン）・ゼブラ・フォルスカラーは
   この画の画素から毎コマ計算する（シェーダー）  4. 小さく縮めて readPixels し、ヒストグラムとウェーブフォームを JS で数える */
const VIEW_FS = `
precision highp float;
varying vec2 vUv;
uniform sampler2D uImg;
uniform sampler2D uLap;
uniform vec2 uImgPx;
uniform float uPeak, uZebra, uFalse, uTime, uDpr;
#define PK_LO 0.07
#define PK_HI 0.14
#define PK_R0 2.1
#define PK_R1 3.3
float luma(vec3 c){ return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float Lp(vec2 o){ return texture2D(uLap, vUv + o * uImgPx).r * 0.25; }
vec3 falseColor(float y){
  float i = y * 100.0;
  vec3 g = vec3(0.12 + y * 0.6);
  if (i < 2.5) return vec3(0.45, 0.2, 0.65);   // 黒つぶれ
  if (i < 10.0) return vec3(0.12, 0.38, 0.9);  // 暗部
  if (i >= 40.0 && i < 50.0) return vec3(0.2, 0.72, 0.3);  // 中間の灰（18%）
  if (i >= 60.0 && i < 70.0) return vec3(0.95, 0.5, 0.65); // 肌＋1 段
  if (i >= 90.0 && i < 97.0) return vec3(0.95, 0.85, 0.15); // 明部
  if (i >= 97.0) return vec3(0.92, 0.15, 0.12);             // 白とび
  return g;
}
void main(){
  vec3 c = texture2D(uImg, vUv).rgb;
  float y = luma(c);
  vec3 o = uFalse > 0.5 ? falseColor(y) : c;
  if (uZebra > 0.5 && y >= 0.95) {
    float s = step(0.5, fract((gl_FragCoord.x + gl_FragCoord.y) / (9.0 * uDpr) - uTime * 0.6));
    o = mix(o, vec3(s), 0.8);
  }
  if (uPeak > 0.5) {
    // ラプラシアン（前の段で計算済み）を、まわり 12 点の平均と比べる。
    // 縁は細い線なので、まわりの平均は中心よりずっと小さい。木目のような細かい模様は、まわりも同じくらい強い → 付けない
    float lc = Lp(vec2(0.0));
    float ring = 0.0;
    for (int i = 0; i < 12; i++) {
      float fi = float(i);
      float a = fi * 0.5235988 + (fi >= 6.0 ? 0.2618 : 0.0);
      float r = fi >= 6.0 ? 4.5 : 2.5;
      ring += Lp(vec2(cos(a), sin(a)) * r);
    }
    ring /= 12.0;
    float pk = smoothstep(PK_LO, PK_HI, lc) * smoothstep(PK_R0, PK_R1, lc / (ring + 0.004));
    o = mix(o, vec3(1.0, 0.18, 0.12), pk);
  }
  gl_FragColor = vec4(o, 1.0);
}`;
/* ピーキングの下ごしらえ：|ラプラシアン| を 4 倍して r に（ボケの半径の 2 乗で弱まるので、ボケた縁には付きにくい） */
const LAP_FS = `
precision highp float;
varying vec2 vUv;
uniform sampler2D uImg;
uniform vec2 uImgPx;
float L(vec2 o){ return dot(texture2D(uImg, vUv + o * uImgPx).rgb, vec3(0.2126, 0.7152, 0.0722)); }
void main(){
  float n4 = L(vec2(-1.0, 0.0)) + L(vec2(1.0, 0.0)) + L(vec2(0.0, 1.0)) + L(vec2(0.0, -1.0));
  float d4 = L(vec2(-1.0, 1.0)) + L(vec2(1.0, 1.0)) + L(vec2(-1.0, -1.0)) + L(vec2(1.0, -1.0));
  float lap = abs(8.0 * L(vec2(0.0)) - n4 - d4) / 3.0;
  gl_FragColor = vec4(min(lap * 4.0, 1.0), 0.0, 0.0, 1.0);
}`;
const DOWN_FS = `
precision mediump float;
varying vec2 vUv;
uniform sampler2D uImg;
uniform vec2 uPx;
void main(){
  vec3 c = texture2D(uImg, vUv + vec2(-0.25, -0.25) * uPx).rgb + texture2D(uImg, vUv + vec2(0.25, -0.25) * uPx).rgb
         + texture2D(uImg, vUv + vec2(-0.25, 0.25) * uPx).rgb + texture2D(uImg, vUv + vec2(0.25, 0.25) * uPx).rgb;
  gl_FragColor = vec4(c * 0.25, 1.0);
}`;

const FOCUS_MIN = 0.3, FOCUS_MAX = 4.0;
const sliderToM = (v) => FOCUS_MIN * Math.pow(FOCUS_MAX / FOCUS_MIN, v / 1000);
const mToSlider = (m) => Math.round(1000 * Math.log(m / FOCUS_MIN) / Math.log(FOCUS_MAX / FOCUS_MIN));

class Viewfinder extends Plate {
  constructor(el) {
    super(el, { animated: true, scale: 0.6, minScale: 0.3, maxScale: 0.85 });
    this.glOptions = { alpha: false };
    this.on = { peak: true, zebra: false, false: false, hist: false, wave: false };  // 最初はピーキングだけ。ほかは押して出す
    this.focus = 0.95;       // 目標
    this.focusCur = 0.95;    // レンズが動く途中
    this.frameNo = 0;
    this.hud = el.querySelector('.vf-focus');
    this.clipEl = el.querySelector('.vf-clip');
    this.histC = el.querySelector('canvas.hist');
    this.waveC = el.querySelector('canvas.wave');
    this.legend = document.querySelector('.fc-legend');
    this.slider = document.querySelector('#focus');
    this.sliderV = document.querySelector('#focus-v');
    this.mark = el.querySelector('.af');
    document.querySelectorAll('.pill[data-k]').forEach((b) => {
      const k = b.dataset.k;
      b.setAttribute('aria-pressed', String(this.on[k]));
      b.addEventListener('click', () => {
        this.on[k] = !this.on[k];
        b.setAttribute('aria-pressed', String(this.on[k]));
        this.applyToggles();
        this.needResize = true;
        this.request();
      });
    });
    new ResizeObserver(() => { this.needResize = true; this.request(); }).observe(el.querySelector('.scopes'));
    this.slider.addEventListener('input', () => this.setFocus(sliderToM(+this.slider.value), false));
    this.canvas.addEventListener('click', (e) => this.tapFocus(e));
    this.applyToggles();
    this.setFocus(this.focus, true);
    this.start();
  }
  applyToggles() {
    this.histC.hidden = !this.on.hist;
    this.waveC.hidden = !this.on.wave;
    this.histC.parentElement.hidden = !(this.on.hist || this.on.wave);
    if (this.legend) this.legend.hidden = !this.on.false;
  }
  setFocus(m, fromCode) {
    this.focus = m;
    if (RM.matches || !this.isLive()) this.focusCur = m;
    const txt = m.toFixed(2);
    this.sliderV.textContent = txt + ' m';
    this.slider.setAttribute('aria-valuetext', txt + TX.meters);
    if (fromCode) this.slider.value = mToSlider(m);
    this.request();
  }
  /* 押した所の距離を、1 枚目（距離入り）から 1 画素だけ読む */
  tapFocus(e) {
    if (!this.ok || !this.tScene) return;
    const r = this.canvas.getBoundingClientRect();
    const u = (e.clientX - r.left) / r.width, v = 1 - (e.clientY - r.top) / r.height;
    const gl = this.gl;
    const px = new Uint8Array(4);
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.tScene.fbo);
    gl.readPixels(Math.floor(u * this.tScene.w), Math.floor(v * this.tScene.h), 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, px);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    const d = Math.min(Math.max(px[3] / 255 * SCENE_FAR, FOCUS_MIN), FOCUS_MAX);
    this.setFocus(d, true);
    if (this.mark) {
      this.mark.style.left = (u * 100) + '%';
      this.mark.style.top = ((1 - v) * 100) + '%';
      this.mark.classList.remove('show');
      void this.mark.offsetWidth;
      this.mark.classList.add('show');
    }
  }
  init(gl) {
    this.quad = glQuad(gl);
    this.pScene = glProgram(gl, QUAD_VS, SCENE_FS);
    this.pDof = glProgram(gl, QUAD_VS, DOF_FS);
    this.pView = glProgram(gl, QUAD_VS, VIEW_FS);
    this.pDown = glProgram(gl, QUAD_VS, DOWN_FS);
    this.pLap = glProgram(gl, QUAD_VS, LAP_FS);
    this.tScene = this.tDof = this.tLap = this.tSmall = null;
  }
  resize() {
    const gl = this.gl, c = this.canvas;
    const W = Math.max(1, Math.round(c.clientWidth * DPR())), H = Math.max(1, Math.round(c.clientHeight * DPR()));
    if (c.width !== W || c.height !== H) { c.width = W; c.height = H; }
    const w = Math.max(16, Math.round(W * this.scale)), h = Math.max(16, Math.round(H * this.scale));
    if (!this.tScene || this.tScene.w !== w || this.tScene.h !== h) {
      this.tScene = glTarget(gl, w, h, this.tScene);
      this.tDof = glTarget(gl, w, h, this.tDof);
      this.tLap = glTarget(gl, w, h, this.tLap);
    }
    const sw = 128, sh = Math.max(8, Math.round(128 * H / W));
    if (!this.tSmall || this.tSmall.h !== sh) {
      this.tSmall = glTarget(gl, sw, sh, this.tSmall);
      this.pix = new Uint8Array(sw * sh * 4);
    }
    for (const cv of [this.histC, this.waveC]) {
      const bw = Math.round(cv.clientWidth * DPR()), bh = Math.round(cv.clientHeight * DPR());
      if (bw && (cv.width !== bw || cv.height !== bh)) { cv.width = bw; cv.height = bh; }
    }
  }
  draw(dt, live) {
    const gl = this.gl;
    const t = this.time;
    // ピント送り：1/距離で追う（実際のレンズの動きに近い）
    if (live) {
      const a = 1 / this.focusCur, b = 1 / this.focus;
      this.focusCur = 1 / (a + (b - a) * Math.min(1, dt * 7));
      if (Math.abs(this.focusCur - this.focus) > 0.002) this.request();
    } else this.focusCur = this.focus;
    this.hud.textContent = 'MF ' + this.focusCur.toFixed(2) + 'm';
    const { w, h } = this.tScene;
    // 1. 静物
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.tScene.fbo);
    gl.viewport(0, 0, w, h);
    gl.useProgram(this.pScene.p);
    gl.uniform2f(this.pScene.u.uRes, w, h);
    gl.uniform1f(this.pScene.u.uTime, t + 3.0);
    const j = RM.matches ? [0, 0, 0] : [0.004 * Math.sin(t * 0.9) + 0.0015 * Math.sin(t * 2.7), 0.003 * Math.sin(t * 1.3 + 1.0), 0.002 * Math.sin(t * 0.5)];
    gl.uniform3f(this.pScene.u.uJit, j[0], j[1], j[2]);
    gl.uniform1f(this.pScene.u.uExpo, 1.0);
    this.quad();
    // 2. 被写界深度（f/1.8 相当の見え方）
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.tDof.fbo);
    gl.useProgram(this.pDof.p);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, this.tScene.tex);
    gl.uniform1i(this.pDof.u.uTex, 0);
    gl.uniform2f(this.pDof.u.uPx, 1 / w, 1 / h);
    const maxR = h * 0.022;
    gl.uniform1f(this.pDof.u.uFocus, this.focusCur);
    gl.uniform1f(this.pDof.u.uK, maxR * 1.25);
    gl.uniform1f(this.pDof.u.uMaxR, maxR);
    this.quad();
    // 3. ピーキングの下ごしらえ（オンのときだけ）
    if (this.on.peak) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, this.tLap.fbo);
      gl.useProgram(this.pLap.p);
      gl.bindTexture(gl.TEXTURE_2D, this.tDof.tex);
      gl.uniform1i(this.pLap.u.uImg, 0);
      gl.uniform2f(this.pLap.u.uImgPx, 1 / w, 1 / h);
      this.quad();
    }
    // 4. 画面へ（確認の表示はここで画素から）
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    gl.useProgram(this.pView.p);
    gl.activeTexture(gl.TEXTURE1);
    gl.bindTexture(gl.TEXTURE_2D, this.tLap.tex);
    gl.uniform1i(this.pView.u.uLap, 1);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, this.tDof.tex);
    gl.uniform1i(this.pView.u.uImg, 0);
    gl.uniform2f(this.pView.u.uImgPx, 1 / w, 1 / h);
    gl.uniform1f(this.pView.u.uPeak, this.on.peak ? 1 : 0);
    gl.uniform1f(this.pView.u.uZebra, this.on.zebra ? 1 : 0);
    gl.uniform1f(this.pView.u.uFalse, this.on.false ? 1 : 0);
    gl.uniform1f(this.pView.u.uTime, t);
    gl.uniform1f(this.pView.u.uDpr, DPR());
    this.quad();
    // 5. 縮めて読む（2 コマに 1 回。止まっているときは毎回）
    this.frameNo++;
    if (!live || this.frameNo % 2 === 0) this.scopes();
  }
  scopes() {
    const gl = this.gl, s = this.tSmall;
    gl.bindFramebuffer(gl.FRAMEBUFFER, s.fbo);
    gl.viewport(0, 0, s.w, s.h);
    gl.useProgram(this.pDown.p);
    gl.bindTexture(gl.TEXTURE_2D, this.tDof.tex);
    gl.uniform1i(this.pDown.u.uImg, 0);
    gl.uniform2f(this.pDown.u.uPx, 1 / s.w, 1 / s.h);
    this.quad();
    gl.readPixels(0, 0, s.w, s.h, gl.RGBA, gl.UNSIGNED_BYTE, this.pix);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    const px = this.pix, n = s.w * s.h, B = 64;
    const hr = new Float32Array(B), hg = new Float32Array(B), hb = new Float32Array(B), hy = new Float32Array(B);
    const ROWS = 72, wv = new Float32Array(s.w * ROWS);
    let clip = 0;
    for (let i = 0; i < n; i++) {
      const r = px[i * 4], g = px[i * 4 + 1], b = px[i * 4 + 2];
      const y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      hr[r >> 2]++; hg[g >> 2]++; hb[b >> 2]++; hy[Math.min(63, y / 4 | 0)]++;
      if (y >= 247.35) clip++;  // 97% 以上＝フォルスカラーの白とびと同じ
      const x = i % s.w;
      wv[Math.min(ROWS - 1, (y / 256 * ROWS) | 0) * s.w + x]++;
    }
    this.clipEl.textContent = TX.clip + (clip / n * 100).toFixed(1) + '%';
    if (this.on.hist) this.drawHist(hr, hg, hb, hy, n);
    if (this.on.wave) this.drawWave(wv, s.w, ROWS, s.h);
  }
  drawHist(hr, hg, hb, hy, n) {
    const cv = this.histC, c = cv.getContext('2d'), W = cv.width, H = cv.height, B = hr.length;
    c.clearRect(0, 0, W, H);
    c.fillStyle = 'rgba(0,0,0,.62)'; c.fillRect(0, 0, W, H);
    c.strokeStyle = 'rgba(255,255,255,.14)'; c.lineWidth = 1;
    for (let k = 1; k < 4; k++) { const x = Math.round(W * k / 4) + 0.5; c.beginPath(); c.moveTo(x, 0); c.lineTo(x, H); c.stroke(); }
    let mx = 1;
    for (let i = 1; i < B - 1; i++) mx = Math.max(mx, hr[i], hg[i], hb[i]);
    const pad = 4 * DPR(), ih = H - pad * 2;
    const path = (h) => { c.beginPath(); c.moveTo(0, H - pad); for (let i = 0; i < B; i++) { const x = (i + 0.5) / B * W; c.lineTo(x, H - pad - Math.min(1, h[i] / mx) * ih); } c.lineTo(W, H - pad); c.closePath(); };
    c.globalCompositeOperation = 'lighter';
    [[hr, 'rgba(255,70,60,.55)'], [hg, 'rgba(60,220,90,.5)'], [hb, 'rgba(70,120,255,.6)']].forEach(([h, col]) => { path(h); c.fillStyle = col; c.fill(); });
    c.globalCompositeOperation = 'source-over';
    path(hy); c.strokeStyle = 'rgba(255,255,255,.85)'; c.lineWidth = 1 * DPR(); c.stroke();
  }
  drawWave(wv, cols, rows, srcH) {
    const cv = this.waveC, c = cv.getContext('2d'), W = cv.width, H = cv.height;
    if (!this.waveImg || this.waveImg.width !== cols) {
      this.waveBuf = document.createElement('canvas');
      this.waveBuf.width = cols; this.waveBuf.height = rows;
      this.waveImg = this.waveBuf.getContext('2d').createImageData(cols, rows);
    }
    const d = this.waveImg.data, k = 3.2 / srcH * rows / 6;
    for (let r = 0; r < rows; r++) for (let x = 0; x < cols; x++) {
      const v = 1 - Math.exp(-wv[r * cols + x] * k);
      const o = ((rows - 1 - r) * cols + x) * 4;
      d[o] = 150 * v + 40 * v * v; d[o + 1] = 255 * v; d[o + 2] = 160 * v + 60 * v * v; d[o + 3] = 255 * Math.min(1, v * 1.6);
    }
    this.waveBuf.getContext('2d').putImageData(this.waveImg, 0, 0);
    c.clearRect(0, 0, W, H);
    c.fillStyle = 'rgba(0,0,0,.62)'; c.fillRect(0, 0, W, H);
    const pad = 4 * DPR();
    c.strokeStyle = 'rgba(255,255,255,.16)'; c.lineWidth = 1;
    c.fillStyle = 'rgba(255,255,255,.5)'; c.font = `${9 * DPR()}px ui-monospace, Menlo, monospace`;
    [[1, '100'], [0.5, '50'], [0, '0']].forEach(([f, lab]) => { const y = Math.round(pad + (1 - f) * (H - 2 * pad)) + 0.5; c.beginPath(); c.moveTo(0, y); c.lineTo(W, y); c.stroke(); c.fillText(lab, 3 * DPR(), y + (f === 1 ? 10 * DPR() : -3 * DPR())); });
    c.imageSmoothingEnabled = true;
    c.globalCompositeOperation = 'lighter';
    c.drawImage(this.waveBuf, 0, pad, W, H - 2 * pad);
    c.globalCompositeOperation = 'source-over';
  }
  fallback() {
    this.say(TX.noGLVf);
    this.histC.hidden = this.waveC.hidden = this.histC.parentElement.hidden = true;
  }
}
/* ---- おまかせの冒頭：インクの粒。カシャの大きな波形 → しずかに平らな線 → レンズの輪と「Sotto」 ----
   粒は白い紙に乗算で重なる。粒ごとの種（seed）で動き出す時刻をずらす */
const INK_VS = `
attribute vec4 aSeed;   // x：横の位置、y：波の位相、z：ずらし、w：大きさ
attribute vec2 aC;      // 輪と文字の上の行き先（板の単位：縦 -1〜1）
attribute vec3 aInk;
uniform float uAsp, uAmp, uRelax, uGather, uTime, uPt;
uniform vec3 uLoud;
varying vec3 vInk;
varying float vA;
float ease(float x){ return x * x * x * (x * (x * 6.0 - 15.0) + 10.0); }
void main(){
  float u = aSeed.x;
  float x = (u * 2.0 - 1.0) * uAsp * 0.9;
  // カシャ：鋭く立ち上がって尾を引く 2 つの山
  float d0 = u - 0.36, d1 = u - 0.5;
  float e = 0.035;
  e = max(e, 0.86 * (d0 < 0.0 ? exp(d0 * 70.0) : exp(-d0 * 7.0)));
  e = max(e, 0.6 * (d1 < 0.0 ? exp(d1 * 55.0) : exp(-d1 * 5.0)));
  e *= 0.5 + 0.5 * abs(sin(u * 430.0 + aSeed.w * 2.0));
  e *= 1.0 + 0.09 * sin(uTime * 24.0 + u * 70.0);
  // 静まる：左から右へ、少しずつ
  float ri = clamp(uRelax * 1.7 - (0.45 * u + 0.25 * aSeed.z), 0.0, 1.0);
  float amp = uAmp * (1.0 - ease(ri));
  float ph = aSeed.y * 6.2831853;
  float y = amp * e * sin(ph) + 0.012 * sin(ph) * (1.0 - amp) + 0.006 * sin(uTime * 0.8 + u * 9.0) * (1.0 - amp);
  vec2 line = vec2(x, y);
  float gi = ease(clamp(uGather * 1.5 - aSeed.z * 0.5, 0.0, 1.0));
  vec2 d = aC - line;
  vec2 p = mix(line, aC, gi) + vec2(-d.y, d.x) * sin(gi * 3.14159) * 0.22 * (aSeed.w - 0.5);
  p += gi * 0.005 * vec2(sin(uTime * 0.7 + aSeed.x * 40.0), cos(uTime * 0.6 + aSeed.y * 40.0));
  gl_Position = vec4(p.x / uAsp, p.y, 0.0, 1.0);
  gl_PointSize = uPt * (0.6 + 0.9 * aSeed.w * aSeed.w);
  float lineness = (1.0 - amp) * (1.0 - gi);
  vInk = mix(aInk, uLoud, clamp(amp * 1.2, 0.0, 1.0) * 0.75);
  vA = (0.2 + 0.22 * aSeed.z) * mix(1.0, 0.13, lineness);
  // 波の細い所は粒が詰まるので薄く（太さに比例）
  vA *= mix(1.0, clamp(e * 3.2, 0.12, 1.0), amp * (1.0 - gi));
}`;
const INK_FS = `
precision mediump float;
varying vec3 vInk;
varying float vA;
void main(){
  vec2 q = gl_PointCoord * 2.0 - 1.0;
  float r = dot(q, q);
  if (r > 1.0) discard;
  float a = vA * (1.0 - r * r) * (0.8 + 0.2 * smoothstep(0.2, 1.0, r)); // 縁が少し濃いにじみ
  gl_FragColor = vec4(mix(vec3(1.0), vInk, a), 1.0);   // 乗算で重ねる（blendFunc DST_COLOR, ZERO）
}`;

const INKS = {
  char: [0.23, 0.19, 0.19],  // 墨（あたたかい）
  rose: [0.70, 0.33, 0.41],  // サイトのアクセント #a8485a に近い
  dusk: [0.36, 0.44, 0.58],
  ochre: [0.76, 0.58, 0.35],
  loud: [0.62, 0.2, 0.3],
};

/* 1 周 16 秒。t → 段階の値 */
const CYCLE = 16;
function inkTimeline(t) {
  t = ((t % CYCLE) + CYCLE) % CYCLE;
  const sm = (a, b, x) => { const k = Math.min(Math.max((x - a) / (b - a), 0), 1); return k * k * (3 - 2 * k); };
  const amp = sm(0.35, 0.5, t);
  const relax = Math.min(Math.max((t - 1.7) / 2.3, 0), 1);
  let gather = 0;
  if (t >= 4.9 && t < 8.1) gather = (t - 4.9) / 3.2;
  else if (t >= 8.1 && t < 14) gather = 1;
  else if (t >= 14) gather = 1 - (t - 14) / 2;
  const stage = gather > 0.35 ? 2 : (relax > 0.45 ? 1 : 0);
  return { amp, relax, gather, stage };
}

/* 輪と文字を描いて、塗った画素の上に粒の行き先を散らす */
function sampleMark(asp, n) {
  const S = 220; // 1 単位あたりの画素
  const W = Math.max(8, Math.round(2 * asp * S)), H = 2 * S;
  const cv = document.createElement('canvas');
  cv.width = W; cv.height = H;
  const c = cv.getContext('2d', { willReadFrequently: true });
  c.fillStyle = '#000'; c.fillRect(0, 0, W, H);
  const R = Math.min(0.7, asp * 0.82) * S;
  const cx = W / 2, cy = H / 2;
  c.strokeStyle = '#f00';
  c.lineWidth = R * 0.11;
  c.beginPath(); c.arc(cx, cy, R, 0, Math.PI * 2); c.stroke();
  c.lineWidth = R * 0.03;
  c.beginPath(); c.arc(cx, cy, R * 0.8, 0, Math.PI * 2); c.stroke();
  // 鏡筒の光（左上の細い弧）
  c.lineWidth = R * 0.025;
  c.beginPath(); c.arc(cx, cy, R * 0.68, Math.PI * 1.08, Math.PI * 1.42); c.stroke();
  c.fillStyle = '#0f0';
  let fs = R * 0.5;
  const font = (s) => `500 ${s}px "Hiragino Mincho ProN", "Yu Mincho", Georgia, "Times New Roman", serif`;
  c.font = font(fs);
  const tw = c.measureText('Sotto').width;
  fs *= Math.min(1, (R * 1.18) / tw);
  c.font = font(fs);
  c.textAlign = 'center';
  c.textBaseline = 'middle';
  c.fillText('Sotto', cx, cy + fs * 0.04);
  const img = c.getImageData(0, 0, W, H).data;
  const ring = [], text = [];
  for (let y = 0; y < H; y += 1) for (let x = 0; x < W; x += 1) {
    const i = (y * W + x) * 4;
    if (img[i + 1] > 110) text.push(x, y);
    else if (img[i] > 110) ring.push(x, y);
  }
  const pos = new Float32Array(n * 2), ink = new Float32Array(n * 3);
  const total = ring.length + text.length;
  // 文字は少し濃く（粒を多めに）
  const textShare = Math.min(0.42, (text.length * 1.6) / (ring.length + text.length * 1.6));
  for (let k = 0; k < n; k++) {
    const isText = Math.random() < textShare && text.length;
    const arr = isText ? text : ring;
    const j = (Math.random() * (arr.length / 2)) | 0;
    const px = arr[j * 2] + Math.random(), py = arr[j * 2 + 1] + Math.random();
    pos[k * 2] = px / S - asp;
    pos[k * 2 + 1] = 1 - py / S;
    const r = Math.random();
    const col = isText ? (r < 0.82 ? INKS.char : INKS.rose) : (r < 0.55 ? INKS.rose : r < 0.8 ? INKS.char : r < 0.92 ? INKS.dusk : INKS.ochre);
    ink.set(col, k * 3);
  }
  return { pos, ink, total };
}

class InkHero extends Plate {
  constructor(el) {
    super(el, { animated: true, scale: 1, minScale: 0.55, maxScale: 1 });
    this.glOptions = { alpha: false };
    this.steps = el.querySelectorAll('.steps li');
    this.asp = 0;
    this.start();
  }
  init(gl) {
    this.prog = glProgram(gl, INK_VS, INK_FS);
    gl.bindAttribLocation(this.prog.p, 1, 'aSeed');
    gl.bindAttribLocation(this.prog.p, 2, 'aC');
    gl.bindAttribLocation(this.prog.p, 3, 'aInk');
    gl.linkProgram(this.prog.p);
    const p = this.prog.p;
    ['uAsp', 'uAmp', 'uRelax', 'uGather', 'uTime', 'uPt', 'uLoud'].forEach((k) => { this.prog.u[k] = gl.getUniformLocation(p, k); });
    this.bSeed = gl.createBuffer();
    this.bC = gl.createBuffer();
    this.bInk = gl.createBuffer();
    this.n = 0;
    this.asp = 0;
  }
  resize() {
    const gl = this.gl;
    this.fit();
    const cw = this.canvas.clientWidth, ch = this.canvas.clientHeight;
    const asp = cw / Math.max(ch, 1);
    const n = Math.round(Math.min(26000, Math.max(9000, cw * ch * 0.05)));
    if (n !== this.n) {
      const seed = new Float32Array(n * 4);
      for (let i = 0; i < n * 4; i++) seed[i] = Math.random();
      gl.bindBuffer(gl.ARRAY_BUFFER, this.bSeed);
      gl.bufferData(gl.ARRAY_BUFFER, seed, gl.STATIC_DRAW);
    }
    if (n !== this.n || Math.abs(asp - this.asp) > 0.01) {
      const m = sampleMark(asp, n);
      gl.bindBuffer(gl.ARRAY_BUFFER, this.bC);
      gl.bufferData(gl.ARRAY_BUFFER, m.pos, gl.STATIC_DRAW);
      gl.bindBuffer(gl.ARRAY_BUFFER, this.bInk);
      gl.bufferData(gl.ARRAY_BUFFER, m.ink, gl.STATIC_DRAW);
    }
    this.n = n;
    this.asp = asp;
    this.ptBase = Math.max(2.2, Math.min(3.4, ch / 120)) * DPR() * this.scale;
  }
  draw(dt, live) {
    const gl = this.gl;
    const t = (RM.matches) ? 10 : this.time;
    const s = inkTimeline(t);
    this.steps.forEach((li, i) => li.classList.toggle('on', i === s.stage));
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    gl.clearColor(1, 1, 1, 1);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.DST_COLOR, gl.ZERO);
    gl.useProgram(this.prog.p);
    const u = this.prog.u;
    gl.uniform1f(u.uAsp, this.asp);
    gl.uniform1f(u.uAmp, s.amp);
    gl.uniform1f(u.uRelax, s.relax);
    gl.uniform1f(u.uGather, s.gather);
    gl.uniform1f(u.uTime, t);
    gl.uniform1f(u.uPt, this.ptBase);
    gl.uniform3fv(u.uLoud, INKS.loud);
    const bind = (b, loc, size) => { gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, size, gl.FLOAT, false, 0, 0); };
    bind(this.bSeed, 1, 4);
    bind(this.bC, 2, 2);
    bind(this.bInk, 3, 3);
    gl.disableVertexAttribArray(0);
    gl.drawArrays(gl.POINTS, 0, this.n);
    gl.disable(gl.BLEND);
  }
  /* WebGL が無いとき：2D で最後の形（輪と文字）を 1 枚だけ描く */
  fallback() {
    const old = this.canvas;
    const cv = document.createElement('canvas');
    cv.className = old.className;
    cv.setAttribute('role', 'img');
    cv.setAttribute('aria-label', old.getAttribute('aria-label') || '');
    old.replaceWith(cv);
    this.canvas = cv;
    const draw = () => {
      const w = cv.clientWidth, h = cv.clientHeight;
      if (!w || !h) return;
      cv.width = Math.round(w * DPR()); cv.height = Math.round(h * DPR());
      const c = cv.getContext('2d');
      c.fillStyle = '#fff'; c.fillRect(0, 0, cv.width, cv.height);
      c.globalCompositeOperation = 'multiply';
      const asp = w / h, n = 9000;
      const m = sampleMark(asp, n);
      const r = 1.3 * DPR();
      for (let k = 0; k < n; k++) {
        const x = (m.pos[k * 2] / asp * 0.5 + 0.5) * cv.width, y = (0.5 - m.pos[k * 2 + 1] * 0.5) * cv.height;
        const ink = m.ink.subarray(k * 3, k * 3 + 3);
        c.fillStyle = `rgba(${ink[0] * 255 | 0},${ink[1] * 255 | 0},${ink[2] * 255 | 0},0.35)`;
        c.beginPath(); c.arc(x, y, r, 0, 6.2832); c.fill();
      }
      this.steps.forEach((li, i) => li.classList.toggle('on', i === 2));
    };
    requestAnimationFrame(draw);
    if (this.pp) this.pp.hidden = true;
    this.say(null);
  }
}

const vf = document.querySelector('.vf');
if (vf) new Viewfinder(vf);
const ink = document.querySelector('.ink');
if (ink) new InkHero(ink);
const lut = document.querySelector('.lutplate');
if (lut) new LutPlate(lut);
})();
