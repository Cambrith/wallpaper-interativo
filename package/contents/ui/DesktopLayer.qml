/*
 * Camada de widgets criada dentro da janela da área de trabalho (acima dos ícones).
 * Ela própria não captura o mouse: só os widgets (relógio, player, canto e painel) recebem cliques.
 */
import QtQuick
import QtCore
import QtQml
import Qt.labs.folderlistmodel
import org.kde.plasma.plasma5support as P5Support

Item {
    id: layer

    required property var wallpaper
    readonly property var cfg: wallpaper.configuration

    anchors.fill: parent

    // modo "Organizar": widgets mostram contorno e podem ser arrastados sem segurar
    property bool editMode: false
    onEditModeChanged: if (editMode) weatherOpen = false
    // modo "Foco": escurece levemente a tela e esconde controles desnecessários
    property bool focusMode: false
    onFocusModeChanged: if (focusMode) weatherOpen = false
    function toggleFocus() { focusMode = !focusMode; }

    // detalhe flutuante do clima (aberto ao clicar na pílula do relógio)
    property bool weatherOpen: false
    function toggleWeather() {
        weatherOpen = !weatherOpen;
        if (weatherOpen && !weather.ready && !weather.loading)
            refreshWeather(false);
    }
    function openClockSettings() {
        weatherOpen = false;
        corner.openPanelAt("relogio");
    }

    // linhas-guia exibidas enquanto um widget é arrastado (-1 = escondida)
    property real guideV: -1
    property real guideH: -1

    function openSettings() {
        weatherOpen = false;
        corner.openPanel();
    }

    // ---------- tema visual compartilhado ----------
    readonly property QtObject theme: QtObject {
        readonly property color accent: layer.cfg.AccentColor || "#7fc4ff"
        readonly property color glass: Qt.rgba(0.04, 0.06, 0.10, 0.72)
        readonly property color glassStrong: Qt.rgba(0.04, 0.06, 0.10, 0.88)
        readonly property color glassHover: Qt.rgba(0.12, 0.16, 0.24, 0.92)
        readonly property color edge: Qt.rgba(0.62, 0.78, 1.0, 0.16)
        readonly property color ink: "#eef3fb"
        readonly property color inkDim: Qt.rgba(0.93, 0.95, 0.98, 0.58)
        readonly property color inkFaint: Qt.rgba(0.93, 0.95, 0.98, 0.32)
        readonly property string font: "Inter"
        readonly property int radius: 18
    }

    // áreas ocupadas pelos painéis do Plasma (topo 38 px, dock embaixo); widgets ficam fora delas
    readonly property int safeTop: 54
    readonly property int safeBottom: 84
    readonly property int safeSide: 40

    // ---------- Pomodoro ----------
    property string pomoPhase: "focus"   // "focus", "short", "long"
    property bool pomoRunning: false
    property int pomoCompleted: 0
    property string pomoNotice: ""
    property int pomoTotalSeconds: 1500
    property int pomoSecondsLeft: 1500

    function pomoPhaseDuration(phase) {
        if (phase === "short") return Math.max(1, Number(cfg.PomodoroShortMin) || 5) * 60;
        if (phase === "long") return Math.max(1, Number(cfg.PomodoroLongMin) || 15) * 60;
        return Math.max(1, Number(cfg.PomodoroFocusMin) || 25) * 60;
    }
    function pomoApplyConfig() {
        if (!pomoRunning) {
            pomoTotalSeconds = pomoPhaseDuration(pomoPhase);
            pomoSecondsLeft = pomoTotalSeconds;
        }
    }
    function pomoSetPhase(phase, notice) {
        pomoPhase = phase;
        pomoTotalSeconds = pomoPhaseDuration(phase);
        pomoSecondsLeft = pomoTotalSeconds;
        pomoNotice = notice || "";
    }
    function pomoToggle() {
        pomoNotice = "";
        pomoRunning = !pomoRunning;
    }
    function pomoReset() {
        pomoRunning = false;
        pomoSetPhase(pomoPhase, "");
    }
    function pomoSkip() {
        pomoRunning = false;
        if (pomoPhase === "focus") {
            const nextP = ((pomoCompleted % 4) === 3) ? "long" : "short";
            pomoSetPhase(nextP, "");
        } else {
            pomoSetPhase("focus", "");
        }
    }
    function pomoFmt(secs) {
        const s = Math.max(0, Math.floor(secs));
        return String(Math.floor(s / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
    }
    Timer {
        id: pomoTimer
        interval: 1000
        repeat: true
        running: layer.pomoRunning
        onTriggered: {
            if (layer.pomoSecondsLeft > 1) {
                layer.pomoSecondsLeft -= 1;
                return;
            }
            layer.pomoRunning = false;
            layer.pomoSecondsLeft = 0;
            layer.music.command("chime");
            if (layer.pomoPhase === "focus") {
                layer.pomoCompleted = layer.pomoCompleted + 1;
                const nextP = (layer.pomoCompleted % 4 === 0) ? "long" : "short";
                layer.pomoSetPhase(nextP, nextP === "long" ? "Foco concluído · pausa longa pronta" : "Foco concluído · pausa curta pronta");
            } else {
                layer.pomoSetPhase("focus", "Pausa concluída · pronto para focar");
            }
        }
    }

    // ---------- playlists: cada subpasta da pasta de músicas é uma playlist ----------
    readonly property var audioFilters: ["*.mp3", "*.ogg", "*.opus", "*.flac", "*.m4a", "*.aac", "*.wav", "*.webm", "*.aiff"]
    property var tracksAll: []          // [{ url, name, list, favorite, lyric_offset, size_bytes }]
    property var playlistInfo: []       // [{ name, count }] só das subpastas
    readonly property var playlistNames: playlistInfo.map(p => p.name)
    readonly property int favoriteCount: tracksAll.filter(t => !!t.favorite).length
    property double libraryBytes: 0
    property int heavyTrackCount: 0
    property double originalsBytes: 0
    property bool libraryBusy: false
    property string libraryActionMsg: ""
    // lista ativa: "" = todas, "__favoritas__" = favoritas; nome que não existe mais volta para "todas"
    readonly property string activeList: (cfg.MusicPlaylist === "__favoritas__" && favoriteCount > 0)
        ? "__favoritas__"
        : (playlistNames.indexOf(cfg.MusicPlaylist || "") >= 0 ? cfg.MusicPlaylist : "")
    onActiveListChanged: rebuildVisible()

    ListModel { id: visibleTracks }
    readonly property alias playlist: visibleTracks

    // vigia a pasta raiz (arquivos e subpastas novas) e cada subpasta: qualquer mudança dispara a varredura
    FolderListModel {
        id: musicFolder
        folder: layer.cfg.MusicFolder
        nameFilters: layer.audioFilters
        showDirs: true
        showDotAndDotDot: false
        showHidden: false
        caseSensitive: false
        sortField: FolderListModel.Name
        onStatusChanged: if (status === FolderListModel.Ready) layer.scanSoon()
        onCountChanged: layer.scanSoon()
    }
    Instantiator {
        model: musicFolder
        delegate: QtObject {
            required property bool fileIsDir
            required property url fileUrl
            property FolderListModel watcher: FolderListModel {
                folder: fileIsDir ? fileUrl : "file:///nonexistent"
                nameFilters: layer.audioFilters
                showDirs: false
                onCountChanged: if (fileIsDir) layer.scanSoon()
            }
        }
    }
    Timer { id: scanTimer; interval: 500; onTriggered: layer.scan() }
    function scanSoon() { scanTimer.restart(); }

    function scan() {
        const root = decodeURIComponent(String(cfg.MusicFolder).replace("file://", "")).replace(/\/+$/, "");
        if (!root)
            return;
        runTool(["listar", root], r => {
            if (!r || !r.faixas)
                return;
            const counts = {};
            for (const n of (r.playlists || []))
                counts[n] = 0;
            const byUrl = {};
            const list = r.faixas.map(f => {
                const t = {
                    path: f.path,
                    url: "file://" + f.path.split("/").map(encodeURIComponent).join("/"),
                    name: f.name, list: f.list,
                    title: f.title, artist: f.artist, album: f.album, year: f.year,
                    cover: f.cover, complete: f.complete, lufs: f.lufs,
                    favorite: !!f.favorite,
                    lyric_offset: typeof f.lyric_offset === "number" ? f.lyric_offset : 0,
                    size_bytes: f.size_bytes || 0
                };
                byUrl[t.url] = t;
                if (f.list)
                    counts[f.list] = (counts[f.list] || 0) + 1;
                return t;
            });
            layer.libraryBytes = r.total_bytes || 0;
            layer.heavyTrackCount = r.heavy_count || 0;
            layer.originalsBytes = r.originals_bytes || 0;
            layer.tracksByUrl = byUrl;
            layer.tracksAll = list;
            layer.playlistInfo = Object.keys(counts).sort((a, b) => a.localeCompare(b)).map(n => ({ name: n, count: counts[n] }));
            layer.syncCurrentLyricOffset();
            layer.rebuildVisible();
            layer.afterScan(list);
        });
    }

    // executa um script Python local e entrega o JSON da última linha para todos os chamadores pendentes
    property var toolCallbacks: ({})
    readonly property string toolScript: decodeURIComponent(Qt.resolvedUrl("../code/organizar.py").toString().replace("file://", ""))
    readonly property string sistemaScript: decodeURIComponent(Qt.resolvedUrl("../code/sistema.py").toString().replace("file://", ""))
    readonly property string agentesScript: decodeURIComponent(Qt.resolvedUrl("../code/agentes.py").toString().replace("file://", ""))
    readonly property string mprisScript: decodeURIComponent(Qt.resolvedUrl("../code/mpris.py").toString().replace("file://", ""))

    function runScript(scriptPath, args, callback) {
        const cmd = ["python3", "-I", scriptPath].concat(args).map(shellQuote).join(" ");
        const first = !toolCallbacks[cmd];
        if (first)
            toolCallbacks[cmd] = [];
        if (callback)
            toolCallbacks[cmd].push(callback);
        if (first)
            toolExec.connectSource(cmd);
    }
    function runTool(args, callback) {
        runScript(toolScript, args, callback);
    }

    P5Support.DataSource {
        id: toolExec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            const cbs = layer.toolCallbacks[source] || [];
            delete layer.toolCallbacks[source];
            const lines = String(data["stdout"] || "").trim().split("\n");
            let r = null;
            try { r = JSON.parse(lines[lines.length - 1]); } catch (e) {}
            for (const cb of cbs)
                cb(r);
        }
    }
    property var tracksByUrl: ({})

    function rebuildVisible() {
        visibleTracks.clear();
        for (const t of tracksAll) {
            const match = activeList === ""
                       || (activeList === "__favoritas__" ? !!t.favorite : t.list === activeList);
            if (match)
                visibleTracks.append({ fileBaseName: t.name, fileUrl: t.url, filePath: t.path, title: t.title, artist: t.artist,
                                      album: t.album, year: t.year, complete: t.complete, list: t.list, favorite: !!t.favorite });
        }
        sendPlaylist();
    }

    readonly property string libraryRoot: decodeURIComponent(String(cfg.MusicFolder).replace("file://", "")).replace(/\/+$/, "")

    function createPlaylist(name, done) {
        runTool(["criar", libraryRoot, name], r => {
            scan();
            if (done)
                done(r || { ok: false, erro: "Não foi possível criar a playlist" });
        });
    }
    // grava título/artista/álbum, busca a capa e (opcional) move para outra playlist ("" = sem playlist)
    function editTrack(path, f, done) {
        const args = ["editar", path, "--artista", f.artist, "--titulo", f.title, "--album", f.album,
                      "--playlist", f.list, "--raiz", libraryRoot];
        if (!f.search)
            args.push("--sem-busca");
        runTool(args, r => {
            metaCache = {};
            scan();
            Qt.callLater(() => readMeta(music.url));
            if (done)
                done(r || { ok: false, erro: "Não foi possível salvar" });
        });
    }

    // ---------- status do sistema e clima ----------
    property string systemLine: ""
    property string weatherLine: ""
    property string weatherStatus: ""

    readonly property QtObject weather: QtObject {
        property bool ready: false
        property bool loading: false
        property string cidade: ""
        property int temp: 0
        property int feelsLike: 0
        property int humidity: 0
        property int windKmh: 0
        property string desc: ""
        property string icon: "weather-few-clouds-symbolic"
        property bool rainingNow: false
        property string rainShort: ""
        property string rainDetail: ""
        property bool rainLikely: false
        property int todayMin: 0
        property int todayMax: 0
        property string precipToday: "0 mm"
        property string uvText: "0 · Baixo"
        property string sunLabel: "Pôr do sol"
        property string sunTime: "--"
        property string updatedAt: ""
        property var hourly: []
        property var daily: []
        property int ts: 0
        property bool stale: false
    }

    function fmtSpeed(bps) {
        const b = Math.max(0, Number(bps) || 0);
        if (b >= 1048576) return (b / 1048576).toFixed(1).replace(".", ",") + " MB/s";
        return Math.round(b / 1024) + " KB/s";
    }
    function fmtUptime(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        const d = Math.floor(s / 86400);
        const h = Math.floor((s % 86400) / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (d > 0) return `${d}d ${h}h`;
        if (h > 0) return `${h}h ${m}m`;
        return `${m}m`;
    }
    function fmtGb(val) {
        return Number(val || 0).toFixed(1).replace(".", ",");
    }

    readonly property QtObject stats: QtObject {
        property bool ready: false
        property int cpu: 0
        property var cpuGhz: null
        property var cpuTemp: null
        property var gpu: null
        property var gpuMhz: null
        property int ram: 0
        property real ramUsedGb: 0
        property real ramTotalGb: 0
        property int swap: 0
        property real swapUsedGb: 0
        property real swapTotalGb: 0
        property bool swapZram: false
        property int disk: 0
        property int diskFreeGb: 0
        property var diskTemp: null
        property int netRxBps: 0
        property int netTxBps: 0
        property string netName: ""
        property string netType: ""
        property string netBand: ""
        property var netSignal: null
        property string netIp: ""
        property int uptimeSec: 0
        property string uptimeText: ""
        property string rxText: "0 KB/s"
        property string txText: "0 KB/s"
        property var bat: null
        property string batStatus: ""
    }

    function fetchStats() {
        runScript(sistemaScript, ["stats"], r => {
            if (!r || !r.ok) return;
            stats.ready = true;
            stats.cpu = r.cpu ?? 0;
            stats.cpuGhz = (typeof r.cpu_ghz === "number") ? r.cpu_ghz : null;
            stats.cpuTemp = r.cpu_temp !== undefined ? r.cpu_temp : null;
            stats.gpu = (typeof r.gpu === "number") ? r.gpu : null;
            stats.gpuMhz = (typeof r.gpu_mhz === "number") ? r.gpu_mhz : null;
            stats.ram = r.ram ?? 0;
            stats.ramUsedGb = r.ram_used_gb ?? 0;
            stats.ramTotalGb = r.ram_total_gb ?? 0;
            stats.swap = r.swap ?? 0;
            stats.swapUsedGb = r.swap_used_gb ?? 0;
            stats.swapTotalGb = r.swap_total_gb ?? 0;
            stats.swapZram = !!r.swap_zram;
            stats.disk = r.disk ?? 0;
            stats.diskFreeGb = r.disk_free_gb ?? 0;
            stats.diskTemp = r.disk_temp !== undefined ? r.disk_temp : null;
            stats.netRxBps = r.net_rx_bps ?? 0;
            stats.netTxBps = r.net_tx_bps ?? 0;
            stats.netName = r.net_name || "";
            stats.netType = r.net_type || "";
            stats.netBand = r.net_band || "";
            stats.netSignal = (typeof r.net_signal === "number") ? r.net_signal : null;
            stats.netIp = r.net_ip || "";
            stats.uptimeSec = r.uptime_sec ?? 0;
            stats.uptimeText = fmtUptime(stats.uptimeSec);
            stats.rxText = fmtSpeed(stats.netRxBps);
            stats.txText = fmtSpeed(stats.netTxBps);
            stats.bat = (typeof r.bat === "number") ? r.bat : null;
            stats.batStatus = r.bat_status || "";

            const parts = [`CPU ${stats.cpu}%`, `RAM ${stats.ram}%`];
            if (typeof stats.bat === "number" && stats.batStatus === "Discharging")
                parts.push(`Bat ${stats.bat}%`);
            layer.systemLine = parts.join(" · ");
        });
    }
    Timer {
        id: statsTimer
        interval: Math.max(2, Number(layer.cfg.StatsInterval) || 3) * 1000
        repeat: true
        triggeredOnStart: true
        running: (!!layer.cfg.ShowStats || (!!layer.cfg.ShowClock && !!layer.cfg.ClockShowSystem)) && !!layer.wallpaper.desktopVisible && !layer.wallpaper.isPreview
        onTriggered: layer.fetchStats()
    }

    function refreshWeather(force) {
        const city = String(cfg.WeatherCity || "").trim();
        if (!cfg.ClockShowWeather || !city) {
            weather.ready = false;
            weather.loading = false;
            weatherLine = "";
            weatherStatus = cfg.ClockShowWeather ? "Informe uma cidade acima" : "";
            weatherOpen = false;
            return;
        }
        weather.loading = true;
        weatherStatus = "Atualizando…";
        const args = force ? ["clima", city, "--forcar"] : ["clima", city];
        runScript(sistemaScript, args, r => {
            layer.weather.loading = false;
            if (r && r.ok) {
                layer.weather.ready = true;
                layer.weather.cidade = r.cidade || city;
                layer.weather.temp = Number(r.temp || 0);
                layer.weather.feelsLike = Number(r.feels_like !== undefined ? r.feels_like : r.temp || 0);
                layer.weather.humidity = Number(r.humidity || 0);
                layer.weather.windKmh = Number(r.wind_kmh || 0);
                layer.weather.desc = r.desc || "";
                layer.weather.icon = r.icon || "weather-few-clouds-symbolic";
                layer.weather.rainingNow = !!r.raining_now;
                layer.weather.rainShort = r.rain_short || r.desc || "";
                layer.weather.rainDetail = r.rain_detail || "";
                layer.weather.rainLikely = !!r.rain_likely;
                layer.weather.todayMin = Number(r.today_min !== undefined ? r.today_min : r.temp || 0);
                layer.weather.todayMax = Number(r.today_max !== undefined ? r.today_max : r.temp || 0);
                layer.weather.precipToday = r.precip_today || "0 mm";
                layer.weather.uvText = r.uv_text || "0 · Baixo";
                layer.weather.sunLabel = r.sun_label || "Pôr do sol";
                layer.weather.sunTime = r.sun_time || "--";
                layer.weather.updatedAt = r.updated_at || "";
                layer.weather.hourly = Array.isArray(r.hourly) ? r.hourly : [];
                layer.weather.daily = Array.isArray(r.daily) ? r.daily : [];
                layer.weather.ts = Number(r.ts || 0);
                layer.weather.stale = !!r.stale;
                const rainPart = (layer.weather.rainLikely && !layer.weather.rainingNow && layer.weather.rainShort)
                    ? ` · ${layer.weather.rainShort}` : "";
                layer.weatherLine = `${layer.weather.temp}°C · ${layer.weather.desc}${rainPart}`;
                layer.weatherStatus = `${layer.weather.cidade} · ${layer.weatherLine}${layer.weather.stale ? " (cache)" : ""}`;
            } else {
                layer.weatherStatus = (r && r.erro) || "Não foi possível obter o clima";
            }
        });
    }
    Timer {
        id: weatherTimer
        interval: 1200000
        repeat: true
        running: !!layer.cfg.ShowClock && !!layer.cfg.ClockShowWeather && String(layer.cfg.WeatherCity || "").trim() !== "" && !layer.wallpaper.isPreview
        onTriggered: layer.refreshWeather(false)
    }
    Timer {
        id: weatherDebounce
        interval: 900
        onTriggered: layer.refreshWeather(false)
    }

    function openSystemMonitor() {
        runScript(sistemaScript, ["abrir-monitor"], null);
    }

    // ---------- estúdio de agentes de IA ----------
    property var agentsList: []
    property int agentsWaiting: 0
    function fetchAgents() {
        runScript(agentesScript, [], r => {
            if (!r || !r.ok) return;
            layer.agentsList = Array.isArray(r.agents) ? r.agents : [];
            layer.agentsWaiting = Number(r.waiting || 0);
        });
    }
    Timer {
        id: agentsTimer
        interval: 3000
        repeat: true
        triggeredOnStart: true
        running: !!layer.cfg.ShowAgents && !!layer.wallpaper.desktopVisible && !layer.wallpaper.isPreview
        onTriggered: layer.fetchAgents()
    }

    // ---------- favoritos, sincronia de letras, agrupamento e otimização ----------
    property real currentLyricOffset: 0
    function syncCurrentLyricOffset() {
        const t = tracksByUrl[music.url];
        currentLyricOffset = t && typeof t.lyric_offset === "number" ? t.lyric_offset : 0;
    }
    function toggleFavorite(url) {
        const t = tracksByUrl[url];
        if (!t) return;
        const nextVal = !t.favorite;
        t.favorite = nextVal;
        tracksAll = tracksAll.map(x => x.url === url ? Object.assign({}, x, { favorite: nextVal }) : x);
        if (activeList === "__favoritas__")
            rebuildVisible();
        runTool(["favoritar", t.path, "--valor", nextVal ? "1" : "0"], () => scan());
    }
    function adjustLyricOffset(delta) {
        const t = tracksByUrl[music.url];
        if (!t) return;
        const next = Math.max(-15.0, Math.min(15.0, Math.round((currentLyricOffset + delta) * 10) / 10));
        currentLyricOffset = next;
        t.lyric_offset = next;
        runTool(["atraso-letra", t.path, "--segundos", String(next)], null);
    }
    function resetLyricOffset() {
        const t = tracksByUrl[music.url];
        if (!t) return;
        currentLyricOffset = 0;
        t.lyric_offset = 0;
        runTool(["atraso-letra", t.path, "--segundos", "0"], null);
    }
    function groupLibrary(by) {
        if (libraryBusy || !libraryRoot) return;
        libraryBusy = true;
        libraryActionMsg = by === "album" ? "Agrupando por álbum…" : "Agrupando por artista…";
        runTool(["agrupar", libraryRoot, "--por", by], r => {
            layer.libraryBusy = false;
            if (!r || !r.ok) {
                layer.libraryActionMsg = (r && r.erro) || "Não foi possível organizar as pastas";
                return;
            }
            if (r.movidas > 0)
                layer.libraryActionMsg = `${r.movidas} ${r.movidas === 1 ? "faixa organizada" : "faixas organizadas"} em ${r.pastas} ${r.pastas === 1 ? "playlist" : "playlists"}`;
            else
                layer.libraryActionMsg = "Nenhuma faixa solta com tag suficiente para agrupar";
            layer.metaCache = {};
            layer.scan();
        });
    }
    function optimizeLibrary(bitrate, removeOriginals) {
        if (libraryBusy || !libraryRoot) return;
        libraryBusy = true;
        libraryActionMsg = "Convertendo faixas pesadas para Opus…";
        const args = ["otimizar", libraryRoot, "--bitrate", String(bitrate || 160)];
        if (removeOriginals)
            args.push("--remover-originais");
        runTool(args, r => {
            layer.libraryBusy = false;
            if (!r || !r.ok) {
                layer.libraryActionMsg = (r && r.erro) || "Não foi possível otimizar agora";
                return;
            }
            if (r.convertidas > 0)
                layer.libraryActionMsg = `${r.convertidas} ${r.convertidas === 1 ? "faixa otimizada" : "faixas otimizadas"} · ${String(r.economizados_mb).replace(".", ",")} MB economizados`;
            else
                layer.libraryActionMsg = "Nenhuma faixa pesada para otimizar";
            layer.metaCache = {};
            layer.scan();
        });
    }
    function cleanOriginals() {
        if (libraryBusy || !libraryRoot) return;
        libraryBusy = true;
        libraryActionMsg = "Limpando cópias originais…";
        runTool(["limpar-originais", libraryRoot], r => {
            layer.libraryBusy = false;
            if (r && r.ok)
                layer.libraryActionMsg = `Cópias removidas · ${String(r.liberados_mb).replace(".", ",")} MB liberados`;
            else
                layer.libraryActionMsg = "Não foi possível limpar as cópias";
            layer.scan();
        });
    }
    function setPlaylistVideo(playlistName, videoUrl) {
        let map = {};
        try { map = JSON.parse(cfg.PlaylistVideos || "{}"); } catch (e) {}
        if (videoUrl)
            map[playlistName] = videoUrl;
        else
            delete map[playlistName];
        wallpaper.setConfig("PlaylistVideos", JSON.stringify(map));
    }

    // ---------- recursos de player moderno ----------
    readonly property color playerAccent: cfg.CoverColors && music.coverColor !== "" ? music.coverColor : theme.accent

    property bool measuring: false
    property int lyricsCheckedFor: -1
    function afterScan(list) {
        if (!measuring && list.some(t => t.lufs === null || t.lufs === undefined)) {
            measuring = true;
            runTool(["medir", libraryRoot], () => { measuring = false; scan(); });
        }
        if (cfg.LyricsOnline && lyricsCheckedFor !== list.length) {
            lyricsCheckedFor = list.length;
            runTool(["letras", libraryRoot], r => {
                if (r && r.letras > 0) { metaCache = {}; readMeta(music.url); }
            });
        }
    }

    function parseLrc(text) {
        const out = [];
        for (const line of String(text || "").split(/\r?\n/)) {
            const re = /\[(\d+):(\d+(?:\.\d+)?)\]/g;
            const words = line.replace(/\[[^\]]*\]/g, "").trim();
            let m;
            while ((m = re.exec(line)) !== null)
                out.push({ t: parseInt(m[1]) * 60 + parseFloat(m[2]), text: words });
        }
        return out.sort((a, b) => a.t - b.t);
    }

    // retomar de onde parou
    property bool resumeDone: false
    function saveResume() {
        if (!music.url || !cfg.ResumePlayback)
            return;
        wallpaper.setConfig("LastTrack", music.url);
        wallpaper.setConfig("LastPos", Math.floor(music.pos));
    }
    Timer {
        interval: 30000
        repeat: true
        running: layer.music.playing && layer.cfg.ResumePlayback
        onTriggered: layer.saveResume()
    }

    // timer de sono: 0 = desligado, -1 = no fim da faixa, N = minutos
    property int sleepMode: 0
    property real sleepEnd: 0
    property int sleepLeft: 0
    function cycleSleep() {
        const steps = [0, 15, 30, 45, 60, 90, -1];
        setSleep(steps[(steps.indexOf(sleepMode) + 1) % steps.length]);
    }
    function setSleep(m) {
        sleepMode = m;
        sleepEnd = m > 0 ? Date.now() + m * 60000 : 0;
        sleepTick();
    }
    function sleepTick() {
        if (sleepMode <= 0) { sleepLeft = 0; return; }
        const ms = sleepEnd - Date.now();
        sleepLeft = Math.max(1, Math.ceil(ms / 60000));
        if (ms <= 12000) {
            music.command("sleepFade", 12);
            sleepMode = 0;
            sleepLeft = 0;
        }
    }
    Timer { interval: 5000; repeat: true; running: layer.sleepMode > 0; onTriggered: layer.sleepTick() }
    function onTrackChanged() {
        if (sleepMode === -1 && music.playing) {
            music.command("sleepFade", 1.5);
            sleepMode = 0;
        }
        saveResume();
        pushMprisState();
    }

    // fila "Tocar a seguir"
    function trackPayload(url) {
        const t = tracksByUrl[url];
        if (!t) return null;
        return { url: t.url, name: t.name, lufs: typeof t.lufs === "number" ? t.lufs : null };
    }
    function enqueueNext(url) {
        const p = trackPayload(url);
        if (p) music.command("enqueueNext", p);
    }
    function enqueueEnd(url) {
        const p = trackPayload(url);
        if (p) music.command("enqueueEnd", p);
    }
    function removeQueue(idx) { music.command("removeQueue", idx); }
    function moveQueue(from, to) { music.command("moveQueue", { from: from, to: to }); }
    function clearQueue() { music.command("clearQueue"); }
    function playQueueIndex(idx) { music.command("playQueueIndex", idx); }

    function nextPlaylist() {
        const all = [""].concat(favoriteCount > 0 ? ["__favoritas__"] : []).concat(playlistNames);
        wallpaper.setConfig("MusicPlaylist", all[(all.indexOf(activeList) + 1) % all.length]);
    }

    function trackInfo(name) {
        const i = name.indexOf(" - ");
        return i > 0 ? { title: name.slice(i + 3), artist: name.slice(0, i) } : { title: name, artist: "" };
    }

    function sendPlaylist() {
        const list = [];
        for (let i = 0; i < visibleTracks.count; i++) {
            const t = visibleTracks.get(i);
            const full = tracksByUrl[t.fileUrl];
            list.push({ url: t.fileUrl, name: t.fileBaseName, lufs: full && typeof full.lufs === "number" ? full.lufs : null });
        }
        player.run(`wp.setPlaylist(${JSON.stringify(list)})`);
        if (!resumeDone && music.ready && list.length) {
            resumeDone = true;
            if (cfg.ResumePlayback && cfg.LastTrack && !cfg.AutoplayMusic)
                music.command("cue", { url: cfg.LastTrack, pos: cfg.LastPos });
        }
    }

    function parsedEqBands() {
        const parts = String(cfg.EqBands || "0,0,0,0,0").split(",").map(x => Number(x));
        const out = [0, 0, 0, 0, 0];
        for (let i = 0; i < 5; i++)
            if (isFinite(parts[i])) out[i] = Math.max(-12, Math.min(12, parts[i]));
        return out;
    }

    function sendSettings() {
        player.run(`wp.setSettings(${JSON.stringify({
            volume: cfg.MusicVolume / 100,
            shuffle: cfg.Shuffle,
            repeatCount: cfg.RepeatCount,
            normalize: cfg.Normalize,
            crossfade: cfg.Crossfade,
            smoothPause: cfg.SmoothPause,
            autoplay: cfg.AutoplayMusic,
            visualizer: cfg.ShowVisualizer && cfg.ShowPlayer,
            reactive: !!cfg.MusicReactive && !wallpaper.isPreview,
            eqEnabled: !!cfg.EqEnabled,
            eqBands: parsedEqBands(),
            accent: String(theme.accent),
            visible: wallpaper.desktopVisible
        })})`);
    }

    Connections {
        target: layer.wallpaper.configuration
        function onValueChanged(key, value) {
            Qt.callLater(layer.sendSettings);
            if (key === "LyricsOnline" && value) {
                layer.lyricsCheckedFor = -1;
                layer.afterScan(layer.tracksAll);
            }
            if (key === "PomodoroFocusMin" || key === "PomodoroShortMin" || key === "PomodoroLongMin")
                layer.pomoApplyConfig();
            if (key === "ClockShowWeather" || key === "WeatherCity")
                weatherDebounce.restart();
            if (key === "MprisEnabled") {
                if (value) layer.ensureMpris();
                else layer.stopMpris();
            }
            if (key === "MusicVolume" || key === "Shuffle" || key === "RepeatCount")
                Qt.callLater(layer.pushMprisState);
        }
    }
    Connections {
        target: layer.wallpaper
        function onDesktopVisibleChanged() {
            layer.sendSettings();
            if (!layer.wallpaper.desktopVisible) {
                layer.editMode = false;
                layer.weatherOpen = false;
            }
        }
    }
    Connections {
        target: corner
        function onPanelOpenChanged() {
            if (corner.panelOpen)
                layer.weatherOpen = false;
        }
    }

    // ---------- ponte MPRIS2 (D-Bus) ----------
    property int mprisPort: 0
    property string mprisToken: ""
    property var mprisPollXhr: null
    property bool mprisStarting: false
    property bool mprisDestroyed: false

    function ensureMpris() {
        if (wallpaper.isPreview || !cfg.MprisEnabled || mprisPort > 0 || mprisStarting || mprisDestroyed)
            return;
        mprisStarting = true;
        runScript(mprisScript, ["--ensure"], r => {
            layer.mprisStarting = false;
            if (r && r.ok && r.port && r.token && layer.cfg.MprisEnabled && !layer.mprisDestroyed) {
                layer.mprisPort = r.port;
                layer.mprisToken = r.token;
                layer.pushMprisState();
                layer.pollMpris();
            } else if (layer.cfg.MprisEnabled && !layer.mprisDestroyed) {
                mprisRetryTimer.restart();
            }
        });
    }
    function stopMpris() {
        if (mprisPollXhr) {
            try { mprisPollXhr.abort(); } catch (e) {}
            mprisPollXhr = null;
        }
        if (mprisPort > 0 && mprisToken) {
            const port = mprisPort, tok = mprisToken;
            mprisPort = 0;
            mprisToken = "";
            const xhr = new XMLHttpRequest();
            xhr.open("POST", `http://127.0.0.1:${port}/shutdown`, true);
            xhr.setRequestHeader("X-Token", tok);
            xhr.send("{}");
        } else {
            mprisPort = 0;
            mprisToken = "";
        }
    }
    function pushMprisState() {
        if (!mprisPort || !mprisToken || wallpaper.isPreview || mprisDestroyed)
            return;
        const xhr = new XMLHttpRequest();
        xhr.open("POST", `http://127.0.0.1:${mprisPort}/state`, true);
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.setRequestHeader("X-Token", mprisToken);
        const payload = {
            playing: !!music.playing,
            url: music.url || "",
            title: music.info.title || music.name || "",
            artist: music.info.artist || "",
            album: music.info.album || "",
            cover: music.cover ? String(music.cover).split("?")[0] : "",
            pos: music.pos || 0,
            dur: music.dur || 0,
            volume: (cfg.MusicVolume ?? 60) / 100,
            shuffle: !!cfg.Shuffle,
            repeatCount: Number(cfg.RepeatCount ?? 0),
            canGoNext: visibleTracks.count > 1 || (music.queue && music.queue.length > 0),
            canGoPrev: visibleTracks.count > 0
        };
        xhr.send(JSON.stringify(payload));
    }
    function handleMprisCmd(c) {
        if (!c || !c.cmd) return;
        if (c.cmd === "setVolume") wallpaper.setConfig("MusicVolume", Math.max(0, Math.min(100, Number(c.arg) || 0)));
        else if (c.cmd === "setShuffle") wallpaper.setConfig("Shuffle", !!c.arg);
        else if (c.cmd === "setRepeat") wallpaper.setConfig("RepeatCount", Number(c.arg) || 0);
        else music.command(c.cmd, c.arg);
    }
    function pollMpris() {
        if (!mprisPort || !mprisToken || mprisDestroyed || !cfg.MprisEnabled || wallpaper.isPreview)
            return;
        const xhr = new XMLHttpRequest();
        mprisPollXhr = xhr;
        xhr.open("GET", `http://127.0.0.1:${mprisPort}/poll`, true);
        xhr.setRequestHeader("X-Token", mprisToken);
        xhr.timeout = 25000;
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (layer.mprisPollXhr === xhr)
                layer.mprisPollXhr = null;
            if (layer.mprisDestroyed || !layer.cfg.MprisEnabled || !layer.mprisPort)
                return;
            if (xhr.status === 200) {
                try {
                    const res = JSON.parse(xhr.responseText);
                    for (const c of (res.commands || []))
                        layer.handleMprisCmd(c);
                } catch (e) {}
                Qt.callLater(layer.pollMpris);
            } else {
                layer.mprisPort = 0;
                layer.mprisToken = "";
                mprisRetryTimer.restart();
            }
        };
        xhr.send();
    }
    Timer {
        id: mprisHeartbeat
        interval: 5000
        repeat: true
        running: layer.mprisPort > 0 && layer.music.playing
        onTriggered: layer.pushMprisState()
    }
    Timer {
        id: mprisRetryTimer
        interval: 3000
        onTriggered: layer.ensureMpris()
    }

    // ---------- estado da música (vem da página de áudio do player) ----------
    readonly property QtObject music: QtObject {
        property bool ready: false
        property bool playing: false
        property int index: -1
        property string url: ""
        property string name: ""
        property real pos: 0
        property real dur: 0
        property real bass: 0
        property var queue: []
        property string cover: ""
        property string coverColor: ""
        property var lyrics: []
        property var tags: ({})
        property real posStamp: 0
        onPosChanged: posStamp = Date.now()
        readonly property var info: {
            const f = layer.trackInfo(name);
            const t = layer.tracksByUrl[url] || {};
            return { title: t.title || tags.title || f.title, artist: t.artist || tags.artist || f.artist,
                     album: t.album || tags.album || "", year: t.year || String(tags.date || "").slice(0, 4) };
        }
        onUrlChanged: {
            layer.syncCurrentLyricOffset();
            layer.readMeta(url);
            layer.onTrackChanged();
        }
        onPlayingChanged: {
            layer.saveResume();
            layer.pushMprisState();
        }
        onDurChanged: layer.pushMprisState()
        onCoverChanged: layer.pushMprisState()
        function command(cmd, arg) {
            player.run(`wp.command(${JSON.stringify(cmd)}, ${JSON.stringify(arg ?? null)})`);
        }
    }

    // ---------- capa e tags (ffmpeg local, com cache em ~/.cache) ----------
    property var metaCache: ({})
    readonly property string coverScript: decodeURIComponent(Qt.resolvedUrl("../code/capa.sh").toString().replace("file://", ""))

    function shellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }
    function readMeta(url) {
        music.cover = "";
        music.coverColor = "";
        music.lyrics = [];
        music.tags = {};
        if (!url)
            return;
        const c = metaCache[url];
        if (c) {
            music.cover = c.cover;
            music.coverColor = c.color;
            music.lyrics = c.lyrics;
            music.tags = c.tags;
            return;
        }
        const file = decodeURIComponent(url.replace("file://", ""));
        const out = (StandardPaths.writableLocation(StandardPaths.GenericCacheLocation).toString().replace("file://", "")
                     + "/cambrith-wallpaper/capas/" + Qt.md5(url) + ".jpg");
        const cmd = ["sh", coverScript, file, out].map(shellQuote).join(" ");
        metaExec.pending[cmd] = url;
        metaExec.connectSource(cmd);
    }
    P5Support.DataSource {
        id: metaExec
        engine: "executable"
        connectedSources: []
        property var pending: ({})
        onNewData: (source, data) => {
            const url = pending[source];
            delete pending[source];
            disconnectSource(source);
            if (!url)
                return;
            const outText = String(data["stdout"] || "");
            let cover = "";
            const m = outText.match(/^CAPA:(.*)$/m);
            if (m)
                cover = "file://" + m[1];
            const cm = outText.match(/^COR:(#[0-9a-fA-F]{6})$/m);
            const color = cm ? cm[1] : "";
            let lyrics = [];
            const lm = outText.match(/^LETRA:(.*)$/m);
            if (lm) {
                try { lyrics = layer.parseLrc(JSON.parse(lm[1])); } catch (e) {}
            }
            let tags = {};
            try {
                const t = JSON.parse(outText.slice(outText.indexOf("\n{") + 1)).format.tags || {};
                for (const k in t)
                    tags[k.toLowerCase()] = String(t[k]).trim();
            } catch (e) {}
            layer.metaCache[url] = { cover: cover, color: color, lyrics: lyrics, tags: tags };
            if (layer.music.url === url) {
                layer.music.cover = cover;
                layer.music.coverColor = color;
                layer.music.lyrics = lyrics;
                layer.music.tags = tags;
            }
        }
    }

    // ---------- organizar músicas: capa oficial, álbum e ano (MusicBrainz) ----------
    property bool organizing: false
    property string organizeStatus: ""
    readonly property string organizeScript: decodeURIComponent(Qt.resolvedUrl("../code/organizar.py").toString().replace("file://", ""))
    function organize() {
        if (organizing)
            return;
        organizing = true;
        organizeStatus = "Buscando capas oficiais…";
        const folder = decodeURIComponent(String(cfg.MusicFolder).replace("file://", ""));
        organizeExec.connectSource(["python3", "-I", organizeScript, "organizar", folder].map(shellQuote).join(" "));
    }
    P5Support.DataSource {
        id: organizeExec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            layer.organizing = false;
            const lines = String(data["stdout"] || "").trim().split("\n");
            let fim = null;
            try { fim = JSON.parse(lines[lines.length - 1]).fim; } catch (e) {}
            if (!fim) {
                layer.organizeStatus = "Não foi possível organizar agora. Verifique a internet e tente de novo.";
                return;
            }
            const parts = [];
            if (fim.organizadas) parts.push(fim.organizadas === 1 ? "1 música organizada" : fim.organizadas + " músicas organizadas");
            if (fim.ja_estavam) parts.push(fim.ja_estavam + " já estavam");
            if (fim.nao_encontradas) parts.push(fim.nao_encontradas + " sem capa oficial");
            if (fim.erros) parts.push(fim.erros + " com erro");
            layer.organizeStatus = parts.length ? parts.join(" · ") : "Nenhuma música na pasta";
            layer.metaCache = {};
            layer.readMeta(layer.music.url);
            layer.scan();
        }
    }

    function onEngineReady() {
        music.ready = true;
        sendSettings();
        sendPlaylist();
    }

    Component.onCompleted: {
        pomoApplyConfig();
        if (!wallpaper.isPreview) {
            if (cfg.MprisEnabled) ensureMpris();
            if (cfg.ClockShowWeather && String(cfg.WeatherCity || "").trim() !== "") refreshWeather(false);
        }
    }
    Component.onDestruction: {
        mprisDestroyed = true;
        saveResume();
        stopMpris();
    }

    // ---------- linhas-guia ----------
    Rectangle {
        x: Math.round(layer.guideV)
        width: 1
        height: layer.height
        color: layer.theme.accent
        opacity: layer.guideV >= 0 ? 0.55 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
    }
    Rectangle {
        y: Math.round(layer.guideH)
        height: 1
        width: layer.width
        color: layer.theme.accent
        opacity: layer.guideH >= 0 ? 0.55 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
    }

    // ---------- widgets ----------
    ClockWidget {
        id: clock
        host: layer
    }

    PlayerWidget {
        id: player
        host: layer
    }

    StatsWidget {
        id: statsWidget
        host: layer
    }

    AgentsWidget {
        id: agentsWidget
        host: layer
    }

    MouseArea {
        anchors.fill: parent
        z: 49
        enabled: layer.weatherOpen
        visible: layer.weatherOpen
        onClicked: layer.weatherOpen = false
    }

    WeatherPopover {
        id: weatherPopover
        host: layer
        anchorItem: clock
        avoidItem: statsWidget
        z: 50
    }

    CornerControls {
        id: corner
        host: layer
    }
}
