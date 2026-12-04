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
            "FocusDim": 0.42, "FocusHidePlayer": true,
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
            "LastTrack": "", "LastPos": 0, "CoverColors": true, "ShowLyrics": true, "LyricsOnline": false,
            "MprisEnabled": true, "ShowPomodoro": true, "PomodoroFocusMin": 25, "PomodoroShortMin": 5, "PomodoroLongMin": 15,
            "EqEnabled": true, "EqPreset": "graves", "EqBands": "5,3,0,1,2",
            "ShowStats": true, "StatsStyle": "completo", "StatsX": 0.049, "StatsY": 0.69, "StatsInterval": 3, "StatsHideIp": true,
            "AccentColor": "#7fc4ff"
        })
        function setConfig(k, v) { configuration[k] = v; }
    }

    UI.DesktopLayer {
        id: layer
        wallpaper: fakeWallpaper
        function fakePlaying() {
            systemLine = "CPU 18% · RAM 54%";
            weather.ready = true;
            weather.loading = false;
            weather.cidade = "Campinas, São Paulo";
            weather.temp = 23;
            weather.feelsLike = 24;
            weather.humidity = 76;
            weather.windKmh = 14;
            weather.desc = "Parcialmente nublado";
            weather.icon = "weather-clouds-symbolic";
            weather.rainingNow = false;
            weather.rainLikely = true;
            weather.rainShort = "Chuva às 17h (70%)";
            weather.rainDetail = "Chance de chuva de 75% nas próximas 12h (pico às 18h · ~4,2 mm)";
            weather.todayMin = 17;
            weather.todayMax = 26;
            weather.precipToday = "4,2 mm";
            weather.uvText = "6 · Alto";
            weather.sunLabel = "Pôr do sol";
            weather.sunTime = "18:42";
            weather.updatedAt = "20:25";
            weather.hourly = [
                { hora: "16h", temp: 24, prob: 35, icon: "weather-clouds-symbolic" },
                { hora: "18h", temp: 22, prob: 75, icon: "weather-showers-symbolic" },
                { hora: "20h", temp: 20, prob: 60, icon: "weather-showers-scattered-symbolic" },
                { hora: "22h", temp: 19, prob: 25, icon: "weather-clouds-night-symbolic" },
                { hora: "00h", temp: 18, prob: 15, icon: "weather-few-clouds-night-symbolic" },
                { hora: "02h", temp: 17, prob: 10, icon: "weather-clear-night-symbolic" }
            ];
            weather.daily = [
                { dia: "Sáb", min: 17, max: 24, prob: 75, icon: "weather-showers-symbolic", desc: "Chuva" },
                { dia: "Dom", min: 16, max: 27, prob: 15, icon: "weather-few-clouds-symbolic", desc: "Poucas nuvens" },
                { dia: "Seg", min: 17, max: 28, prob: 10, icon: "weather-clear-symbolic", desc: "Céu limpo" }
            ];
            weatherLine = "23°C · Chuva às 17h (70%)";
            weatherStatus = "Campinas, São Paulo · 23°C · Chuva às 17h (70%)";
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
                pl.cardMode = "pomodoro";
                layer.pomoRunning = true;
                layer.pomoSecondsLeft = 1452;
                pomoShot.start();
            });
        }
    }
    Timer {
        id: pomoShot; interval: 450
        onTriggered: {
            shot("1c-pomodoro", () => {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                pl.cardMode = "queue";
                queueShot.start();
            });
        }
    }
    Timer {
        id: queueShot; interval: 450
        onTriggered: {
            shot("1e-fila", () => {
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                pl.cardMode = "music";
                layer.focusMode = true;
                focusShot.start();
            });
        }
    }
    Timer {
        id: focusShot; interval: 600
        onTriggered: {
            shot("1d-foco", () => {
                layer.focusMode = false;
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
        readonly property var secs: ["fundo", "relogio", "musicas", "desempenho"]
        onTriggered: {
            const corner = layer.children.find(c => c.hasOwnProperty("panelOpen"));
            const panel = corner.children.find(c => c.hasOwnProperty("section"));
            const flick = findFlick(panel);
            if (n === 0) { shot("2-canto", () => { corner.openPanel(); n++; start(); }); return; }
            if (n >= 1 && n <= secs.length) {
                panelSection(secs[n - 1]);
                if (flick) flick.contentY = 0;
                n++;
                delayShot.name = "3-painel-" + secs[n - 2];
                delayShot.start();
                return;
            }
            if (n === secs.length + 1) {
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
