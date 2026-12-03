// Motor de áudio do player: toca as músicas da pasta local e desenha o visualizador.
// Recebe ordens do QML (wp.setPlaylist / wp.setSettings / wp.command) e publica o estado
// no título da página. Nenhuma requisição de rede.
//
// Dois "decks" (como numa mesa de DJ) permitem a transição suave entre faixas (crossfade).
// Grafo: deck A/B -> ganho do deck (normalização x fade) -> mix -> analisador (barras)
//                                                         -> master (volume x fade de pausa) -> saída
"use strict";

const state = {
  settings: {
    volume: 0.6, shuffle: true, repeatCount: 0, autoplay: false, visualizer: true, accent: "#7fc4ff", visible: true,
    normalize: true,      // mesmo volume entre faixas (alvo -14 LUFS, o mesmo do Spotify)
    crossfade: 0,         // segundos de transição entre faixas (0 = emenda sem pausa)
    smoothPause: true,    // pausar e tocar com fade curto, sem estalo
  },
  playlist: [],
  order: [],
  pos: -1,
  autoplayDone: false,
  repeatLeft: 0,
  fading: false,
};
const TARGET_LUFS = -14;

function makeDeck() {
  const el = new Audio();
  el.preload = "auto";
  return { el, src: null, gain: null, item: null };
}
const decks = [makeDeck(), makeDeck()];
let cur = 0;
const A = () => decks[cur];          // deck que está valendo
const B = () => decks[1 - cur];      // deck livre (usado na transição)
let ctx = null, mix = null, master = null, analyser = null;

// ---------- grafo de áudio ----------
function ensureGraph() {
  if (ctx) { if (ctx.state === "suspended") ctx.resume(); return true; }
  try {
    ctx = new AudioContext();
    mix = ctx.createGain();
    master = ctx.createGain();
    master.gain.value = state.settings.volume;
    analyser = ctx.createAnalyser();
    analyser.fftSize = 2048;
    analyser.smoothingTimeConstant = 0.72;
    analyser.minDecibels = -88;
    analyser.maxDecibels = -22;
    for (const d of decks) {
      d.src = ctx.createMediaElementSource(d.el);
      d.gain = ctx.createGain();
      d.gain.gain.value = d.item ? trackGain(d.item) : 1;
      d.src.connect(d.gain);
      d.gain.connect(mix);
    }
    mix.connect(analyser);
    mix.connect(master);
    master.connect(ctx.destination);
    viz.data = new Uint8Array(analyser.frequencyBinCount);
    return true;
  } catch (e) {
    ctx = null;
    return false;
  }
}
// rampa suave de um parâmetro de áudio até "value" em "secs" segundos
function ramp(param, value, secs) {
  if (!ctx) return;
  const t = ctx.currentTime;
  param.cancelScheduledValues(t);
  param.setValueAtTime(param.value, t);
  param.linearRampToValueAtTime(value, t + Math.max(0.01, secs));
}
// ganho da normalização: leva a faixa a -14 LUFS (corta até 12 dB, sobe no máximo 4 dB)
function trackGain(item) {
  if (!state.settings.normalize || !item || typeof item.lufs !== "number") return 1;
  const db = Math.max(-12, Math.min(4, TARGET_LUFS - item.lufs));
  return Math.pow(10, db / 20);
}

// ---------- estado para o QML ----------
function current() {
  return state.pos >= 0 ? state.playlist[state.order[state.pos]] : null;
}
function publish() {
  const c = current();
  const el = A().el;
  document.title = JSON.stringify({
    ready: true,
    playing: !el.paused && !pausing,
    index: c ? state.order[state.pos] : -1,
    url: c ? c.url : "",
    name: c ? c.name : "",
    pos: el.currentTime || 0,
    dur: isFinite(el.duration) ? el.duration : 0,
  });
}
// posição atualizada 1x por segundo, só enquanto toca; vigia o fim da faixa para a transição
let ticker = null, watcher = null;
function updateTicker() {
  const playing = !A().el.paused;
  if (playing && !ticker) ticker = setInterval(publish, 1000);
  if (!playing && ticker) { clearInterval(ticker); ticker = null; }
  if (playing && !watcher) watcher = setInterval(watchEnd, 100);
  if (!playing && watcher) { clearInterval(watcher); watcher = null; }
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
const wrap = (p) => { const n = state.playlist.length; return ((p % n) + n) % n; };

function load(pos) {
  if (!state.playlist.length) return false;
  stopDeck(B());
  state.fading = false;
  state.pos = wrap(pos);
  state.repeatLeft = Math.max(0, state.settings.repeatCount);
  const d = A();
  d.item = current();
  d.el.src = d.item.url;
  if (d.gain) { d.gain.gain.cancelScheduledValues(0); d.gain.gain.value = trackGain(d.item); }
  return true;
}
function stopDeck(d) {
  d.el.pause();
  if (d.el.getAttribute("src")) { d.el.removeAttribute("src"); d.el.load(); }
  d.item = null;
}

let pausing = null;   // fade de pausa em andamento
function play() {
  if (!state.playlist.length) return;
  if (state.pos < 0 && !load(0)) return;
  if (pausing) { clearTimeout(pausing); pausing = null; }
  const graph = ensureGraph();
  if (graph && state.settings.smoothPause) {
    master.gain.cancelScheduledValues(ctx.currentTime);
    master.gain.setValueAtTime(0, ctx.currentTime);
    ramp(master.gain, state.settings.volume, 0.35);
  }
  A().el.play().catch(() => {});
}
function pause() {
  const el = A().el;
  if (ctx && state.settings.smoothPause && !el.paused) {
    ramp(master.gain, 0, 0.25);
    if (pausing) clearTimeout(pausing);
    pausing = setTimeout(() => {
      pausing = null;
      el.pause();
      if (B().item) stopDeck(B());
      master.gain.setValueAtTime(state.settings.volume, ctx.currentTime + 0.05);
    }, 270);
    publish();
  } else {
    el.pause();
  }
}

// troca para a faixa "toPos" misturando as duas em "secs" segundos
function transition(toPos, secs) {
  const old = A();
  if (!ctx || old.el.paused || secs <= 0.02 || state.playlist.length < 1) {
    if (load(toPos)) play();
    return;
  }
  const nd = B();
  stopDeck(nd);
  state.pos = wrap(toPos);
  state.repeatLeft = Math.max(0, state.settings.repeatCount);
  nd.item = current();
  nd.el.src = nd.item.url;
  nd.gain.gain.cancelScheduledValues(ctx.currentTime);
  nd.gain.gain.setValueAtTime(0, ctx.currentTime);
  nd.el.play().catch(() => {});
  ramp(nd.gain.gain, trackGain(nd.item), secs);
  ramp(old.gain.gain, 0, secs);
  cur = 1 - cur;
  state.fading = true;
  setTimeout(() => { if (B() === old) stopDeck(old); state.fading = false; }, secs * 1000 + 80);
  publish();
  updateTicker();
}

const repeatPending = () => state.settings.repeatCount < 0 || state.repeatLeft > 0;
// perto do fim: começa a próxima faixa por cima (crossfade) ou emenda sem pausa
function watchEnd() {
  const el = A().el;
  if (state.fading || el.paused || !isFinite(el.duration) || repeatPending() || state.playlist.length < 2) return;
  const left = el.duration - el.currentTime;
  const cf = state.settings.crossfade;
  if (cf > 0 && left <= cf && el.duration > cf * 2.5) transition(state.pos + 1, Math.max(0.5, left - 0.05));
  else if (left <= 0.12) transition(state.pos + 1, 0.08);   // "gapless": sem buraco entre as faixas
}

// pulos feitos por você: uma transição curtinha em vez de corte seco
const skipFade = () => (state.settings.smoothPause ? 0.35 : 0);
const commands = {
  toggle() { (A().el.paused || pausing) ? play() : pause(); },
  next() { transition(state.pos + 1, skipFade()); },
  prev() {
    if (A().el.currentTime > 4) { A().el.currentTime = 0; publish(); return; }
    transition(state.pos - 1, skipFade());
  },
  seek(frac) {
    const el = A().el;
    if (isFinite(el.duration)) { el.currentTime = Math.max(0, Math.min(1, frac)) * el.duration; publish(); }
  },
  playIndex(i) {
    const p = state.order.indexOf(i);
    if (p >= 0) transition(p, skipFade());
  },
  // enquanto você arrasta a linha do tempo, as barras pintam até o ponto do mouse
  preview(frac) {
    viz.preview = typeof frac === "number" ? Math.max(0, Math.min(1, frac)) : null;
    viz.dirty = true;
    loop.wake();
  },
  // retoma de onde parou: deixa a faixa pronta, parada, na posição salva
  cue(arg) {
    if (!arg || A().item) return;
    const i = state.playlist.findIndex((t) => t.url === arg.url);
    const p = state.order.indexOf(i);
    if (p < 0 || !load(p)) return;
    const el = A().el;
    const seek = () => { if (isFinite(el.duration) && arg.pos > 0 && arg.pos < el.duration - 2) el.currentTime = arg.pos; publish(); };
    el.addEventListener("loadedmetadata", seek, { once: true });
    publish();
  },
  // timer de sono: abaixa o volume devagar e pausa
  sleepFade(secs) {
    const el = A().el;
    if (el.paused) return;
    if (!ctx) { el.pause(); return; }
    ramp(master.gain, 0, secs);
    if (pausing) clearTimeout(pausing);
    pausing = setTimeout(() => {
      pausing = null;
      el.pause();
      master.gain.setValueAtTime(state.settings.volume, ctx.currentTime + 0.05);
    }, secs * 1000 + 50);
  },
};

for (const d of decks) {
  d.el.addEventListener("ended", () => {
    if (d !== A()) return;
    const c = state.settings.repeatCount;
    if (c < 0) { d.el.currentTime = 0; play(); }                                    // sem parar
    else if (state.repeatLeft > 0) { state.repeatLeft--; d.el.currentTime = 0; play(); }  // mais uma vez
    else if (load(state.pos + 1)) play();
  });
  for (const ev of ["play", "pause", "loadedmetadata", "emptied", "seeked"]) {
    d.el.addEventListener(ev, () => { if (d === A()) { publish(); updateTicker(); loop.wake(); } });
  }
  d.el.addEventListener("error", () => { if (d === A() && d.item && state.playlist.length > 1) transition(state.pos + 1, 0); });
}

// ---------- visualizador (Web Audio) ----------
const canvas = document.getElementById("viz");
const g = canvas.getContext("2d");
const viz = {
  data: null, levels: null, disp: null,
  preview: null,     // posição (0..1) enquanto você arrasta a linha do tempo
  dirty: true,       // precisa redesenhar uma vez (seek, troca de cor, pausa)
  settling: false,   // barras descendo devagar depois de pausar
  resize() {
    const r = devicePixelRatio || 1;
    canvas.width = Math.round(canvas.clientWidth * r);
    canvas.height = Math.round(canvas.clientHeight * r);
    this.dirty = true;
  },
  clear() { g.clearRect(0, 0, canvas.width, canvas.height); },
  // desenha um quadro; devolve true enquanto as barras ainda estão se mexendo
  draw() {
    const r = devicePixelRatio || 1;
    const W = canvas.width, H = canvas.height;
    this.clear();
    if (!state.settings.visualizer) return false;

    // barras finas (4 px + 2 px de espaço) em escala logarítmica de 40 Hz a 16 kHz
    const gap = 2 * r;
    const bars = Math.max(24, Math.floor((W + gap) / (4 * r + gap)));
    if (!this.levels || this.levels.length !== bars) {
      this.levels = new Float32Array(bars);
      this.disp = new Float32Array(bars);
    }
    const bw = (W - gap * (bars - 1)) / bars;
    const el = A().el;
    const live = analyser && !el.paused && !pausing;
    if (live) analyser.getByteFrequencyData(this.data);
    const hzPerBin = ctx ? ctx.sampleRate / analyser.fftSize : 21.5;
    const f0 = 40, f1 = 10000;
    let moving = false;
    for (let i = 0; i < bars; i++) {
      let v = 0;
      if (live) {
        const lo = f0 * Math.pow(f1 / f0, i / bars);
        const hi = f0 * Math.pow(f1 / f0, (i + 1) / bars);
        const a = Math.max(1, Math.floor(lo / hzPerBin));
        const b = Math.max(a + 1, Math.ceil(hi / hzPerBin));
        let sq = 0, peak = 0, n = 0;
        for (let k = a; k < b && k < this.data.length; k++) {
          const x = this.data[k] / 255;
          sq += x * x; peak = Math.max(peak, x); n++;
        }
        // energia (RMS) da faixa com um pouco do pico: estável e ainda vivo
        v = 0.6 * Math.sqrt(sq / Math.max(1, n)) + 0.4 * peak;
        v = Math.min(1, v * (0.85 + 0.8 * i / bars));     // compensa a queda natural dos agudos
        v = Math.max(0, (v - 0.2) / 0.8);                  // corta o "chão" de ruído: mais contraste
      }
      // sobe rápido (ataque); desce mais devagar nos graves e mais rápido nos agudos (soltura)
      const cur = this.levels[i];
      const release = 0.09 + 0.12 * (i / bars);
      this.levels[i] = v > cur ? cur + (v - cur) * 0.62 : cur + (v - cur) * release;
      if (this.levels[i] > 0.004) moving = true;
    }
    // ganho automático só do desenho: trechos baixos também preenchem a altura (sobe rápido, desce em ~4 s)
    let top = 0;
    for (let i = 0; i < bars; i++) top = Math.max(top, this.levels[i]);
    this.agc = Math.max(0.3, top, (this.agc || 0.3) * 0.992);
    const k = 0.95 / this.agc;
    // suaviza com as vizinhas: o contorno fica orgânico, sem dentes
    for (let i = 0; i < bars; i++) {
      const l = this.levels[Math.max(0, i - 1)], c = this.levels[i], rr = this.levels[Math.min(bars - 1, i + 1)];
      this.disp[i] = Math.min(1, (0.16 * l + 0.68 * c + 0.16 * rr) * k);
    }

    // ponto da música: a parte já tocada fica na cor de destaque
    const dur = el.duration;
    const frac = this.preview !== null ? this.preview : (isFinite(dur) && dur > 0 ? el.currentTime / dur : 0);
    const splitX = frac * W;
    const accent = "#" + String(state.settings.accent).replace("#", "").slice(-6);
    const floor = 2 * r;
    const rad = Math.min(bw / 2, 2 * r);

    const played = g.createLinearGradient(0, H, 0, 0);
    played.addColorStop(0, accent + "b3");
    played.addColorStop(1, accent);
    const rest = g.createLinearGradient(0, H, 0, 0);
    rest.addColorStop(0, "rgba(238,243,251,0.16)");
    rest.addColorStop(1, "rgba(238,243,251,0.34)");

    const path = (from, to) => {
      g.beginPath();
      for (let i = from; i < to; i++) {
        const h = Math.max(floor, Math.pow(this.disp[i], 1.45) * H);
        g.roundRect(i * (bw + gap), H - h, bw, h, [rad, rad, 0, 0]);
      }
    };
    const cut = Math.max(0, Math.min(bars, Math.round(splitX / (bw + gap))));
    // brilho suave atrás da parte tocada
    g.save();
    g.shadowColor = accent;
    g.shadowBlur = 10 * r;
    g.globalAlpha = 0.35;
    g.fillStyle = played;
    path(0, cut);
    g.fill();
    g.restore();
    g.fillStyle = played;
    path(0, cut);
    g.fill();
    g.fillStyle = rest;
    path(cut, bars);
    g.fill();
    return moving;
  },
};

// laço de desenho: 30 quadros/s enquanto toca; depois de pausar, as barras descem devagar e o laço para
const loop = {
  running: false, last: 0,
  playing() { return !A().el.paused && !pausing; },
  needed() {
    if (!state.settings.visible || document.hidden) return false;
    return (this.playing() && state.settings.visualizer) || viz.settling || viz.dirty;
  },
  wake() {
    if (!this.playing()) viz.settling = true;
    if (!this.running && this.needed()) { this.running = true; requestAnimationFrame((t) => this.tick(t)); }
  },
  tick(t) {
    if (!this.needed()) { this.running = false; return; }
    if (t - this.last >= 33) {
      this.last = t;
      viz.dirty = false;
      const moving = viz.draw();
      if (!this.playing() && !moving) viz.settling = false;
    }
    requestAnimationFrame((tt) => this.tick(tt));
  },
};
document.addEventListener("visibilitychange", () => loop.wake());
addEventListener("resize", () => { viz.resize(); loop.wake(); });
viz.resize();

// ---------- API chamada pelo QML ----------
window.wp = {
  setSettings(s) {
    const prevShuffle = state.settings.shuffle;
    const prevRepeat = state.settings.repeatCount;
    const prevNorm = state.settings.normalize;
    Object.assign(state.settings, s);
    state.settings.volume = Math.min(1, Math.max(0, s.volume));
    if (prevRepeat !== s.repeatCount) state.repeatLeft = Math.max(0, s.repeatCount);
    if (master && !pausing) ramp(master.gain, state.settings.volume, 0.12);
    if (prevNorm !== s.normalize && A().gain && !state.fading) ramp(A().gain.gain, trackGain(A().item), 0.8);
    viz.dirty = true;
    if (prevShuffle !== s.shuffle && state.playlist.length) {
      const cur = state.pos >= 0 ? state.order[state.pos] : -1;
      buildOrder();
      state.pos = cur >= 0 ? state.order.indexOf(cur) : -1;
    }
    loop.wake();
  },
  setPlaylist(list) {
    const cur = current()?.url ?? null;
    const wasPlaying = !A().el.paused;
    // mesma lista (só dados novos, como o volume medido): mantém a ordem do aleatório
    const same = list.length === state.playlist.length && list.every((t, i) => t.url === state.playlist[i].url);
    state.playlist = list;
    if (!same) buildOrder();
    state.pos = cur ? state.order.findIndex((i) => list[i].url === cur) : -1;
    // a medição de volume pode chegar depois: atualiza o ganho da faixa atual sem pulo
    if (cur && state.pos >= 0 && A().item && !state.fading) {
      A().item = current();
      if (A().gain) ramp(A().gain.gain, trackGain(A().item), 1.0);
    }
    if (cur && state.pos < 0) {
      stopDeck(A());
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
