// Motor de áudio do player: toca as músicas da pasta local e desenha o visualizador.
// Recebe ordens do QML (wp.setPlaylist / wp.setSettings / wp.command) e publica o estado
// no título da página. Nenhuma requisição de rede.
//
// Dois "decks" (como numa mesa de DJ) permitem a transição suave entre faixas (crossfade).
// Grafo: deck A/B -> ganho do deck (normalização x fade) -> mix -> EQ 5 bandas -> limiter -> analisador
//                                                                                         -> master -> saída
"use strict";

const state = {
  settings: {
    volume: 0.6, shuffle: true, repeatCount: 0, autoplay: false, visualizer: true, accent: "#7fc4ff", visible: true,
    normalize: true,      // mesmo volume entre faixas (alvo -14 LUFS, o mesmo do Spotify)
    crossfade: 0,         // segundos de transição entre faixas (0 = emenda sem pausa)
    smoothPause: true,    // pausar e tocar com fade curto, sem estalo
    reactive: false,      // envia nível de grave para os efeitos de luz do fundo
    eqEnabled: false,     // equalizador de 5 bandas
    eqBands: [0, 0, 0, 0, 0],
    pomodoroActive: false,
    pomoSoundStyle: "sino",
    pomoSoundVolume: 0.7,
    noiseActive: false,   // ruído branco tocando agora (foco do Pomodoro em andamento)
    noiseVolume: 0.4,
  },
  playlist: [],
  order: [],
  queue: [],              // fila "Tocar a seguir": [{ url, name, lufs }]
  pos: -1,
  autoplayDone: false,
  repeatLeft: 0,
  fading: false,
};
const TARGET_LUFS = -14;
const EQ_SPEC = [
  { freq: 60, type: "lowshelf", q: 0.7 },
  { freq: 230, type: "peaking", q: 1.0 },
  { freq: 910, type: "peaking", q: 1.0 },
  { freq: 3600, type: "peaking", q: 1.0 },
  { freq: 12000, type: "highshelf", q: 0.7 },
];

function makeDeck() {
  const el = new Audio();
  el.preload = "auto";
  return { el, src: null, gain: null, item: null };
}
const decks = [makeDeck(), makeDeck()];
let cur = 0;
const A = () => decks[cur];          // deck que está valendo
const B = () => decks[1 - cur];      // deck livre (usado na transição)
let ctx = null, mix = null, eqFilters = [], limiter = null, master = null, analyser = null;

// ---------- grafo de áudio ----------
function ensureGraph() {
  if (ctx) { if (ctx.state === "suspended") ctx.resume(); return true; }
  try {
    ctx = new AudioContext();
    mix = ctx.createGain();

    eqFilters = EQ_SPEC.map((spec) => {
      const f = ctx.createBiquadFilter();
      f.type = spec.type;
      f.frequency.value = spec.freq;
      f.Q.value = spec.q;
      f.gain.value = 0;
      return f;
    });

    limiter = ctx.createDynamicsCompressor();
    limiter.threshold.value = -1.5;
    limiter.knee.value = 6;
    limiter.ratio.value = 12;
    limiter.attack.value = 0.003;
    limiter.release.value = 0.15;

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

    let node = mix;
    for (const f of eqFilters) {
      node.connect(f);
      node = f;
    }
    node.connect(limiter);
    limiter.connect(analyser);
    limiter.connect(master);
    master.connect(ctx.destination);
    viz.data = new Uint8Array(analyser.frequencyBinCount);
    applyEq(true);
    return true;
  } catch (e) {
    ctx = null;
    eqFilters = [];
    limiter = null;
    return false;
  }
}

function applyEq(immediate = false) {
  if (!ctx || !eqFilters.length) return;
  const bands = Array.isArray(state.settings.eqBands) ? state.settings.eqBands : [0, 0, 0, 0, 0];
  for (let i = 0; i < eqFilters.length; i++) {
    const raw = state.settings.eqEnabled ? Number(bands[i] || 0) : 0;
    const db = Math.max(-12, Math.min(12, isFinite(raw) ? raw : 0));
    if (immediate) {
      eqFilters[i].gain.setValueAtTime(db, ctx.currentTime);
    } else {
      ramp(eqFilters[i].gain, db, 0.08);
    }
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
let bassLevel = 0;
let lastBassSent = 0;
let lastBassTime = 0;

function current() {
  return A().item || (state.pos >= 0 ? state.playlist[state.order[state.pos]] : null);
}
function publish(forceBass) {
  const c = current();
  const el = A().el;
  const idx = c ? state.playlist.findIndex((t) => t.url === c.url) : -1;
  const outBass = (state.settings.reactive && state.settings.visible && !el.paused && !pausing)
    ? Math.round(bassLevel * 100) / 100
    : 0;
  lastBassSent = outBass;
  if (forceBass) lastBassTime = performance.now();
  const latency = ctx
    ? ((Number.isFinite(ctx.outputLatency) ? ctx.outputLatency : 0)
       + (Number.isFinite(ctx.baseLatency) ? ctx.baseLatency : 0))
    : 0;
  document.title = JSON.stringify({
    ready: true,
    playing: !el.paused && !pausing,
    index: idx,
    url: c ? c.url : "",
    name: c ? c.name : "",
    pos: el.currentTime || 0,
    dur: isFinite(el.duration) ? el.duration : 0,
    sentAt: Date.now(),
    latency: Math.round(Math.max(0, latency) * 1000) / 1000,
    bass: outBass,
    queue: state.queue.map((q) => q.url),
    repeatSetting: state.settings.repeatCount,
    repeatLeft: state.settings.repeatCount < 0 ? -1 : state.repeatLeft,
  });
}
function maybePublishBass() {
  if (!state.settings.reactive || !state.settings.visible) return;
  const playing = !A().el.paused && !pausing;
  const rounded = playing ? Math.round(bassLevel * 100) / 100 : 0;
  const now = performance.now();
  if (now - lastBassTime >= 66 && Math.abs(rounded - lastBassSent) >= 0.03) {
    lastBassTime = now;
    publish();
  }
}

// posição atualizada a cada 200 ms, só enquanto toca; vigia o fim da faixa para a transição
let ticker = null, watcher = null, fadeTimer = null;
function updateTicker() {
  const playing = !A().el.paused;
  if (playing && !ticker) ticker = setInterval(publish, 200);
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
const wrap = (p) => { const n = state.playlist.length; return n > 0 ? ((p % n) + n) % n : -1; };

function loadItem(item, newPos) {
  if (!item) return false;
  stopDeck(B());
  state.fading = false;
  if (typeof newPos === "number") state.pos = newPos;
  state.repeatLeft = Math.max(0, state.settings.repeatCount);
  const d = A();
  d.item = item;
  d.el.src = item.url;
  if (d.gain) { d.gain.gain.cancelScheduledValues(0); d.gain.gain.value = trackGain(d.item); }
  return true;
}

function load(pos) {
  if (!state.playlist.length) return false;
  const p = wrap(pos);
  return loadItem(state.playlist[state.order[p]], p);
}
function stopDeck(d) {
  d.el.pause();
  if (d.el.getAttribute("src")) { d.el.removeAttribute("src"); d.el.load(); }
  d.item = null;
}

let pausing = null;   // fade de pausa em andamento
function play() {
  if (!state.playlist.length && !A().item) return;
  if (state.pos < 0 && !A().item && !load(0)) return;
  const wasPausing = Boolean(pausing);
  if (pausing) { clearTimeout(pausing); pausing = null; }
  const graph = ensureGraph();
  if (graph && state.settings.smoothPause) {
    const t = ctx.currentTime;
    const startVal = wasPausing ? master.gain.value : 0;
    master.gain.cancelScheduledValues(t);
    master.gain.setValueAtTime(startVal, t);
    ramp(master.gain, state.settings.volume, 0.35);
  }
  A().el.play().catch(() => {});
  publish();
  updateTicker();
  loop.wake();
}
function pause() {
  const el = A().el;
  if (ctx && state.settings.smoothPause && !el.paused) {
    ramp(master.gain, 0, 0.25);
    if (pausing) clearTimeout(pausing);
    pausing = setTimeout(() => {
      pausing = null;
      el.pause();
      if (fadeTimer) { clearTimeout(fadeTimer); fadeTimer = null; state.fading = false; }
      if (B().item) stopDeck(B());
      master.gain.setValueAtTime(state.settings.volume, ctx.currentTime + 0.05);
      bassLevel = 0;
      publish(true);
    }, 270);
    bassLevel = 0;
    publish(true);
  } else {
    el.pause();
    bassLevel = 0;
    publish(true);
  }
}

function transitionToItem(item, secs, newPos) {
  if (!item) return;
  const old = A();
  if (!ctx || old.el.paused || secs <= 0.02) {
    if (loadItem(item, newPos)) play();
    return;
  }
  const nd = B();
  stopDeck(nd);
  if (typeof newPos === "number") state.pos = newPos;
  state.repeatLeft = Math.max(0, state.settings.repeatCount);
  nd.item = item;
  nd.el.src = item.url;
  nd.gain.gain.cancelScheduledValues(ctx.currentTime);
  nd.gain.gain.setValueAtTime(0, ctx.currentTime);
  nd.el.play().catch(() => {});
  ramp(nd.gain.gain, trackGain(item), secs);
  ramp(old.gain.gain, 0, secs);
  cur = 1 - cur;
  state.fading = true;
  if (fadeTimer) { clearTimeout(fadeTimer); fadeTimer = null; }
  fadeTimer = setTimeout(() => {
    fadeTimer = null;
    if (B() === old) stopDeck(old);
    state.fading = false;
  }, secs * 1000 + 80);
  publish();
  updateTicker();
}

// troca para a faixa "toPos" misturando as duas em "secs" segundos
function transition(toPos, secs) {
  if (state.playlist.length < 1) return;
  const p = wrap(toPos);
  transitionToItem(state.playlist[state.order[p]], secs, p);
}

function advance(secs) {
  if (state.queue.length > 0) {
    const nextItem = state.queue.shift();
    transitionToItem(nextItem, secs);
    return;
  }
  if (state.playlist.length > 0) {
    transition(state.pos + 1, secs);
  }
}

const repeatPending = () => state.settings.repeatCount < 0 || state.repeatLeft > 0;
// perto do fim: começa a próxima faixa por cima (crossfade) ou emenda sem pausa
function watchEnd() {
  const el = A().el;
  if (state.fading || el.paused || !isFinite(el.duration) || repeatPending()) return;
  if (state.playlist.length < 2 && state.queue.length === 0) return;
  const left = el.duration - el.currentTime;
  const cf = state.settings.crossfade;
  if (cf > 0 && left <= cf && el.duration > cf * 2.5) advance(Math.max(0.5, left - 0.05));
  else if (left <= 0.12) advance(0.08);   // "gapless": sem buraco entre as faixas
}

// pulos feitos por você: uma transição curtinha em vez de corte seco
const skipFade = () => (state.settings.smoothPause ? 0.35 : 0);
const commands = {
  toggle() { (A().el.paused || pausing) ? play() : pause(); },
  play() { if (A().el.paused || pausing) play(); },
  pause() { if (!A().el.paused && !pausing) pause(); },
  stop() {
    if (pausing) { clearTimeout(pausing); pausing = null; }
    if (fadeTimer) { clearTimeout(fadeTimer); fadeTimer = null; }
    state.fading = false;
    stopDeck(B());
    const el = A().el;
    el.pause();
    if (isFinite(el.duration)) el.currentTime = 0;
    bassLevel = 0;
    publish(true);
    updateTicker();
  },
  // encerramento imediato e limpo ao entrar no modo Pomodoro/Foco, preservando a playlist e posição
  haltForFocus() {
    if (pausing) { clearTimeout(pausing); pausing = null; }
    if (fadeTimer) { clearTimeout(fadeTimer); fadeTimer = null; }
    state.fading = false;
    stopDeck(B());
    const d = A();
    d.el.pause();
    if (ctx) {
      const t = ctx.currentTime;
      if (master) {
        master.gain.cancelScheduledValues(t);
        master.gain.setValueAtTime(state.settings.volume, t);
      }
      if (d.gain) {
        d.gain.gain.cancelScheduledValues(t);
        d.gain.gain.setValueAtTime(trackGain(d.item), t);
      }
    }
    bassLevel = 0;
    lastBassSent = 0;
    updateTicker();
    viz.settling = false;
    viz.dirty = false;
    viz.clear();
    loop.running = false;
    publish(true);
  },
  next() { advance(skipFade()); },
  prev() {
    if (A().el.currentTime > 4) { A().el.currentTime = 0; publish(); return; }
    transition(state.pos - 1, skipFade());
  },
  playUrl(item) {
    if (!item || !item.url) return;
    const i = state.playlist.findIndex((t) => t.url === item.url);
    if (i >= 0) {
      const p = state.order.indexOf(i);
      if (p >= 0) { transition(p, skipFade()); return; }
    }
    transitionToItem(item, skipFade());
  },
  playFromPlaylist() {
    if (!state.playlist.length) return;
    const curItem = A().item;
    if (state.pos >= 0 && curItem && state.playlist.some((t) => t.url === curItem.url)) {
      if (A().el.paused || pausing) play();
      return;
    }
    transition(0, skipFade());
  },
  seek(frac) {
    const el = A().el;
    if (isFinite(el.duration)) { el.currentTime = Math.max(0, Math.min(1, frac)) * el.duration; publish(); }
  },
  setPos(sec) {
    const el = A().el;
    if (isFinite(el.duration)) { el.currentTime = Math.max(0, Math.min(el.duration, Number(sec) || 0)); publish(); }
  },
  seekOffset(sec) {
    const el = A().el;
    if (isFinite(el.duration)) { el.currentTime = Math.max(0, Math.min(el.duration, (el.currentTime || 0) + (Number(sec) || 0))); publish(); }
  },
  playIndex(i) {
    const p = state.order.indexOf(i);
    if (p >= 0) transition(p, skipFade());
  },
  enqueueNext(item) {
    if (!item || !item.url) return;
    state.queue.unshift(item);
    publish();
  },
  enqueueEnd(item) {
    if (!item || !item.url) return;
    state.queue.push(item);
    publish();
  },
  removeQueue(idx) {
    if (idx >= 0 && idx < state.queue.length) {
      state.queue.splice(idx, 1);
      publish();
    }
  },
  moveQueue(arg) {
    if (!arg) return;
    const from = arg.from, to = arg.to;
    if (from < 0 || to < 0 || from >= state.queue.length || to >= state.queue.length || from === to) return;
    const [it] = state.queue.splice(from, 1);
    state.queue.splice(to, 0, it);
    publish();
  },
  clearQueue() {
    if (!state.queue.length) return;
    state.queue = [];
    publish();
  },
  playQueueIndex(idx) {
    if (idx < 0 || idx >= state.queue.length) return;
    const [it] = state.queue.splice(idx, 1);
    transitionToItem(it, skipFade());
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
      bassLevel = 0;
      publish(true);
    }, secs * 1000 + 50);
  },
  // aviso sonoro do Pomodoro (início, fim de foco e fim de pausa)
  pomoSound(arg) {
    const opts = typeof arg === "string" ? { kind: arg } : (arg || {});
    cancelPomoRepeats();
    const times = Math.max(1, Math.min(3, Math.round(Number(opts.repeat) || 1)));
    for (let i = 0; i < times; i++) {
      const fire = () => playPomoCue(opts.kind || "end_focus", opts.style, opts.volume);
      if (i === 0) fire();
      else pomoRepeats.push(setTimeout(fire, i * POMO_REPEAT_GAP));
    }
  },
  pomoSoundCancel() {
    cancelPomoRepeats();
  },
  chime(arg) {
    commands.pomoSound(arg || { kind: "end_focus" });
  },
};

// o alarme de fim pode repetir (1 a 3 vezes); clicar em Iniciar, Pausar ou Pular cancela o que falta
const POMO_REPEAT_GAP = 1700;
let pomoRepeats = [];
function cancelPomoRepeats() {
  for (const t of pomoRepeats) clearTimeout(t);
  pomoRepeats = [];
}

function playPomoCue(kind, styleOverride, volOverride) {
  if (!ensureGraph()) return;
  const styles = ["sino", "cristal", "marimba", "digital", "madeira", "passaro"];
  const style = styles.includes(styleOverride)
    ? styleOverride
    : (styles.includes(state.settings.pomoSoundStyle) ? state.settings.pomoSoundStyle : "sino");
  const rawVol = typeof volOverride === "number" ? volOverride : state.settings.pomoSoundVolume;
  const vol = Math.max(0.05, Math.min(1, isFinite(rawVol) ? rawVol : 0.7)) * 0.22;

  const schedule = () => {
    const t0 = ctx.currentTime + 0.015;
    const isStart = kind === "start";
    const isBreakEnd = kind === "end_break";

    let notes;
    let type = "sine";
    let attack = 0.018;
    let harmonic = 0;

    if (style === "cristal") {
      type = "triangle";
      attack = 0.012;
      harmonic = 0.25;
      notes = isStart
        ? [{ freq: 659.25, delay: 0.0, dur: 0.26, gain: 0.85 }, { freq: 987.77, delay: 0.11, dur: 0.40, gain: 1.0 }]
        : isBreakEnd
          ? [{ freq: 783.99, delay: 0.0, dur: 0.36, gain: 0.85 }, { freq: 1046.50, delay: 0.15, dur: 0.72, gain: 1.0 }]
          : [
              { freq: 587.33, delay: 0.0, dur: 0.45, gain: 0.80 },
              { freq: 739.99, delay: 0.14, dur: 0.55, gain: 0.85 },
              { freq: 880.00, delay: 0.28, dur: 0.75, gain: 0.90 },
              { freq: 1174.66, delay: 0.44, dur: 1.15, gain: 1.0 },
            ];
    } else if (style === "digital") {
      type = "square";
      attack = 0.004;
      notes = isStart
        ? [{ freq: 880.00, delay: 0.0, dur: 0.08, gain: 0.5 }, { freq: 1174.66, delay: 0.10, dur: 0.10, gain: 0.55 }]
        : isBreakEnd
          ? [{ freq: 987.77, delay: 0.0, dur: 0.10, gain: 0.5 }, { freq: 1318.51, delay: 0.14, dur: 0.16, gain: 0.55 }]
          : [
              { freq: 880.00, delay: 0.0, dur: 0.12, gain: 0.5 },
              { freq: 880.00, delay: 0.20, dur: 0.12, gain: 0.5 },
              { freq: 1174.66, delay: 0.40, dur: 0.24, gain: 0.55 },
            ];
    } else if (style === "madeira") {
      type = "triangle";
      attack = 0.003;
      notes = isStart
        ? [{ freq: 1100, to: 650, delay: 0.0, dur: 0.09, gain: 0.95 }, { freq: 1300, to: 760, delay: 0.12, dur: 0.10, gain: 1.0 }]
        : isBreakEnd
          ? [{ freq: 900, to: 540, delay: 0.0, dur: 0.10, gain: 0.95 }, { freq: 1200, to: 700, delay: 0.16, dur: 0.12, gain: 1.0 }]
          : [
              { freq: 1000, to: 600, delay: 0.0, dur: 0.10, gain: 0.95 },
              { freq: 1000, to: 600, delay: 0.22, dur: 0.10, gain: 0.95 },
              { freq: 1250, to: 750, delay: 0.44, dur: 0.14, gain: 1.0 },
            ];
    } else if (style === "passaro") {
      type = "sine";
      attack = 0.01;
      notes = isStart
        ? [{ freq: 1600, to: 2500, delay: 0.0, dur: 0.12, gain: 0.8 }, { freq: 1900, to: 2900, delay: 0.14, dur: 0.14, gain: 0.9 }]
        : isBreakEnd
          ? [{ freq: 2200, to: 1500, delay: 0.0, dur: 0.14, gain: 0.8 }, { freq: 2600, to: 1700, delay: 0.18, dur: 0.18, gain: 0.9 }]
          : [
              { freq: 1500, to: 2400, delay: 0.0, dur: 0.14, gain: 0.8 },
              { freq: 1800, to: 2800, delay: 0.20, dur: 0.14, gain: 0.85 },
              { freq: 2100, to: 3200, delay: 0.40, dur: 0.22, gain: 0.9 },
            ];
    } else if (style === "marimba") {
      type = "sine";
      attack = 0.006;
      harmonic = 0.18;
      notes = isStart
        ? [{ freq: 523.25, delay: 0.0, dur: 0.20, gain: 0.90 }, { freq: 783.99, delay: 0.10, dur: 0.28, gain: 1.0 }]
        : isBreakEnd
          ? [{ freq: 659.25, delay: 0.0, dur: 0.26, gain: 0.90 }, { freq: 987.77, delay: 0.13, dur: 0.42, gain: 1.0 }]
          : [
              { freq: 523.25, delay: 0.0, dur: 0.28, gain: 0.85 },
              { freq: 659.25, delay: 0.10, dur: 0.30, gain: 0.90 },
              { freq: 783.99, delay: 0.20, dur: 0.35, gain: 0.95 },
              { freq: 1046.50, delay: 0.31, dur: 0.55, gain: 1.0 },
            ];
    } else {
      type = "sine";
      attack = 0.022;
      harmonic = 0.22;
      notes = isStart
        ? [{ freq: 587.33, delay: 0.0, dur: 0.32, gain: 0.85 }, { freq: 880.00, delay: 0.12, dur: 0.46, gain: 1.0 }]
        : isBreakEnd
          ? [{ freq: 783.99, delay: 0.0, dur: 0.50, gain: 0.85 }, { freq: 1046.50, delay: 0.16, dur: 0.92, gain: 1.0 }]
          : [
              { freq: 523.25, delay: 0.0, dur: 0.65, gain: 0.80 },
              { freq: 659.25, delay: 0.15, dur: 0.75, gain: 0.85 },
              { freq: 783.99, delay: 0.30, dur: 0.90, gain: 0.92 },
              { freq: 1046.50, delay: 0.47, dur: 1.25, gain: 1.0 },
            ];
    }

    for (const n of notes) {
      const startAt = t0 + n.delay;
      const peak = Math.max(0.001, vol * (n.gain || 1));
      const osc = ctx.createOscillator();
      const gNode = ctx.createGain();
      osc.type = type;
      osc.frequency.setValueAtTime(n.freq, startAt);
      if (n.to) osc.frequency.exponentialRampToValueAtTime(n.to, startAt + n.dur * 0.9);
      gNode.gain.setValueAtTime(0.0001, startAt);
      gNode.gain.exponentialRampToValueAtTime(peak, startAt + attack);
      gNode.gain.exponentialRampToValueAtTime(0.0001, startAt + n.dur);
      osc.connect(gNode);
      gNode.connect(ctx.destination);
      osc.onended = () => {
        try { osc.disconnect(); gNode.disconnect(); } catch (e) {}
      };
      osc.start(startAt);
      osc.stop(startAt + n.dur + 0.04);

      if (harmonic > 0) {
        const osc2 = ctx.createOscillator();
        const g2 = ctx.createGain();
        osc2.type = "sine";
        osc2.frequency.setValueAtTime(n.freq * 2, startAt);
        g2.gain.setValueAtTime(0.0001, startAt);
        g2.gain.exponentialRampToValueAtTime(Math.max(0.0005, peak * harmonic), startAt + attack);
        g2.gain.exponentialRampToValueAtTime(0.0001, startAt + n.dur * 0.55);
        osc2.connect(g2);
        g2.connect(ctx.destination);
        osc2.onended = () => {
          try { osc2.disconnect(); g2.disconnect(); } catch (e) {}
        };
        osc2.start(startAt);
        osc2.stop(startAt + n.dur * 0.55 + 0.04);
      }
    }
  };

  if (ctx.state === "suspended" && typeof ctx.resume === "function") {
    const p = ctx.resume();
    if (p && typeof p.then === "function") {
      p.then(schedule).catch(() => {});
      return;
    }
  }
  schedule();
}

// ---------- ruído branco do Pomodoro ----------
// Toca só durante o foco, em loop contínuo: dois elementos se revezam com crossfade de potência
// constante perto do fim do arquivo, então não há corte nem estalo, seja o foco de 25 ou 90 min.
// Vai direto para a saída (fora do master/analisador): não mexe no volume da música nem no visualizador.
// tipos: "ruido" (arquivo, padrão), "grave" (arquivo mais escuro), "tique-lento" e "tique-rapido" (sintetizados)
const NOISE_FILES = { ruido: "../../assets/sons/ruido-branco.opus", grave: "../../assets/sons/ruido-grave.opus" };
const NOISE_TICKS = { "tique-lento": 1000, "tique-rapido": 500 };
function noiseType() {
  const t = String(state.settings.noiseType || "ruido");
  return (t in NOISE_FILES || t in NOISE_TICKS) ? t : "ruido";
}
const NOISE_XFADE = 4;      // segundos de sobreposição na emenda
const NOISE_FADE_IN = 2.5;
const NOISE_FADE_OUT = 1.2;
const noise = { els: [], gains: [], out: null, cur: 0, on: false, swapping: false, timer: null, stopTimer: null,
               type: "", tickTimer: null, tickHi: false };

function noiseGraph() {
  if (noise.out) return true;
  if (!ensureGraph()) return false;
  noise.out = ctx.createGain();
  noise.out.gain.value = 0;
  noise.out.connect(ctx.destination);
  for (let i = 0; i < 2; i++) {
    const el = new Audio();
    el.preload = "auto";
    const g = ctx.createGain();
    g.gain.value = i === 0 ? 1 : 0;
    ctx.createMediaElementSource(el).connect(g);
    g.connect(noise.out);
    noise.els.push(el);
    noise.gains.push(g);
  }
  return true;
}
function noiseLevel() {
  const v = Number(state.settings.noiseVolume);
  // curva perceptiva: 40% na barra ≈ fundo discreto
  return Math.pow(Math.max(0, Math.min(1, isFinite(v) ? v : 0.4)), 1.6);
}
// troca a fonte do ruído (arquivo ou tique-taque) sem mexer no resto do motor
function noiseApplyType(type) {
  noise.type = type;
  tickStop();
  for (const el of noise.els) el.pause();
  noise.swapping = false;
  noise.cur = 0;
  if (type in NOISE_FILES) {
    for (const el of noise.els) {
      el.src = NOISE_FILES[type];
      el.load();
    }
  }
  const t = ctx.currentTime;
  noise.gains[0].gain.cancelScheduledValues(t);
  noise.gains[1].gain.cancelScheduledValues(t);
  noise.gains[0].gain.setValueAtTime(1, t);
  noise.gains[1].gain.setValueAtTime(0, t);
}
function tickOnce() {
  if (!noise.out) return;
  const t = ctx.currentTime + 0.01;
  noise.tickHi = !noise.tickHi;
  const osc = ctx.createOscillator();
  const g2 = ctx.createGain();
  osc.type = "triangle";
  osc.frequency.setValueAtTime(noise.tickHi ? 1400 : 1000, t);
  g2.gain.setValueAtTime(0.0001, t);
  g2.gain.exponentialRampToValueAtTime(0.9, t + 0.002);
  g2.gain.exponentialRampToValueAtTime(0.0001, t + 0.05);
  osc.connect(g2);
  g2.connect(noise.out);
  osc.onended = () => { try { osc.disconnect(); g2.disconnect(); } catch (e) {} };
  osc.start(t);
  osc.stop(t + 0.07);
}
function tickStart() {
  if (noise.tickTimer) return;
  tickOnce();
  noise.tickTimer = setInterval(tickOnce, NOISE_TICKS[noise.type] || 1000);
}
function tickStop() {
  if (noise.tickTimer) { clearInterval(noise.tickTimer); noise.tickTimer = null; }
}
// liga a fonte do tipo atual (o volume e os fades ficam em noise.out)
function noiseBegin() {
  if (noise.type in NOISE_TICKS) { tickStart(); return; }
  const el = noise.els[noise.cur];
  if (el.paused) { const p = el.play(); if (p && typeof p.catch === "function") p.catch(() => {}); }
}
function noiseSwap() {
  const a = noise.cur, b = 1 - a;
  const next = noise.els[b];
  noise.swapping = true;
  next.currentTime = 0;
  const p = next.play();
  if (p && typeof p.catch === "function") p.catch(() => {});
  const t = ctx.currentTime, n = 32;
  const fadeIn = new Float32Array(n), fadeOut = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    const x = i / (n - 1);
    fadeIn[i] = Math.sin(x * Math.PI / 2);
    fadeOut[i] = Math.cos(x * Math.PI / 2);
  }
  for (const g of noise.gains) g.gain.cancelScheduledValues(t);
  if (noise.gains[b].gain.setValueCurveAtTime) {
    noise.gains[b].gain.setValueCurveAtTime(fadeIn, t, NOISE_XFADE);
    noise.gains[a].gain.setValueCurveAtTime(fadeOut, t, NOISE_XFADE);
  } else {
    ramp(noise.gains[b].gain, 1, NOISE_XFADE);
    ramp(noise.gains[a].gain, 0, NOISE_XFADE);
  }
  noise.cur = b;
  setTimeout(() => {
    noise.els[a].pause();
    noise.swapping = false;
  }, NOISE_XFADE * 1000 + 80);
}
function noiseWatch() {
  if (!noise.on || noise.swapping || noise.type in NOISE_TICKS) return;
  const el = noise.els[noise.cur];
  if (isFinite(el.duration) && el.duration > NOISE_XFADE * 2 && el.duration - el.currentTime <= NOISE_XFADE + 0.3) noiseSwap();
  else if (el.paused) { const p = el.play(); if (p && typeof p.catch === "function") p.catch(() => {}); }
}
function noiseStart() {
  if (!noiseGraph()) return;
  if (noise.stopTimer) { clearTimeout(noise.stopTimer); noise.stopTimer = null; }
  noise.on = true;
  if (noise.type !== noiseType()) noiseApplyType(noiseType());
  const t = ctx.currentTime;
  noise.gains[noise.cur].gain.cancelScheduledValues(t);
  noise.gains[noise.cur].gain.setValueAtTime(1, t);
  if (!noise.swapping) {
    noise.gains[1 - noise.cur].gain.cancelScheduledValues(t);
    noise.gains[1 - noise.cur].gain.setValueAtTime(0, t);
  }
  noiseBegin();
  ramp(noise.out.gain, noiseLevel(), NOISE_FADE_IN);
  if (!noise.timer) noise.timer = setInterval(noiseWatch, 250);
}
function noiseStop() {
  if (!noise.on) return;
  noise.on = false;
  if (noise.timer) { clearInterval(noise.timer); noise.timer = null; }
  if (!noise.out) return;
  ramp(noise.out.gain, 0, NOISE_FADE_OUT);
  noise.stopTimer = setTimeout(() => {
    noise.stopTimer = null;
    if (noise.on) return;
    for (const el of noise.els) el.pause();
    tickStop();
    noise.swapping = false;
  }, NOISE_FADE_OUT * 1000 + 80);
}
// chamado a cada setSettings: o QML diz se o ruído deve soar agora (foco rodando + opção ligada)
function syncNoise() {
  if (state.settings.noiseActive) {
    if (!noise.on) noiseStart();
    else if (noise.out) {
      if (noise.type !== noiseType()) { noiseApplyType(noiseType()); noiseBegin(); }
      ramp(noise.out.gain, noiseLevel(), 0.15);
    }
  } else {
    noiseStop();
  }
}

for (const d of decks) {
  d.el.addEventListener("ended", () => {
    if (d !== A()) return;
    const c = state.settings.repeatCount;
    if (c < 0) { d.el.currentTime = 0; play(); }                                    // sem parar
    else if (state.repeatLeft > 0) { state.repeatLeft--; d.el.currentTime = 0; play(); publish(); }  // mais uma vez
    else advance(0.05);
  });
  for (const ev of ["play", "playing", "pause", "loadedmetadata", "emptied", "seeked"]) {
    d.el.addEventListener(ev, () => { if (d === A()) { publish(); updateTicker(); loop.wake(); } });
  }
  d.el.addEventListener("error", () => {
    if (d === A() && d.item && (state.playlist.length > 1 || state.queue.length > 0)) advance(0);
  });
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
  updateBass(live) {
    if (!live || !analyser || !this.data) {
      bassLevel *= 0.85;
      if (bassLevel < 0.01) bassLevel = 0;
      maybePublishBass();
      return;
    }
    const hzPerBin = ctx ? ctx.sampleRate / analyser.fftSize : 21.5;
    const a = Math.max(1, Math.floor(40 / hzPerBin));
    const b = Math.max(a + 1, Math.ceil(160 / hzPerBin));
    let sq = 0, peak = 0, n = 0;
    for (let k = a; k < b && k < this.data.length; k++) {
      const x = this.data[k] / 255;
      sq += x * x; peak = Math.max(peak, x); n++;
    }
    let raw = 0.65 * Math.sqrt(sq / Math.max(1, n)) + 0.35 * peak;
    raw = Math.max(0, (raw - 0.18) / 0.82);
    const norm = Math.min(1, raw * (0.95 / (this.agc || 0.35)));
    bassLevel = norm > bassLevel ? bassLevel + (norm - bassLevel) * 0.45 : bassLevel + (norm - bassLevel) * 0.12;
    maybePublishBass();
  },
  // desenha um quadro; devolve true enquanto as barras ainda estão se mexendo
  draw() {
    const r = devicePixelRatio || 1;
    const W = canvas.width, H = canvas.height;
    this.clear();
    const el = A().el;
    const live = analyser && !el.paused && !pausing;
    if (live) analyser.getByteFrequencyData(this.data);

    if (!state.settings.visualizer) {
      this.updateBass(live);
      return false;
    }

    // barras finas (4 px + 2 px de espaço) em escala logarítmica de 40 Hz a 10 kHz
    const gap = 2 * r;
    const bars = Math.max(24, Math.floor((W + gap) / (4 * r + gap)));
    if (!this.levels || this.levels.length !== bars) {
      this.levels = new Float32Array(bars);
      this.disp = new Float32Array(bars);
    }
    const bw = (W - gap * (bars - 1)) / bars;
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

    this.updateBass(live);

    // todas as barras na mesma cor (a cor de destaque), em degradê de baixo para cima
    const accent = "#" + String(state.settings.accent).replace("#", "").slice(-6);
    const floor = 2 * r;
    const rad = Math.min(bw / 2, 2 * r);
    const fill = g.createLinearGradient(0, H, 0, 0);
    fill.addColorStop(0, accent + "99");
    fill.addColorStop(1, accent);

    const cut = this.preview !== null ? Math.round(this.preview * bars) : bars;
    const drawRange = (from, to, alpha) => {
      if (from >= to) return;
      g.beginPath();
      for (let i = from; i < to; i++) {
        const h = Math.max(floor, Math.pow(this.disp[i], 1.45) * H);
        g.roundRect(i * (bw + gap), H - h, bw, h, [rad, rad, 0, 0]);
      }
      g.save();
      g.globalAlpha = alpha * 0.3;
      g.shadowColor = accent;
      g.shadowBlur = 9 * r;
      g.fillStyle = fill;
      g.fill();
      g.restore();
      g.save();
      g.globalAlpha = alpha;
      g.fillStyle = fill;
      g.fill();
      g.restore();
    };
    drawRange(0, cut, 1.0);
    if (cut < bars) drawRange(cut, bars, 0.30);
    return moving;
  },
};

// laço de desenho: 30 quadros/s enquanto toca; depois de pausar, as barras descem devagar e o laço para
const loop = {
  running: false, last: 0,
  playing() { return !A().el.paused && !pausing; },
  needed() {
    if (!state.settings.visible || document.hidden) return false;
    return (this.playing() && (state.settings.visualizer || state.settings.reactive)) || viz.settling || viz.dirty;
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
    const prevReactive = state.settings.reactive;
    const prevVisible = state.settings.visible;
    Object.assign(state.settings, s);
    state.settings.volume = Math.min(1, Math.max(0, s.volume));
    if (prevRepeat !== s.repeatCount) state.repeatLeft = Math.max(0, s.repeatCount);
    if (master && !pausing) ramp(master.gain, state.settings.volume, 0.12);
    if (prevNorm !== s.normalize && A().gain && !state.fading) ramp(A().gain.gain, trackGain(A().item), 0.8);
    applyEq(false);
    viz.dirty = true;
    if (prevShuffle !== s.shuffle && state.playlist.length) {
      const curItem = current();
      buildOrder();
      const idx = curItem ? state.playlist.findIndex((t) => t.url === curItem.url) : -1;
      state.pos = idx >= 0 ? state.order.indexOf(idx) : -1;
    }
    if ((prevReactive && !state.settings.reactive) || (prevVisible && !state.settings.visible)) {
      bassLevel = 0;
      publish(true);
    }
    syncNoise();
    loop.wake();
  },
  setPlaylist(list, opts = {}) {
    const curItem = current();
    const curUrl = curItem?.url ?? null;
    const wasPlaying = !A().el.paused;
    // mesma lista (só dados novos, como o volume medido): mantém a ordem do aleatório
    const same = list.length === state.playlist.length && list.every((t, i) => t.url === state.playlist[i].url);
    state.playlist = list;
    if (!same) buildOrder();
    const idx = curUrl ? list.findIndex((t) => t.url === curUrl) : -1;
    state.pos = idx >= 0 ? state.order.indexOf(idx) : -1;
    // a medição de volume pode chegar depois: atualiza o ganho da faixa atual sem pulo
    if (curUrl && idx >= 0 && A().item && !state.fading) {
      const prevLufs = A().item.lufs;
      const incoming = list[idx];
      A().item = (typeof incoming.lufs !== "number" && typeof prevLufs === "number")
        ? Object.assign({}, incoming, { lufs: prevLufs })
        : incoming;
      if (A().gain) ramp(A().gain.gain, trackGain(A().item), 1.0);
    }
    if (opts && opts.playUrl) {
      const ti = list.findIndex((t) => t.url === opts.playUrl);
      if (ti >= 0) {
        const p = state.order.indexOf(ti);
        if (p >= 0) {
          transition(p, skipFade());
          publish();
          return;
        }
      }
    }
    if (opts && opts.startPlaying) {
      if (list.length) {
        transition(0, skipFade());
        publish();
        return;
      }
    }
    if (!same && curUrl && state.pos < 0 && !state.queue.some((q) => q.url === curUrl)) {
      const inNew = list.find((t) => t.url === curUrl);
      if (!inNew) {
        if (!wasPlaying) {
          stopDeck(A());
        } else if (!opts || !opts.keepCurrent) {
          stopDeck(A());
          // trocou de playlist enquanto tocava: segue tocando, agora pela nova lista
          if (list.length) play();
        }
      }
    }
    if (state.settings.autoplay && !state.autoplayDone && !state.settings.pomodoroActive && list.length) {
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
