// Prévia fora da tela: desenha os widgets sobre um quadro do vídeo e salva PNGs.
// Uso: QT_QPA_PLATFORM=offscreen qml tools/preview.qml -- <pasta de saída>
import QtQuick
import QtQuick.Window
import "../package/contents/ui" as UI

Window {
    id: win
    width: 1920
    height: 1080
    visible: true
    color: "black"

    Image { anchors.fill: parent; source: "quadro.jpg"; fillMode: Image.PreserveAspectCrop }
    UI.Effects {
        anchors.fill: parent
        cfg: fakeWallpaper.configuration
        animate: true
        bassLevel: layer.music.bass
        accentColor: layer.playerAccent
        focusMode: layer.focusMode
    }
    // painéis do Plasma (só para referência visual)
    Rectangle { width: parent.width; height: 38; color: "#0f2236" }

    QtObject {
        id: fakeWallpaper
        property bool desktopVisible: true
        property bool userPausedVideo: false
        property bool isPreview: true
        property var configuration: ({
            "VideoUrl": "file:///home/cambrith/Vídeos/wallpaper_final_1080p_respirando_v2.mp4",
            "VideoMode": "unico", "VideoMorning": "", "VideoAfternoon": "", "VideoNight": "", "PlaylistVideos": "{}",
            "PlaybackRate": 1.0, "Brightness": 0.0, "Saturation": 0.0, "Blur": 0.0, "PauseWhenMaximized": true,
            "Vignette": true, "VignetteStrength": 0.6, "TimeTint": true, "TintStrength": 1.0,
            "Rain": false, "RainAmount": 60, "Grain": false, "GrainStrength": 0.06,
            "MusicReactive": true, "MusicReactiveStrength": 0.65, "MusicReactiveMode": "teclado",
            "FocusDim": 0.42, "FocusHidePlayer": true, "FocusDoNotDisturb": true,
            "ShowClock": true, "ClockPos": "livre", "ClockX": 0.049, "ClockY": 0.084, "ClockSize": 96, "ClockWeight": 200,
            "ClockSeconds": false, "ClockShowDate": true, "ClockOpacity": 0.92, "Clock12h": false,
            "ClockGreeting": false, "ClockDateFormat": "completa", "ClockDateCase": "inicial",
            "ClockColor": "branco", "ClockShadow": true, "ClockAlign": "centro",
            "ClockShowSystem": false, "ClockShowWeather": true, "WeatherCity": "Campinas",
            "ShowPlayer": true, "PlayerStyle": "completo", "PlayerX": 0.764, "PlayerY": 0.218,
            "PlayerHideWhenIdle": false, "ShowVisualizer": true,
            "MusicFolder": "file:///home/cambrith/Músicas/Papel de Parede",
            "MusicPlaylist": "", "MusicVolume": 60, "Shuffle": true, "RepeatCount": -1, "AutoplayMusic": false,
            "Normalize": true, "Crossfade": 0, "SmoothPause": true, "ResumePlayback": true,
            "LastTrack": "", "LastPos": 0, "CoverColors": true, "ShowLyrics": true, "LyricsOnline": false, "LyricsKaraoke": true, "LyricsShowNext": true,
            "MprisEnabled": true, "ShowPomodoro": true, "PomodoroWhiteNoise": true, "PomodoroNoiseVolume": 40, "PomodoroFocusMin": 25, "PomodoroShortMin": 5, "PomodoroLongMin": 15,
            "PomodoroAutoFocusMode": true, "PomodoroAutoBreak": false, "PomodoroAutoFocus": false,
            "PomodoroSoundStart": true, "PomodoroSoundEnd": true, "PomodoroSoundStyle": "sino", "PomodoroSoundVolume": 70,
            "PomodoroWhiteNoise": true, "PomodoroNoiseVolume": 40,
            "EqEnabled": true, "EqPreset": "graves", "EqBands": "5,3,0,1,2",
            "ShowStats": true, "StatsStyle": "completo", "StatsX": 0.049, "StatsY": 0.69, "StatsInterval": 3, "StatsHideIp": true,
            "ShowAgents": true, "AgentsStyle": "completo", "AgentsHideWhenIdle": false, "AgentsX": 0.764, "AgentsY": 0.64,
            "AccentColor": "#7fc4ff"
        })
        function setConfig(k, v) { configuration[k] = v; }
    }

    UI.DesktopLayer {
        id: layer
        wallpaper: fakeWallpaper
        function fakePlaying() {
            systemLine = "CPU 18% · RAM 54%";
            agentsWaiting = 1;
            agentsLaunchers = [
                { id: "antigravity", name: "Antigravity", mascot: "antigravity" },
                { id: "claude", name: "Claude", mascot: "claude" },
                { id: "nod", name: "Nod", mascot: "nod" },
                { id: "minerva", name: "Minerva", mascot: "minerva" }
            ];
            agentsSummary = { sessions_today: 4, working: 2, waiting: 1, idle: 1 };
            agentsList = [
                {
                    id: "claude", key: "claude:computer-use-linux", name: "Claude", mascot: "claude",
                    state: "edit", state_label: "Editando código", project: "computer-use-linux",
                    task: "Editando server.py", focus: "Editando server.py", title: "Ajustar cliques relativos",
                    meta: "Opus 5.5 · 142k ctx", resume_cmd: "claude --resume 1234",
                    cwd: "/home/cambrith/Projetos/computer-use-linux", subagents: 1, uptime_min: 14,
                    steps_done: 0, steps_total: 0, steps: [], can_focus: true
                },
                {
                    id: "antigravity", key: "antigravity", name: "Antigravity", mascot: "antigravity",
                    state: "wait", state_label: "Aguardando você", project: "wallpaper-interativo",
                    task: "Aguardando escolha", focus: "Revisar plano do widget", title: "Organização De Agentes E Widgets",
                    meta: "Gemini 4 Neon · 154k ctx", resume_cmd: "", cwd: "/home/cambrith/Projetos/wallpaper-interativo",
                    subagents: 0, uptime_min: 20, steps_done: 2, steps_total: 4,
                    steps: [
                        { title: "Diagnosticar falhas de sincronia", status: "done" },
                        { title: "Evoluir painel dos agentes", status: "in_progress" },
                        { title: "Validar prévia offscreen", status: "pending" }
                    ],
                    can_focus: true
                },
                {
                    id: "nod", key: "nod", name: "Nod", mascot: "nod",
                    state: "run", state_label: "Executando comando", project: "Fluxos",
                    task: "Executando fluxo", focus: "Executando fluxo", title: "", meta: "",
                    subagents: 0, uptime_min: 9, steps_done: 0, steps_total: 0, steps: [], can_focus: true
                },
                {
                    id: "minerva_dev", key: "minerva_dev:auren", name: "Minerva Dev", mascot: "minerva_dev",
                    state: "idle", state_label: "Ocioso", project: "Auren IA",
                    task: "Pronto (fcc-claude)", focus: "Pronto (fcc-claude)", title: "", meta: "",
                    subagents: 0, uptime_min: 5, steps_done: 0, steps_total: 0, steps: [], can_focus: false
                }
            ];
            agentsRecent = [
                { id: "antigravity", agent: "Antigravity", mascot: "antigravity", title: "Organização De Agentes E Widgets", project: "wallpaper-interativo", ago: "agora", running: true, meta: "154 passos" },
                { id: "claude", agent: "Claude", mascot: "claude", title: "GRUB erro e opções avançadas", project: "cambrith-grub", ago: "2m", running: false, meta: "Opus 5.5 · 259k ctx", resume_cmd: "claude --resume abc" }
            ];
            weather.ready = true;
            weather.loading = false;
            weather.cidade = "Campinas, São Paulo";
            weather.temp = 17;
            weather.feelsLike = 16;
            weather.humidity = 88;
            weather.windKmh = 18;
            weather.desc = "Chuva";
            weather.icon = "weather-showers-symbolic";
            weather.rainingNow = true;
            weather.rainLikely = true;
            weather.rainShort = "Chovendo";
            weather.rainDetail = "2,4 mm/h · até 85% nas próximas horas";
            weather.todayMin = 14;
            weather.todayMax = 19;
            weather.precipToday = "12 mm";
            weather.uvText = "0 · Baixo";
            weather.sunLabel = "Nascer do sol";
            weather.sunTime = "05:21";
            weather.updatedAt = "20:40";
            weather.hourly = [
                { hora: "21h", temp: 17, prob: 85, icon: "weather-showers-symbolic" },
                { hora: "23h", temp: 16, prob: 75, icon: "weather-showers-scattered-symbolic" },
                { hora: "01h", temp: 15, prob: 45, icon: "weather-clouds-night-symbolic" },
                { hora: "03h", temp: 14, prob: 20, icon: "weather-few-clouds-night-symbolic" },
                { hora: "05h", temp: 14, prob: 10, icon: "weather-clear-night-symbolic" },
                { hora: "07h", temp: 16, prob: 10, icon: "weather-few-clouds-symbolic" }
            ];
            weather.daily = [
                { dia: "Sáb", min: 14, max: 21, prob: 75, icon: "weather-showers-symbolic", desc: "Chuva" },
                { dia: "Dom", min: 15, max: 25, prob: 15, icon: "weather-few-clouds-symbolic", desc: "Poucas nuvens" },
                { dia: "Seg", min: 16, max: 27, prob: 10, icon: "weather-clear-symbolic", desc: "Céu limpo" }
            ];
            weatherLine = "17°C · Chuva";
            weatherStatus = "Campinas, São Paulo · 17°C · Chuva";
            libraryBytes = 50541363;
            heavyTrackCount = 2;
            originalsBytes = 50541363;
            stats.ready = true;
            stats.cpu = 23;
            stats.cpuGhz = 2.9;
            stats.cpuTemp = 78;
            stats.gpu = 14;
            stats.gpuMhz = 333;
            stats.ram = 54;
            stats.ramUsedGb = 8.3;
            stats.ramTotalGb = 15.5;
            stats.swap = 44;
            stats.swapUsedGb = 7.0;
            stats.swapTotalGb = 16.0;
            stats.swapZram = true;
            stats.disk = 56;
            stats.diskFreeGb = 270;
            stats.diskTemp = 43;
            stats.netRxBps = 5120;
            stats.netTxBps = 81920;
            stats.netName = "GERIT_5G";
            stats.netType = "wifi";
            stats.netBand = "5 GHz";
            stats.netSignal = 51;
            stats.netIp = "192.168.0.111";
            stats.uptimeSec = 36900;
            stats.uptimeText = "10h 15m";
            stats.rxText = "5 KB/s";
            stats.txText = "80 KB/s";
            stats.bat = 60;
            stats.batStatus = "Not charging";
            const t = tracksAll.find(x => x.name.indexOf("In The End") >= 0) || tracksAll[0];
            if (t) {
                music.url = t.url;
                music.name = t.name;
            } else {
                music.name = "Linkin Park - In The End";
            }
            music.index = 0;
            music.playing = true;
            music.pos = 42;
            music.dur = 216;
            music.bass = 0.75;
            music.queue = tracksAll.slice(0, 2).map(x => x.url);
            music.lyrics = parseLrc("[00:40.00]I tried so hard and got so far\n[00:44.00]But in the end it doesn't even matter\n[00:48.50]I had to fall to lose it all");
        }
    }

    property var volTip: null
    property string out: Qt.application.arguments[Qt.application.arguments.length - 1]
    function shot(name, next) {
        win.contentItem.grabToImage(r => { r.saveToFile(out + "/" + name + ".png"); next(); });
    }
    Timer {
        interval: 1600; running: true
        onTriggered: {
            layer.fakePlaying();
            first.start();
        }
    }
    Timer {
        id: first; interval: 1100
        onTriggered: {
            shot("1-normal", () => {
                layer.weatherOpen = true;
                weatherShot.start();
            });
        }
    }
    Timer {
        id: weatherShot; interval: 320
        onTriggered: {
            shot("1f-clima-detalhes", () => {
                layer.weatherOpen = false;
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                // Simula ciclo completo: Musica -> Pomodoro (corte) -> Iniciar Foco -> Pausar -> Voltar Musica
                const beforeTrack = layer.music.name;
                pl.setCardMode("pomodoro");
                if (layer.music.playing)
                    console.warn("PREVIEW_ASSERT_FAIL: musica ainda tocando ao converter para Pomodoro");
                layer.pomoStart();
                if (!layer.pomoRunning || !layer.focusMode)
                    console.warn("PREVIEW_ASSERT_FAIL: pomoStart nao ativou pomoRunning/focusMode");
                layer.pomoSecondsLeft = 1452;
                layer.pomoRemainingMs = 1452000;
                pomoShot.start();
                console.log("PREVIEW_CYCLE_OPEN:", JSON.stringify({ beforeTrack, cardMode: pl.cardMode, musicPlaying: layer.music.playing, pomoRunning: layer.pomoRunning, focusMode: layer.focusMode }));
            });
        }
    }
    Timer {
        id: pomoShot; interval: 450
        onTriggered: {
            shot("1c-pomodoro", () => {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                layer.pomoTasks = [
                    { id: "a", name: "Revisar capítulo 4", est: 4, done_count: 2, note: "", project: "Faculdade", finished: false },
                    { id: "b", name: "Lista de exercícios", est: 2, done_count: 0, note: "pág. 80", project: "Faculdade", finished: false },
                    { id: "c", name: "Responder e-mails", est: 1, done_count: 1, note: "", project: "", finished: true }
                ];
                layer.pomoCurrentTaskId = "a";
                const day = (n, m) => ({ date: Qt.formatDate(new Date(Date.now() - n * 86400000), "yyyy-MM-dd"), minutes: m });
                layer.pomoStats = {
                    today: { minutes: 85 }, week: { minutes: 410, days: [day(6, 50), day(5, 120), day(4, 0), day(3, 75), day(2, 100), day(1, 0), day(0, 85)] },
                    total_minutes: 10080, streak: 4, days_used: 40,
                    last30: Array.from({ length: 30 }, (_, i) => day(29 - i, (i * 37) % 130)),
                    projects: [{ name: "Faculdade", minutes: 300 }, { name: "Trabalho", minutes: 110 }]
                };
                const t0 = Date.now() - 3600000 * 5;
                layer.pomoHistory = { pagina: 1, paginas: 3, total_blocos: 7, blocos: [
                    { start: t0, end: t0 + 6000000, minutes: 100, count: 2, sessions: [
                        { id: "x1", start: t0 + 3000000, end: t0 + 6000000, minutes: 50, kind: "completo", tarefa: "Revisar capítulo 4" },
                        { id: "x2", start: t0, end: t0 + 3000000, minutes: 50, kind: "completo", tarefa: "Revisar capítulo 4" }] },
                    { start: t0 - 86400000, end: t0 - 86400000 + 1500000, minutes: 25, count: 1, sessions: [
                        { id: "x3", start: t0 - 86400000, end: t0 - 86400000 + 1500000, minutes: 25, kind: "parcial", tarefa: "" }] }
                ] };
                pl.setCardMode("tasks");
                tasksShot.start();
            });
        }
    }
    Timer {
        id: tasksShot; interval: 450
        onTriggered: {
            shot("1g-tarefas", () => {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                pl.setCardMode("stats");
                statsShot.start();
            });
        }
    }
    Timer {
        id: statsShot; interval: 450
        onTriggered: {
            shot("1h-estatisticas", () => {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                pl.setCardMode("pomodoro");
                backShot.start();
            });
        }
    }
    Timer {
        id: backShot; interval: 450
        onTriggered: {
            shot("1i-pomodoro-rodape", () => {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                layer.pomoPause();
                const focusAfterPause = layer.focusMode;
                pl.returnToMusic();
                const trackAfterReturn = layer.music.name;
                console.log("PREVIEW_CYCLE_RETURN:", JSON.stringify({ focusAfterPause, cardMode: pl.cardMode, trackAfterReturn }));
                pl.setCardMode("queue");
                queueShot.start();
            });
        }
    }
    Timer {
        id: queueShot; interval: 450
        onTriggered: {
            shot("1e-fila", () => {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                pl.openBrowse();
                if (layer.playlistNames.indexOf("NCS - Nostalgia") >= 0)
                    pl.browseList = "NCS - Nostalgia";
                browseShot.start();
            });
        }
    }
    Timer {
        id: browseShot; interval: 450
        onTriggered: {
            shot("1b-playlists", () => {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                pl.setCardMode("music");
                layer.setFocusMode(true, false);
                layer.pomoRunning = true;
                focusShot.start();
            });
        }
    }
    Timer {
        id: focusShot; interval: 600
        onTriggered: {
            shot("1d-foco", () => {
                layer.setFocusMode(false, false);
                layer.pomoRunning = false;
                const corner = layer.children.find(c => c.hasOwnProperty("panelOpen"));
                corner.open = true;
                Qt.callLater(() => tmr.start());
            });
        }
    }
    Timer {
        id: tmr; interval: 450
        property int n: 0
        readonly property var secs: ["fundo", "foco", "foco-fim", "relogio", "musicas", "desempenho"]
        onTriggered: {
            const corner = layer.children.find(c => c.hasOwnProperty("panelOpen"));
            const panel = corner.children.find(c => c.hasOwnProperty("section"));
            const flick = findFlick(panel);
            if (n === 0) { shot("2-canto", () => { corner.openPanel(); n++; start(); }); return; }
            if (n >= 1 && n <= secs.length) {
                const atEnd = secs[n - 1] === "foco-fim";
                panelSection(atEnd ? "foco" : secs[n - 1]);
                if (flick) flick.contentY = atEnd ? Math.max(0, flick.contentHeight - flick.height) : 0;
                n++;
                delayShot.name = "3-painel-" + secs[n - 2];
                delayShot.start();
                return;
            }
            if (n === secs.length + 1) {
                corner.panelOpen = false;
                corner.open = false;
                layer.agentsList = [];
                layer.agentsWaiting = 0;
                n++;
                delayShot.name = "1g-agentes-espera";
                delayShot.start();
                return;
            }
            if (n === secs.length + 2) {
                const aw = layer.children.find(c => c.keyX === "AgentsX");
                if (aw) aw.tab = "history";
                n++;
                delayShot.name = "1h-agentes-historico";
                delayShot.start();
                return;
            }
            if (n === secs.length + 3) {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                layer.music.name = "Linkin Park - In The End";
                layer.music.dur = 218;
                layer.music.playing = false;
                layer.music.lyrics = layer.parseLrc(
                    "[offset:-964]\n" +
                    "[00:39.610]<00:39.610>Watch <00:39.640>the <00:39.700>time <00:39.790>go <00:39.850>right <00:40.800>out <00:41.170>the <00:41.250>window<00:41.620>\n" +
                    "[00:41.700]<00:41.700>Tryin' <00:41.810>to <00:41.890>hold <00:42.080>on, <00:42.690>d- <00:42.810>didn't <00:43.480>even <00:43.860>know<00:44.050>\n" +
                    "[00:44.060]<00:44.060>I <00:44.070>wasted <00:44.170>it <00:44.200>all <00:44.400>just <00:44.720>to <00:44.850>watch <00:45.520>you <00:45.990>go<00:46.241>"
                );
                layer.music.pos = 42.15;
                layer.music.posStamp = Date.now();
                if (pl) {
                    pl.livePos = 42.15;
                    pl.setCardMode("lyrics");
                }
                n++;
                delayShot.name = "1i-letras";
                delayShot.start();
                return;
            }
            if (n === secs.length + 4) {
                Qt.quit();
                return;
            }
            Qt.quit();
        }
    }
    Timer {
        id: delayShot; interval: 220
        property string name: ""
        onTriggered: shot(name, () => tmr.start())
    }
    function findFlick(item) {
        if (!item) return null;
        if (item.hasOwnProperty("contentY") && item.hasOwnProperty("contentHeight")) return item;
        for (const c of item.children) {
            const r = findFlick(c);
            if (r) return r;
        }
        return null;
    }
    function panelSection(s) {
        const corner = layer.children.find(c => c.hasOwnProperty("panelOpen"));
        const panel = corner.children.find(c => c.hasOwnProperty("section"));
        panel.section = s;
    }
}
