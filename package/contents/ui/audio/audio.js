// Motor de áudio do player: toca as músicas da pasta local e desenha o visualizador.
// Recebe ordens do QML (wp.setPlaylist / wp.setSettings / wp.command) e publica o estado
// no título da página. Nenhuma requisição de rede.
"use strict";

const state = {
  settings: { volume: 0.6, shuffle: true, repeatCount: 0, autoplay: false, visualizer: true, accent: "#7fc4ff", visible: true },
  playlist: [],
  order: [],
  pos: -1,
  autoplayDone: false,
  repeatLeft: 0,
};

const audio = new Audio();
audio.preload = "metadata";

// ---------- estado para o QML ----------
function current() {
  return state.pos >= 0 ? state.playlist[state.order[state.pos]] : null;
}
function publish() {
  const c = current();
  document.title = JSON.stringify({
    ready: true,
    playing: !audio.paused,
    index: c ? state.order[state.pos] : -1,
    url: c ? c.url : "",
    name: c ? c.name : "",
    pos: audio.currentTime || 0,
    dur: isFinite(audio.duration) ? audio.duration : 0,
  });
}
// posição atualizada 1x por segundo, só enquanto toca
let ticker = null;
function updateTicker() {
  if (!audio.paused && !ticker) ticker = setInterval(publish, 1000);
  if (audio.paused && ticker) { clearInterval(ticker); ticker = null; }
}

// ---------- playlist ----------
function buildOrder() {
  const n = state.playlist.length;
  const o = [...Array(n).keys()];
  if (state.settings.shuffle) {
    for (let i = n - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [o[i], o[j]] = [o[j], o[i]];
    }
  }
  state.order = o;
}
function load(pos) {
  const n = state.playlist.length;
  if (!n) return false;
  state.pos = ((pos % n) + n) % n;
  state.repeatLeft = Math.max(0, state.settings.repeatCount);
  audio.src = current().url;
  return true;
}
function play() {
  if (!state.playlist.length) return;
  if (state.pos < 0 && !load(0)) return;
  viz.ensure();
  audio.play().catch(() => {});
}

const commands = {
  toggle() { audio.paused ? play() : audio.pause(); },
  next() { if (load(state.pos + 1)) play(); },
  prev() {
    if (audio.currentTime > 4) { audio.currentTime = 0; return; }
    if (load(state.pos - 1)) play();
  },
  seek(frac) {
    if (isFinite(audio.duration)) { audio.currentTime = Math.max(0, Math.min(1, frac)) * audio.duration; publish(); }
  },
  playIndex(i) {
    const p = state.order.indexOf(i);
    if (p >= 0 && load(p)) play();
  },
};

audio.addEventListener("ended", () => {
  const c = state.settings.repeatCount;
  if (c < 0) { audio.currentTime = 0; play(); }                              // sem parar
  else if (state.repeatLeft > 0) { state.repeatLeft--; audio.currentTime = 0; play(); }  // mais uma vez
  else commands.next();
});
for (const ev of ["play", "pause", "loadedmetadata", "emptied"]) {
  audio.addEventListener(ev, () => { publish(); updateTicker(); loop.wake(); });
}
audio.addEventListener("error", () => { if (state.playlist.length > 1) commands.next(); });

// ---------- visualizador (Web Audio) ----------
const canvas = document.getElementById("viz");
const g = canvas.getContext("2d");
const viz = {
  ctx: null, analyser: null, data: null, levels: null,
  ensure() {
    if (this.ctx) { this.ctx.resume(); return; }
    try {
      this.ctx = new AudioContext();
      const src = this.ctx.createMediaElementSource(audio);
      this.analyser = this.ctx.createAnalyser();
      this.analyser.fftSize = 2048;
      this.analyser.smoothingTimeConstant = 0.72;
      this.analyser.minDecibels = -88;
      this.analyser.maxDecibels = -22;
      src.connect(this.analyser);
      this.analyser.connect(this.ctx.destination);
      this.data = new Uint8Array(this.analyser.frequencyBinCount);
    } catch (e) {
      this.analyser = null;
    }
  },
  resize() {
    const r = devicePixelRatio || 1;
    canvas.width = Math.round(canvas.clientWidth * r);
    canvas.height = Math.round(canvas.clientHeight * r);
  },
  clear() { g.clearRect(0, 0, canvas.width, canvas.height); },
  draw() {
    this.clear();
    if (!this.analyser) return;
    this.analyser.getByteFrequencyData(this.data);
    const r = devicePixelRatio || 1;
    const W = canvas.width, H = canvas.height;
    // barras verticais crescendo a partir da base, como um equalizador
    const gap = 3 * r;
    const bars = Math.max(16, Math.floor((W + gap) / (7 * r + gap)));
    if (!this.levels || this.levels.length !== bars) this.levels = new Float32Array(bars);
    const bw = (W - gap * (bars - 1)) / bars;
    const floor = Math.max(2, Math.round(2 * r));
    // faixas em escala logarítmica de 40 Hz a 16 kHz: cada barra cobre a mesma "oitava visual"
    const hzPerBin = this.ctx.sampleRate / this.analyser.fftSize;
    const f0 = 40, f1 = 16000;
    const accent = "#" + String(state.settings.accent).replace("#", "").slice(-6);
    const grad = g.createLinearGradient(0, H, 0, 0);
    grad.addColorStop(0, accent + "8c");
    grad.addColorStop(1, accent);
    g.fillStyle = grad;
    for (let i = 0; i < bars; i++) {
      const lo = f0 * Math.pow(f1 / f0, i / bars);
      const hi = f0 * Math.pow(f1 / f0, (i + 1) / bars);
      const a = Math.max(1, Math.floor(lo / hzPerBin));
      const b = Math.max(a + 1, Math.ceil(hi / hzPerBin));
      let sum = 0, peak = 0;
      for (let k = a; k < b && k < this.data.length; k++) { sum += this.data[k]; peak = Math.max(peak, this.data[k]); }
      // mistura média e pico: estável nos graves, vivo nos agudos
      let v = (0.55 * sum / (b - a) + 0.45 * peak) / 255;
      // compensa a queda natural de energia nos agudos (+ ~5 dB no topo)
      v = Math.min(1, v * (0.9 + 0.45 * i / bars));
      // sobe rápido, desce suave
      const cur = this.levels[i];
      this.levels[i] = v > cur ? cur + (v - cur) * 0.6 : cur + (v - cur) * 0.18;
      const lv = Math.pow(this.levels[i], 1.15);
      const h = Math.max(floor, lv * H);
      const x = i * (bw + gap);
      const rr = Math.min(bw / 2, 3 * r);
      g.globalAlpha = 0.5 + 0.5 * lv;
      g.beginPath();
      g.roundRect(x, H - h, bw, h, [rr, rr, 1 * r, 1 * r]);
      g.fill();
    }
    g.globalAlpha = 1;
  },
};

// laço de desenho: 30 quadros/s, só quando toca, está visível e o visualizador está ligado
const loop = {
  running: false, last: 0,
  needed() { return !audio.paused && state.settings.visualizer && state.settings.visible && !document.hidden; },
  wake() {
    if (!this.running && this.needed()) { this.running = true; requestAnimationFrame((t) => this.tick(t)); }
  },
  tick(t) {
    if (!this.needed()) { this.running = false; viz.clear(); return; }
    if (t - this.last >= 33) { this.last = t; viz.draw(); }
    requestAnimationFrame((tt) => this.tick(tt));
  },
};
document.addEventListener("visibilitychange", () => loop.wake());
addEventListener("resize", () => viz.resize());
viz.resize();

// ---------- API chamada pelo QML ----------
window.wp = {
  setSettings(s) {
    const prevShuffle = state.settings.shuffle;
    const prevRepeat = state.settings.repeatCount;
    Object.assign(state.settings, s);
    if (prevRepeat !== s.repeatCount) state.repeatLeft = Math.max(0, s.repeatCount);
    audio.volume = Math.min(1, Math.max(0, s.volume));
    if (prevShuffle !== s.shuffle && state.playlist.length) {
      const cur = state.pos >= 0 ? state.order[state.pos] : -1;
      buildOrder();
      state.pos = cur >= 0 ? state.order.indexOf(cur) : -1;
    }
    loop.wake();
  },
  setPlaylist(list) {
    const cur = current()?.url ?? null;
    const wasPlaying = !audio.paused;
    state.playlist = list;
    buildOrder();
    state.pos = cur ? state.order.findIndex((i) => list[i].url === cur) : -1;
    if (cur && state.pos < 0) {
      audio.pause(); audio.removeAttribute("src"); audio.load();
      // trocou de playlist enquanto tocava: segue tocando, agora pela nova lista
      if (wasPlaying && list.length) play();
    }
    if (state.settings.autoplay && !state.autoplayDone && list.length) {
      state.autoplayDone = true;
      play();
    }
    publish();
  },
  command(cmd, arg) {
    commands[cmd]?.(arg);
  },
};

publish();
