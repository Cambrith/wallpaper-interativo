// Prévia fora da tela: desenha os widgets sobre um quadro do vídeo e salva PNGs.
// Uso: QT_QPA_PLATFORM=offscreen qml tools/preview.qml -- <pasta de saída>
// (a configuração é um objeto simples com os padrões de main.xml; não reage a mudanças)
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
    Image { anchors.fill: parent; source: "../package/contents/images/vinheta.png"; opacity: 0.6 }
    Rectangle { anchors.fill: parent; color: Qt.rgba(0.12, 0.20, 0.47, 0.16) }
    // painéis do Plasma (só para referência visual)
    Rectangle { width: parent.width; height: 38; color: "#0f2236" }

    QtObject {
        id: fakeWallpaper
        property bool desktopVisible: true
        property bool userPausedVideo: false
        property var configuration: ({"VideoUrl": "file:///home/cambrith/Vídeos/wallpaper_final_1080p_respirando_v2.mp4", "PlaybackRate": 1.0, "Brightness": 0.0, "Saturation": 0.0, "Blur": 0.0, "PauseWhenMaximized": true, "Vignette": true, "VignetteStrength": 0.6, "TimeTint": true, "TintStrength": 1.0, "Rain": false, "RainAmount": 60, "Grain": false, "GrainStrength": 0.06, "ShowClock": true, "ClockPos": "livre", "ClockX": 0.56, "ClockY": 0.1, "ClockSize": 96, "ClockWeight": 200, "ClockSeconds": false, "ClockShowDate": true, "ClockOpacity": 0.92, "Clock12h": false, "ClockGreeting": true, "ClockDateFormat": "completa", "ClockDateCase": "inicial", "ClockColor": "branco", "ClockShadow": true, "ShowPlayer": true, "PlayerStyle": "completo", "PlayerX": 0.03, "PlayerY": 0.7, "PlayerHideWhenIdle": false, "ShowVisualizer": true, "MusicFolder": "file://" + Qt.application.arguments[Qt.application.arguments.length - 1] + "/../musicas", "MusicPlaylist": "", "MusicVolume": 60, "Shuffle": true, "RepeatCount": -1, "AutoplayMusic": false, "Normalize": true, "Crossfade": 0, "SmoothPause": true, "ResumePlayback": true, "LastTrack": "", "LastPos": 0, "CoverColors": true, "ShowLyrics": true, "LyricsOnline": false, "AccentColor": "#7fc4ff"})
        function setConfig(k, v) { configuration[k] = v; }
    }

    UI.DesktopLayer {
        id: layer
        wallpaper: fakeWallpaper
        function fakePlaying() {
            music.name = "Slipknot - Duality";
            const t = tracksAll.find(x => x.name.indexOf("Duality") >= 0);
            if (t) music.url = t.url;
            music.index = 0;
            music.playing = true;
            music.pos = 83;
            music.dur = 201;
        }
    }

    property var volTip: null
    property var dragPl: null
    property string out: Qt.application.arguments[Qt.application.arguments.length - 1]
    property int step: 0
    function shot(name, next) {
        win.contentItem.grabToImage(r => { r.saveToFile(out + "/" + name + ".png"); next(); });
    }
    Timer {
        interval: 1500; running: true
        onTriggered: {
            shot("0-ocioso", () => {
                layer.fakePlaying();
                // dica do botão de volume (simula o mouse parado em cima) para a foto 1
                const tips = [];
                const walk = it => { for (const c of it.children) { if (c.hasOwnProperty("armed")) tips.push(c); walk(c); } };
                walk(layer);
                win.volTip = tips.find(t => t.text.indexOf("Volume") === 0) || null;
                if (win.volTip) win.volTip.armed = true;
                first.start();   // espera a capa e as tags serem lidas
            });
        }
    }
    Timer {
        id: first; interval: 1200
        onTriggered: {
            const corner = layer.children.find(c => c.hasOwnProperty("panelOpen"));
            shot("1-normal", () => {
                if (win.volTip) win.volTip.armed = false;
                const pl = layer.children.find(c => c.keyX === "PlayerX");
                pl.openVolume();
                volShot.start();
            });
        }
    }
    Timer {
        id: volShot; interval: 500
        onTriggered: {
            const corner = layer.children.find(c => c.hasOwnProperty("panelOpen"));
            shot("1b-volume", () => {
                layer.children.find(c => c.keyX === "PlayerX").volumeOsd = false;
                corner.open = true;
                Qt.callLater(() => tmr.start());
            });
        }
    }
    Timer {
        id: tmr; interval: 700
        property int n: 0
        readonly property var secs: ["animacao", "efeitos", "relogio", "player", "musicas", "aparencia"]
        onTriggered: {
            const corner = layer.children.find(c => c.hasOwnProperty("panelOpen"));
            const clock = layer.children.find(c => c.keyPreset === "ClockPos");
            if (n === 0) { shot("2-canto", () => { corner.openPanel(); n++; start(); }); return; }
            if (n >= 1 && n <= secs.length) {
                panelSection(secs[n - 1]);
                Qt.callLater(() => shot("3-painel-" + secs[n - 1], () => { n++; start(); }));
                return;
            }
            if (n === secs.length + 1) {
                panelSection("musicas");
                const panel = corner.children.find(c => c.hasOwnProperty("section"));
                panel.children.find(c => c.hasOwnProperty("openFor")).openFor({ path: "/x/y.flac", title: "In The End", artist: "Linkin Park", album: "", list: "Foco", name: "In The End [Official HD Music Video] - Linkin Park" });
                n++; interval: 900; start(); return;
            }
            if (n === secs.length + 2) {
                shot("5-editor", () => { n++; start(); });
                return;
            }
            if (n === secs.length + 3) {
                corner.panelOpen = false; corner.open = false; layer.editMode = true;
                clock.lift(20, 20);
                clock.moveTo(layer.width / 2 - clock.width / 2 + 20 + 5, 300);
                console.log("guia vertical:", layer.guideV, "x do relógio:", clock.tx, "centro:", (layer.width - clock.width) / 2);
                n++; interval = 1500; start(); return;
            }
            if (n === secs.length + 4) {
                shot("4-arrastando", () => {
                    clock.drop();
                    layer.editMode = false;
                    // player: segura, levanta e é arrastado para a direita; fotos durante o movimento
                    const pl = layer.children.find(c => c.keyX === "PlayerX");
                    pl.pressing = true;
                    win.dragPl = pl;
                    n++; interval = 120; start();
                });
                return;
            }
            const pl = win.dragPl;
            const k = n - secs.length - 5;
            if (k === 0) { shot("7-segurando", () => { pl.lift(100, 60); n++; interval = 300; start(); }); return; }
            if (k === 1) { pl.moveTo(pl.x + 100 + 500, pl.y + 60 - 120); n++; interval = 90; start(); return; }
            if (k === 2) { shot("8-movendo", () => { n++; interval = 700; start(); }); return; }
            if (k === 3) { shot("9-levantado", () => { pl.drop(); n++; interval = 90; start(); }); return; }
            if (k === 4) {
                shot("10-assentando", () => {
                    // simula arrastar a linha do tempo até 60%
                    const all = [];
                    const walk = it => { for (const c of it.children) { if (c.hasOwnProperty("dragging") && c.hasOwnProperty("frac")) all.push(c); walk(c); } };
                    walk(pl);
                    const sc = all[0];
                    sc.dragging = true; sc.frac = 0.6;
                    pl.music.command("preview", 0.6);
                    n++; interval = 500; start();
                });
                return;
            }
            shot("11-tempo", () => Qt.quit());
        }
    }
    function panelSection(s) {
        const corner = layer.children.find(c => c.hasOwnProperty("panelOpen"));
        const panel = corner.children.find(c => c.hasOwnProperty("section"));
        panel.section = s;
    }
}
