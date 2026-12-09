/*
 * Player de música, posicionável. A interface é QML (clicável e arrastável);
 * uma mini página web (audio/audio.html) toca o áudio e desenha o visualizador real.
 * Também integra de forma limpa as abas de Pomodoro e Fila ("A seguir").
 */
import QtQuick
import QtQuick.Layouts
import QtWebEngine
import QtQuick.Effects
import QtQuick.Shapes
import org.kde.kirigami as Kirigami

Movable {
    id: pw

    keyX: "PlayerX"
    keyY: "PlayerY"
    label: "Player"
    z: cardMode !== "music" ? 20 : 0

    readonly property var cfg: host.cfg
    readonly property var t: host.theme
    readonly property var music: host.music
    // modo interno do card: "music", "browse", "pomodoro", "queue", "lyrics"
    property string cardMode: "music"
    property string browseList: ""
    property int pomoPhraseSeed: 0
    readonly property bool lyricsEnabled: !!cfg.ShowLyrics && !compact
    onLyricsEnabledChanged: if (!lyricsEnabled && cardMode === "lyrics") setCardMode("music")
    readonly property string pomoEndPrefix: (pw.host.pomoRunning && cfg.PomodoroShowEnd !== false && pw.host.pomoEndTimeMs > 0)
        ? "Termina às " + Qt.formatTime(new Date(pw.host.pomoEndTimeMs), cfg.Clock12h ? "h:mm AP" : "HH:mm") + " · " : ""
    readonly property string pomoPhrase: pw.host.pomoNotice !== "" ? pw.host.pomoNotice : pomoEndPrefix + pomoPhraseBase
    readonly property string pomoPhraseBase: {
        if (pw.host.pomoNotice !== "")
            return pw.host.pomoNotice;
        const idx = pw.host.pomoCompleted + pw.pomoPhraseSeed;
        if (pw.host.pomoPhase !== "focus") {
            const brk = [
                "Respire fundo e descanse os olhos.",
                "Afaste-se da tela por alguns minutos.",
                "Pequena pausa, mente renovada.",
                "Alongue os ombros e hidrate-se."
            ];
            return brk[idx % brk.length];
        }
        if (pw.host.pomoRunning) {
            const run = [
                "Atenção plena no momento.",
                "Você está no fluxo · siga firme.",
                "Um passo de cada vez.",
                "Proteja este bloco de foco.",
                "Constância vence a pressa."
            ];
            return run[idx % run.length];
        }
        const idle = [
            "Uma tarefa de cada vez.",
            "Foco total no que importa agora.",
            "Menos ruído, mais clareza.",
            "Silêncio externo, mente presente.",
            "Comece pequeno, mantenha o ritmo."
        ];
        return idle[idx % idle.length];
    }
    function setCardMode(nextMode) {
        if (nextMode !== "music" && nextMode !== "browse" && nextMode !== "pomodoro" && nextMode !== "queue" && nextMode !== "lyrics" && nextMode !== "tasks" && nextMode !== "stats")
            return;
        volumeOsd = false;
        scrub.dragging = false;
        clearTip();
        if (nextMode === "tasks")
            pw.host.pomoTasksLoad();
        if (nextMode === "stats") {
            pw.host.pomoStatsRefresh();
            pw.host.pomoHistoryRefresh(1);
        }
        if (nextMode === "pomodoro" && !isPomodoro) {
            pomoPhraseSeed += 1;
            pw.host.haltMusicForPomodoro();
        }
        cardMode = nextMode;
        pw.host.sendSettings();
    }
    function returnToMusic() {
        if (pw.host.pomoRunning)
            pw.host.pomoPause();
        else if (pw.host.focusAutoEnabled)
            pw.host.setFocusMode(false, false);
        setCardMode("music");
    }
    onCompactChanged: if (compact && cardMode !== "music") returnToMusic()
    function openBrowse() {
        browseList = pw.host.activeList;
        setCardMode("browse");
    }
    function playlistTitle(id) {
        if (id === "__favoritas__") return "Favoritas";
        return id || "Todas";
    }
    function playlistCount(id) {
        if (id === "") return pw.host.tracksAll.length;
        if (id === "__favoritas__") return pw.host.favoriteCount;
        const p = pw.host.playlistInfo.find(x => x.name === id);
        return p ? p.count : 0;
    }
    readonly property string effectiveBrowseList: (browseList === "__favoritas__" && pw.host.favoriteCount > 0)
        ? "__favoritas__"
        : (pw.host.playlistNames.indexOf(browseList) >= 0 ? browseList : "")
    readonly property var browseTracks: {
        const bl = effectiveBrowseList;
        const items = pw.host.tracksAll.filter(t => bl === "" || (bl === "__favoritas__" ? !!t.favorite : t.list === bl));
        return items.slice().sort((a, b) => {
            const ta = (a.title || pw.host.trackInfo(a.name).title || "").toLowerCase();
            const tb = (b.title || pw.host.trackInfo(b.name).title || "").toLowerCase();
            return ta.localeCompare(tb);
        });
    }

    // paleta dedicada: azul/capa no modo música; vermelho Pomodoro no modo foco
    property color musicAccent: host.playerAccent
    Behavior on musicAccent { ColorAnimation { duration: 600; easing.type: Easing.InOutQuad } }

    readonly property bool isPomodoro: cardMode === "pomodoro" || cardMode === "tasks" || cardMode === "stats"
    readonly property color pomoPrimary: host.pomoColor
    readonly property color pomoDeep: host.pomoColorDeep
    readonly property color pomoHover: host.pomoColorLight
    readonly property color pomoPressed: host.pomoColorDeep
    readonly property color accent: isPomodoro ? pomoPrimary : musicAccent

    // letra sincronizada: relógio de áudio compensado, palavra real e ataque vocal imediato
    readonly property bool showLyrics: cfg.ShowLyrics && music.lyrics.length > 0 && !compact
    property real livePos: 0
    readonly property real liveFrac: music.dur > 0 ? Math.max(0, Math.min(1, livePos / music.dur)) : 0
    property bool showRemaining: false
    function computeLivePos() {
        if (!pw.music.playing)
            return Math.max(0, pw.music.pos);
        const dt = pw.music.posStamp > 0 ? Math.max(0, Math.min(1.5, (Date.now() - pw.music.posStamp) / 1000)) : 0;
        return Math.max(0, pw.music.pos + dt - (pw.music.audioLatency || 0));
    }
    Connections {
        target: pw.music
        function onPosChanged() {
            const est = pw.computeLivePos();
            if (pw.music.playing && est < pw.livePos && (pw.livePos - est) < 0.14)
                return;
            pw.livePos = est;
        }
        function onPlayingChanged() { pw.livePos = pw.computeLivePos(); }
        function onUrlChanged() { pw.livePos = 0; }
    }
    Timer {
        interval: (pw.cardMode === "lyrics" && pw.cfg.LyricsKaraoke !== false) ? 33 : 200
        repeat: true
        running: pw.music.playing && pw.visible && (pw.cardMode === "music" || pw.cardMode === "lyrics") && pw.host.wallpaper.desktopVisible
        onTriggered: {
            const est = pw.computeLivePos();
            if (est < pw.livePos && (pw.livePos - est) < 0.12)
                return;
            pw.livePos = est;
        }
    }
    function escHtml(s) {
        return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
    function lerpColorHex(hexA, hexB, t) {
        const u = Math.max(0, Math.min(1, t));
        const a = parseInt(hexA.slice(1), 16);
        const b = parseInt(hexB.slice(1), 16);
        const r = Math.round(((a >> 16) & 255) + (((b >> 16) & 255) - ((a >> 16) & 255)) * u);
        const g = Math.round(((a >> 8) & 255) + (((b >> 8) & 255) - ((a >> 8) & 255)) * u);
        const bl = Math.round((a & 255) + ((b & 255) - (a & 255)) * u);
        return "#" + ((1 << 24) + (r << 16) + (g << 8) + bl).toString(16).slice(1);
    }
    function buildKaraokeHtml(line, karaokeOn, pos) {
        if (!line || !line.text)
            return "";
        if (!karaokeOn)
            return `<span style="color:#eef3fb">${escHtml(line.text)}</span>`;
        const effPos = pos + 0.04;
        if (effPos <= line.t - 0.01)
            return `<span style="color:#7d8ca6">${escHtml(line.text)}</span>`;

        const words = (line.words && line.words.length > 0)
            ? line.words
            : line.text.split(" ").filter(Boolean).map(w => ({ text: w }));
        if (!words.length)
            return `<span style="color:#ffffff">${escHtml(line.text)}</span>`;

        const out = [];
        if (line.words && line.words.length > 0) {
            for (let i = 0; i < words.length; i++) {
                const w = words[i];
                if (effPos < w.t) {
                    out.push(`<span style="color:#7d8ca6">${escHtml(w.text)}</span>`);
                } else {
                    const attack = Math.min(0.14, Math.max(0.05, (w.end - w.t) * 0.42));
                    const wp = Math.min(1, (effPos - w.t) / attack);
                    if (wp >= 0.99) {
                        out.push(`<span style="color:#ffffff">${escHtml(w.text)}</span>`);
                    } else {
                        const eased = 1 - Math.pow(1 - wp, 2);
                        out.push(`<span style="color:${lerpColorHex("#7d8ca6", "#ffffff", eased)}">${escHtml(w.text)}</span>`);
                    }
                }
            }
        } else {
            const vocalEnd = Math.max(line.t + 0.45, line.vocalEnd || line.end);
            const span = Math.max(0.3, vocalEnd - line.t);
            let totalW = 0;
            const weights = words.map(w => {
                let wt = pw.host.countSyllables(w.text);
                if (/[,;:—–]$/.test(w.text))
                    wt += 1.1;
                else if (/[.!?]$/.test(w.text))
                    wt += 1.5;
                totalW += wt;
                return wt;
            });
            let acc = 0;
            for (let i = 0; i < words.length; i++) {
                const wt = weights[i];
                const txt = words[i].text;
                const wStart = line.t + (acc / totalW) * span;
                const wDur = (wt / totalW) * span;
                if (effPos < wStart) {
                    out.push(`<span style="color:#7d8ca6">${escHtml(txt)}</span>`);
                } else {
                    const attack = Math.min(0.14, Math.max(0.05, wDur * 0.42));
                    const wp = Math.min(1, (effPos - wStart) / attack);
                    if (wp >= 0.99) {
                        out.push(`<span style="color:#ffffff">${escHtml(txt)}</span>`);
                    } else {
                        const eased = 1 - Math.pow(1 - wp, 2);
                        out.push(`<span style="color:${lerpColorHex("#7d8ca6", "#ffffff", eased)}">${escHtml(txt)}</span>`);
                    }
                }
                acc += wt;
            }
        }
        return out.join(" ");
    }
    readonly property var lyricState: {
        const L = music.lyrics;
        if (!L || !L.length)
            return { mode: "idle", prevText: "", text: "", html: "", nextText: "", nextAlpha: 0, approach: 0 };
        const pos = livePos + pw.host.currentLyricOffset;
        let cur = -1;
        for (let k = 0; k < L.length && L[k].t <= pos + 0.06; k++)
            cur = k;
        const nextIdx = cur + 1;
        const karaokeOn = pw.cfg.LyricsKaraoke !== false;

        if (cur >= 0 && pos <= L[cur].end) {
            const line = L[cur];
            const prevTxt = (cur > 0 && (line.t - L[cur - 1].end) <= 3.5) ? L[cur - 1].text : "";
            let nextTxt = "";
            let nextAlpha = 0;
            if (pw.cfg.LyricsShowNext !== false && nextIdx < L.length) {
                const gapAfter = L[nextIdx].t - line.end;
                const distToNext = L[nextIdx].t - pos;
                if (gapAfter <= 2.8 && distToNext <= 3.0) {
                    nextTxt = L[nextIdx].text;
                    nextAlpha = Math.max(0.24, Math.min(0.48, 0.48 * (1 - distToNext / 3.4)));
                }
            }
            return {
                mode: "active",
                prevText: prevTxt,
                text: line.text,
                html: buildKaraokeHtml(line, karaokeOn, pos),
                nextText: nextTxt,
                nextAlpha: nextAlpha,
                approach: 1.0
            };
        }

        const upcoming = (nextIdx < L.length) ? L[nextIdx] : null;
        if (upcoming) {
            const dt = upcoming.t - pos;
            if (dt <= 1.8) {
                const app = Math.max(0.12, Math.min(1.0, 1 - dt / 1.8));
                const prevTxt = (cur >= 0 && (upcoming.t - L[cur].end) <= 3.5) ? L[cur].text : "";
                return {
                    mode: "approach",
                    prevText: prevTxt,
                    text: upcoming.text,
                    html: buildKaraokeHtml(upcoming, karaokeOn, upcoming.t - 1),
                    nextText: "",
                    nextAlpha: 0,
                    approach: app
                };
            }
            return { mode: "instrumental", prevText: "", text: "", html: "", nextText: "", nextAlpha: 0, approach: 0 };
        }
        return { mode: "idle", prevText: "", text: "", html: "", nextText: "", nextAlpha: 0, approach: 0 };
    }
    readonly property string lyricLine: lyricState.text

    // volume: rolagem do mouse sobre o player; mostra um indicador por um instante
    property bool volumeOsd: false
    Timer { id: osdTimer; interval: 2200; onTriggered: if (!volPanel.busy) pw.volumeOsd = false; else restart() }
    function openVolume() {
        volumeOsd = !volumeOsd;
        if (volumeOsd)
            osdTimer.restart();
    }
    function changeVolume(delta) {
        const v = Math.max(0, Math.min(100, Math.round(cfg.MusicVolume + delta)));
        host.wallpaper.setConfig("MusicVolume", v);
        volumeOsd = true;
        osdTimer.restart();
    }
    property int volumeBeforeMute: 60
    function toggleMute() {
        if (cfg.MusicVolume > 0) {
            volumeBeforeMute = cfg.MusicVolume;
            host.wallpaper.setConfig("MusicVolume", 0);
        } else {
            host.wallpaper.setConfig("MusicVolume", volumeBeforeMute || 60);
        }
        volumeOsd = true;
        osdTimer.restart();
    }
    readonly property bool compact: cfg.PlayerStyle === "compacto"
    readonly property int count: host.playlist.count
    readonly property bool hasTrack: music.name !== ""
    readonly property bool isFavorite: {
        const t = host.tracksByUrl[music.url];
        return !!(t && t.favorite);
    }
    readonly property bool empty: count === 0 && music.queue.length === 0 && !hasTrack

    readonly property bool hiddenByFocus: host.focusMode && !!cfg.FocusHidePlayer && !isPomodoro && !host.editMode
    opacity: hiddenByFocus ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    visible: cfg.ShowPlayer && !(cfg.PlayerHideWhenIdle && !music.playing && !host.editMode && cardMode === "music") && opacity > 0.005
    width: compact ? 320 : 380
    height: card.height

    function run(js) {
        if (pw.music.ready)
            engine.runJavaScript(`window.wp && (${js})`);
    }
    readonly property string volumeIcon: cfg.MusicVolume === 0 ? "audio-volume-muted-symbolic"
                                       : (cfg.MusicVolume < 34 ? "audio-volume-low-symbolic"
                                       : (cfg.MusicVolume < 67 ? "audio-volume-medium-symbolic" : "audio-volume-high-symbolic"))
    function fmt(s) {
        if (!(s > 0)) return "0:00";
        s = Math.floor(s);
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }
    function folderLabel() {
        return decodeURIComponent(String(cfg.MusicFolder).replace("file://", "")).replace(/^\/home\/[^/]+/, "~");
    }

    Rectangle {
        id: card
        width: parent.width
        height: (pw.cardMode === "pomodoro" ? pomoCol.implicitHeight
               : (pw.cardMode === "tasks" ? tasksPanel.implicitHeight
               : (pw.cardMode === "stats" ? statsPanel.implicitHeight
               : (pw.cardMode === "lyrics" ? lyricsCol.implicitHeight
               : (pw.cardMode === "queue" ? queueCol.implicitHeight
               : (pw.cardMode === "browse" ? browseCol.implicitHeight
               : content.implicitHeight)))))) + (pw.compact ? 24 : 36)
        Behavior on height { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        radius: pw.t.radius
        color: pw.isPomodoro ? pw.host.pomoCardColor
             : (pw.cardMode === "browse" ? pw.t.glassStrong : pw.t.glass)
        Behavior on color { ColorAnimation { duration: 280; easing.type: Easing.InOutCubic } }
        border.width: 1
        border.color: pw.isPomodoro
            ? Qt.alpha(pw.host.pomoColorLight, pw.host.pomoRunning ? 0.72 : 0.45)
            : pw.t.edge
        Behavior on border.color { ColorAnimation { duration: 280; easing.type: Easing.InOutCubic } }

        // brilho vermelho Pomodoro
        Rectangle {
            anchors.fill: parent
            radius: card.radius
            visible: opacity > 0.005
            opacity: pw.isPomodoro ? (pw.host.pomoRunning ? 0.36 : 0.24) : 0
            Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            gradient: Gradient {
                GradientStop { position: 0.0; color: pw.host.pomoColor }
                GradientStop { position: 0.55; color: Qt.alpha(pw.host.pomoColorDeep, 0.22) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        WheelHandler {
            enabled: !pw.host.editMode && !pw.empty && pw.cardMode === "music"
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => pw.changeVolume(event.angleDelta.y > 0 ? 5 : (event.angleDelta.y < 0 ? -5 : 0))
        }

        // ================= MODO MÚSICA (principal) =================
        ColumnLayout {
            id: content
            readonly property bool isActive: pw.cardMode === "music"
            opacity: isActive ? 1 : 0
            scale: isActive ? 1.0 : 0.965
            visible: opacity > 0.01
            enabled: isActive
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: pw.compact ? 12 : 18
            spacing: pw.compact ? 8 : 12

            // ----- topo do card: playlist clicável + atalhos -----
            RowLayout {
                Layout.fillWidth: true
                visible: !pw.compact && (pw.hasTrack || pw.host.tracksAll.length > 0 || pw.host.playlistNames.length > 0 || pw.host.favoriteCount > 0 || pw.cfg.ShowPomodoro || pw.music.queue.length > 0)
                spacing: 6

                Rectangle {
                    id: listChip
                    visible: pw.host.tracksAll.length > 0 || pw.host.playlistNames.length > 0 || pw.host.favoriteCount > 0
                    Layout.maximumWidth: 224
                    Layout.preferredWidth: Math.min(224, chipRow.implicitWidth + 20)
                    Layout.preferredHeight: 26
                    radius: 13
                    color: chipArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.08)
                    border.width: 1
                    border.color: chipArea.containsMouse ? Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.45) : Qt.rgba(1, 1, 1, 0.08)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    readonly property string listTitle: pw.playlistTitle(pw.host.activeList)
                    readonly property int listCount: pw.playlistCount(pw.host.activeList)
                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 5
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12
                            height: 12
                            source: pw.host.activeList === "__favoritas__"
                                ? Qt.resolvedUrl("../assets/icons/heart-filled.svg")
                                : "media-playlist-play-symbolic"
                            color: pw.host.activeList === "__favoritas__"
                                ? "#F43F5E"
                                : (pw.host.activeList ? pw.musicAccent : pw.t.inkDim)
                            isMask: true
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, listChip.Layout.maximumWidth - 82)
                            text: listChip.listTitle
                            elide: Text.ElideRight
                            color: pw.t.ink
                            font.family: pw.t.font
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "· " + listChip.listCount
                            color: pw.t.inkDim
                            font.family: pw.t.font
                            font.pixelSize: 11
                            font.features: { "tnum": 1 }
                        }
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 10
                            height: 10
                            source: "go-down-symbolic"
                            color: pw.t.inkDim
                            isMask: true
                        }
                    }
                    MouseArea {
                        id: chipArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.openBrowse()
                    }
                    Tip {
                        below: true
                        show: chipArea.containsMouse
                        text: "Playlist: " + listChip.listTitle
                        hint: "Clique para trocar de playlist ou escolher uma música"
                    }
                }

                Item { Layout.fillWidth: true }

                Row {
                    visible: pw.hasTrack || pw.music.queue.length > 0 || pw.cfg.ShowPomodoro
                    spacing: 6

                    // favoritar faixa atual
                    Rectangle {
                        id: favChip
                        visible: pw.hasTrack
                        width: 26
                        height: 26
                        radius: 13
                        activeFocusOnTab: true
                        color: pw.isFavorite
                             ? Qt.rgba(0.96, 0.25, 0.37, favArea.pressed ? 0.30 : (favArea.containsMouse ? 0.24 : 0.16))
                             : (favArea.pressed ? Qt.rgba(1, 1, 1, 0.18) : (favArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)))
                        border.width: (pw.isFavorite || favArea.containsMouse || favChip.activeFocus) ? 1 : 0
                        border.color: favChip.activeFocus
                             ? "#F43F5E"
                             : Qt.rgba(0.96, 0.25, 0.37, pw.isFavorite ? 0.45 : 0.30)
                        scale: favArea.pressed ? 0.90 : (favArea.containsMouse ? 1.07 : 1)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        Keys.onReturnPressed: pw.host.toggleFavorite(pw.music.url)
                        Keys.onSpacePressed: pw.host.toggleFavorite(pw.music.url)
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: 13; height: 13
                            source: pw.isFavorite
                                ? Qt.resolvedUrl("../assets/icons/heart-filled.svg")
                                : Qt.resolvedUrl("../assets/icons/heart-outline.svg")
                            color: pw.isFavorite ? "#F43F5E" : (favArea.containsMouse ? "#FB7185" : pw.t.inkDim)
                            isMask: true
                        }
                        MouseArea {
                            id: favArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !pw.host.editMode
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pw.host.toggleFavorite(pw.music.url)
                        }
                        Tip {
                            below: true
                            show: favArea.containsMouse && !favArea.pressed
                            text: pw.isFavorite ? "Remover dos favoritos" : "Favoritar música"
                            hint: pw.isFavorite ? "Tira da playlist Favoritas" : "Adiciona na playlist Favoritas"
                        }
                    }

                    // letra da música (abre visualização dedicada)
                    Rectangle {
                        id: lChip
                        visible: !!pw.cfg.ShowLyrics && pw.hasTrack
                        width: 26
                        height: 26
                        radius: 13
                        activeFocusOnTab: true
                        color: lChipArea.pressed ? Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.24)
                             : (lChipArea.containsMouse ? Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.14) : Qt.rgba(1, 1, 1, 0.07))
                        border.width: (lChipArea.containsMouse || lChip.activeFocus) ? 1 : 0
                        border.color: lChip.activeFocus ? pw.musicAccent : Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.35)
                        scale: lChipArea.pressed ? 0.94 : (lChipArea.containsMouse ? 1.04 : 1)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        Keys.onReturnPressed: pw.setCardMode("lyrics")
                        Keys.onSpacePressed: pw.setCardMode("lyrics")
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: 13; height: 13
                            source: Qt.resolvedUrl("../assets/icons/lyrics.svg")
                            color: (pw.music.lyrics.length > 0 || lChipArea.containsMouse) ? pw.musicAccent : pw.t.inkDim
                            isMask: true
                        }
                        MouseArea {
                            id: lChipArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !pw.host.editMode
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pw.setCardMode("lyrics")
                        }
                        Tip {
                            below: true
                            show: lChipArea.containsMouse && !lChipArea.pressed
                            text: "Letra da música"
                            hint: pw.music.lyrics.length > 0 ? "Abrir visualização dedicada da letra" : "Abrir para buscar letra oficial"
                        }
                    }

                    // fila (aparece quando há faixas na fila)
                    Rectangle {
                        id: qChip
                        visible: pw.music.queue.length > 0
                        width: qChipRow.implicitWidth + 14
                        height: 26
                        radius: 13
                        color: qChipArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.08)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Row {
                            id: qChipRow
                            anchors.centerIn: parent
                            spacing: 4
                            Kirigami.Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 13; height: 13
                                source: "view-media-playlist"
                                color: pw.musicAccent
                                isMask: true
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(pw.music.queue.length)
                                color: pw.t.ink
                                font.family: pw.t.font
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                            }
                        }
                        MouseArea {
                            id: qChipArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !pw.host.editMode
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pw.setCardMode("queue")
                        }
                        Tip { below: true; show: qChipArea.containsMouse; text: "Fila · " + pw.music.queue.length; hint: "Clique para ver e reordenar" }
                    }

                    // pomodoro
                    Rectangle {
                        id: pChip
                        visible: !!pw.cfg.ShowPomodoro
                        width: pw.host.pomoRunning ? pChipRow.implicitWidth + 16 : 26
                        height: 26
                        radius: 13
                        activeFocusOnTab: true
                        color: pChipArea.pressed ? Qt.alpha(pw.host.pomoColor, 0.28)
                             : (pChipArea.containsMouse ? Qt.alpha(pw.host.pomoColor, 0.16) : Qt.rgba(1, 1, 1, 0.07))
                        border.width: (pw.host.pomoRunning || pChipArea.containsMouse || pChip.activeFocus) ? 1 : 0
                        border.color: pChip.activeFocus ? pw.host.pomoColorLight : Qt.alpha(pw.host.pomoColor, pw.host.pomoRunning ? 0.55 : 0.35)
                        scale: pChipArea.pressed ? 0.94 : (pChipArea.containsMouse ? 1.04 : 1)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        Keys.onReturnPressed: pw.setCardMode("pomodoro")
                        Keys.onSpacePressed: pw.setCardMode("pomodoro")
                        Row {
                            id: pChipRow
                            anchors.centerIn: parent
                            spacing: 5
                            Kirigami.Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 13; height: 13
                                source: Qt.resolvedUrl("../assets/icons/pomodoro.svg")
                                color: (pw.host.pomoRunning || pChipArea.containsMouse) ? pw.host.pomoColorLight : pw.t.inkDim
                                isMask: true
                            }
                            Text {
                                visible: pw.host.pomoRunning
                                anchors.verticalCenter: parent.verticalCenter
                                text: pw.host.pomoFmt(pw.host.pomoSecondsLeft)
                                color: pw.host.pomoColorLight
                                font.family: pw.t.font
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                            }
                        }
                        MouseArea {
                            id: pChipArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !pw.host.editMode
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pw.setCardMode("pomodoro")
                        }
                        Tip {
                            below: true
                            show: pChipArea.containsMouse && !pChipArea.pressed
                            text: pw.host.pomoRunning ? ("Pomodoro · " + pw.host.pomoFmt(pw.host.pomoSecondsLeft)) : "Modo Pomodoro"
                            hint: "Alternar para o timer de foco"
                        }
                    }
                }
            }

            // ----- capa + título -----
            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                Item {
                    id: art
                    Layout.preferredWidth: pw.compact ? 48 : 76
                    Layout.preferredHeight: Layout.preferredWidth
                    readonly property real r: pw.compact ? 10 : 14
                    readonly property string seed: Qt.md5(pw.music.info.title + pw.music.info.artist)
                    readonly property real hue: parseInt(seed.slice(0, 4), 16) / 65535

                    Kirigami.ShadowedRectangle {
                        anchors.fill: parent
                        radius: art.r
                        shadow.size: 14
                        shadow.color: Qt.rgba(0, 0, 0, 0.45)
                        shadow.yOffset: 4
                        color: "transparent"
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: art.r
                        visible: pw.hasTrack
                        gradient: Gradient {
                            GradientStop { position: 0; color: Qt.hsla(art.hue, 0.55, 0.62, 1) }
                            GradientStop { position: 1; color: Qt.hsla((art.hue + 0.12) % 1, 0.5, 0.22, 1) }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: (pw.music.info.title || "?").charAt(0).toUpperCase()
                            color: Qt.rgba(1, 1, 1, 0.9)
                            font.family: pw.t.font
                            font.pixelSize: art.width * 0.44
                            font.weight: Font.Light
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: art.r
                        visible: !pw.hasTrack
                        color: Qt.rgba(0.06, 0.08, 0.13, 1)
                        clip: true
                        Rectangle {
                            anchors.fill: parent
                            radius: art.r
                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop { position: 0; color: Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.20) }
                                GradientStop { position: 0.8; color: "transparent" }
                            }
                        }
                        Item {
                            anchors.centerIn: parent
                            width: parent.width * 0.74
                            height: width
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: "#080b12"
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.16)
                            }
                            Repeater {
                                model: [0.86, 0.72, 0.58]
                                Rectangle {
                                    required property real modelData
                                    anchors.centerIn: parent
                                    width: parent.width * modelData
                                    height: width
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.07)
                                }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width * 0.36
                                height: width
                                radius: width / 2
                                color: Qt.darker(pw.musicAccent, 1.7)
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width * 0.2
                                    height: width
                                    radius: width / 2
                                    color: "#080b12"
                                }
                            }
                        }
                    }
                    Image {
                        id: coverImg
                        anchors.fill: parent
                        source: pw.music.cover
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(256, 256)
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        opacity: pw.music.cover !== "" && status === Image.Ready ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: coverMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                    }
                    Rectangle {
                        id: coverMask
                        anchors.fill: parent
                        radius: art.r
                        visible: false
                        layer.enabled: true
                        layer.smooth: true
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: art.r
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.10)
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 3
                    Text {
                        Layout.fillWidth: true
                        maximumLineCount: 1
                        text: pw.hasTrack ? pw.music.info.title
                            : (pw.count ? "O que vamos ouvir?" : (pw.host.tracksAll.length ? "Esta playlist está vazia" : "Sua biblioteca está vazia"))
                        color: pw.t.ink
                        font.family: pw.t.font
                        font.pixelSize: pw.compact ? 14 : 18
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.2
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: pw.hasTrack
                            ? (pw.music.info.artist || "Artista desconhecido")
                            : (pw.count ? `${pw.count} ${pw.count === 1 ? "faixa" : "faixas"}${pw.host.playlistNames.length ? "" : " na biblioteca"}`
                                        : (pw.host.tracksAll.length ? "Mova músicas para ela em Ajustes → Biblioteca" : `Salve músicas em ${pw.folderLabel()}`))
                        maximumLineCount: 1
                        color: Qt.rgba(0.93, 0.95, 0.98, 0.78)
                        font.family: pw.t.font
                        font.pixelSize: pw.compact ? 12 : 14
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: 3
                        maximumLineCount: 1
                        visible: !pw.compact && (pw.hasTrack || pw.count > 0)
                        text: pw.hasTrack ? ([pw.music.info.album, pw.music.info.year].filter(Boolean).join("  ·  ") || `${pw.music.index + 1} de ${pw.count}`)
                                          : "Toque em play para começar"
                        color: pw.t.inkDim
                        font.family: pw.t.font
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }

                // no modo compacto, os botões ficam na mesma linha
                RowLayout {
                    visible: pw.compact && !pw.empty
                    spacing: 2
                    IconButton { icon: pw.music.playing ? "media-playback-pause" : "media-playback-start"; size: 34; onClicked: pw.music.command("toggle") }
                    IconButton { icon: "media-skip-forward"; size: 30; onClicked: pw.music.command("next") }
                }
            }

            // ----- barras ao vivo em pé sobre a linha do tempo -----
            Item {
                id: stage
                Layout.fillWidth: true
                Layout.preferredHeight: pw.compact ? 28 : (pw.cfg.ShowVisualizer ? 72 : 22)
                visible: !pw.empty
                readonly property int lineZone: pw.compact ? 0 : 20
                readonly property real shownFrac: scrub.dragging ? scrub.frac : pw.liveFrac

                // motor de áudio: mantido fora de "musicView" se precisarmos (aqui fica vivo porque content.visible só esconde visualmente sem destruir)
                WebEngineView {
                    id: engine
                    anchors.fill: parent
                    anchors.bottomMargin: stage.lineZone
                    visible: pw.hasTrack && pw.cardMode === "music"
                    opacity: pw.volumeOsd ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    enabled: false
                    backgroundColor: "transparent"
                    url: Qt.resolvedUrl("audio/audio.html")
                    settings.playbackRequiresUserGesture: false
                    settings.localContentCanAccessFileUrls: true
                    settings.localContentCanAccessRemoteUrls: false
                    settings.javascriptCanAccessClipboard: false
                    settings.showScrollBars: false
                    settings.focusOnNavigationEnabled: false
                    onLoadingChanged: function (info) {
                        if (info.status === WebEngineView.LoadSucceededStatus)
                            pw.host.onEngineReady();
                    }
                    onTitleChanged: {
                        try {
                            const s = JSON.parse(title);
                            const m = pw.music;
                            const nowMs = Date.now();
                            const sentAt = (typeof s.sentAt === "number" && s.sentAt > 0 && Math.abs(nowMs - s.sentAt) < 2000) ? s.sentAt : nowMs;
                            m.audioLatency = (typeof s.latency === "number" && s.latency >= 0 && s.latency <= 0.35) ? s.latency : 0;
                            m.playing = !!s.playing;
                            m.index = s.index ?? -1;
                            m.url = s.url || "";
                            m.name = s.name || "";
                            m.pos = s.pos || 0;
                            m.posStamp = sentAt;
                            m.dur = s.dur || 0;
                            if (typeof s.bass === "number")
                                m.bass = s.bass;
                            if (Array.isArray(s.queue))
                                m.queue = s.queue;
                            if (typeof s.repeatLeft === "number" && s.repeatSetting === pw.cfg.RepeatCount && pw.cfg.RepeatCount > 0 && s.repeatLeft < pw.cfg.RepeatCount)
                                pw.host.wallpaper.setConfig("RepeatCount", s.repeatLeft);
                        } catch (e) {}
                    }
                    onNavigationRequested: function (request) {
                        if (!request.url.toString().startsWith("file://"))
                            request.reject();
                    }
                }

                Item {
                    id: volPanel
                    anchors.fill: parent
                    anchors.bottomMargin: stage.lineZone
                    z: 15
                    opacity: pw.volumeOsd ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    readonly property bool busy: panelHover.hovered || volDrag.pressed
                    HoverHandler { id: panelHover }

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12
                        Rectangle {
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            radius: 15
                            color: muteArea.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                source: pw.volumeIcon
                                color: pw.cfg.MusicVolume === 0 ? pw.musicAccent : pw.t.ink
                                isMask: true
                            }
                            MouseArea {
                                id: muteArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { pw.toggleMute(); osdTimer.restart(); }
                            }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            Rectangle {
                                id: volTrack
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                height: volDrag.pressed || volDrag.containsMouse ? 8 : 6
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.14)
                                Behavior on height { NumberAnimation { duration: 120 } }
                                Rectangle {
                                    width: Math.max(parent.height, parent.width * pw.cfg.MusicVolume / 100)
                                    height: parent.height
                                    radius: parent.radius
                                    color: pw.musicAccent
                                    visible: pw.cfg.MusicVolume > 0
                                }
                            }
                            Rectangle {
                                x: volTrack.width * pw.cfg.MusicVolume / 100 - width / 2
                                anchors.verticalCenter: parent.verticalCenter
                                width: 16
                                height: 16
                                radius: 8
                                color: pw.t.ink
                                border.width: 3
                                border.color: pw.musicAccent
                                scale: volDrag.pressed ? 1.15 : 1
                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                            }
                            MouseArea {
                                id: volDrag
                                anchors.fill: parent
                                anchors.margins: -6
                                hoverEnabled: true
                                preventStealing: true
                                cursorShape: Qt.PointingHandCursor
                                function setAt(x) {
                                    const v = Math.round(Math.max(0, Math.min(1, (x - 6) / volTrack.width)) * 100);
                                    if (v !== pw.cfg.MusicVolume)
                                        pw.host.wallpaper.setConfig("MusicVolume", v);
                                }
                                onPressed: mouse => setAt(mouse.x)
                                onPositionChanged: mouse => { if (pressed) setAt(mouse.x); }
                                onReleased: osdTimer.restart()
                            }
                        }
                        Text {
                            Layout.preferredWidth: 38
                            horizontalAlignment: Text.AlignRight
                            text: pw.cfg.MusicVolume + "%"
                            color: pw.t.ink
                            font.family: pw.t.font
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                        }
                    }
                }

                Row {
                    id: rest
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: stage.lineZone
                    width: parent.width
                    spacing: 3
                    visible: !pw.hasTrack && pw.cfg.ShowVisualizer && !pw.volumeOsd
                    readonly property int bars: Math.max(16, Math.floor((width + 3) / 10))
                    Repeater {
                        model: rest.bars
                        Rectangle {
                            width: (rest.width - 3 * (rest.bars - 1)) / rest.bars
                            height: 2
                            radius: 1
                            color: Qt.rgba(1, 1, 1, 0.14)
                        }
                    }
                }

                Item {
                    id: timeline
                    visible: !pw.compact
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: stage.lineZone
                    readonly property bool hot: scrub.containsMouse || scrub.dragging
                    Rectangle {
                        id: lineTrack
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: 4
                        width: parent.width
                        height: timeline.hot ? 5 : 3
                        radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.12)
                        Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Rectangle {
                            width: Math.max(height, parent.width * stage.shownFrac)
                            height: parent.height
                            radius: parent.radius
                            color: pw.musicAccent
                        }
                    }
                    Rectangle {
                        x: parent.width * stage.shownFrac - width / 2
                        anchors.verticalCenter: lineTrack.verticalCenter
                        width: 14
                        height: 14
                        radius: 7
                        color: pw.t.ink
                        border.width: 3
                        border.color: pw.musicAccent
                        scale: scrub.dragging ? 1.15 : (timeline.hot ? 1 : 0)
                        opacity: timeline.hot && pw.hasTrack ? 1 : 0
                        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                    }
                }

                Rectangle {
                    visible: !pw.compact && scrub.containsMouse && !scrub.dragging && pw.music.dur > 0
                    x: Math.round(scrub.mouseX)
                    y: 4
                    width: 1
                    height: parent.height - stage.lineZone / 2 - 4
                    color: Qt.rgba(1, 1, 1, 0.28)
                }

                Rectangle {
                    id: timeTag
                    readonly property real at: scrub.dragging ? stage.width * scrub.frac : scrub.mouseX
                    visible: opacity > 0
                    opacity: !pw.compact && (scrub.containsMouse || scrub.dragging) && pw.music.dur > 0 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    x: Math.max(-4, Math.min(stage.width - width + 4, at - width / 2))
                    y: -height + 2
                    z: 20
                    width: tagText.implicitWidth + 18
                    height: 24
                    radius: 12
                    color: scrub.dragging ? pw.musicAccent : Qt.rgba(0.03, 0.045, 0.08, 0.96)
                    border.width: scrub.dragging ? 0 : 1
                    border.color: Qt.rgba(1, 1, 1, 0.12)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Text {
                        id: tagText
                        anchors.centerIn: parent
                        text: pw.fmt(pw.music.dur * Math.max(0, Math.min(1, timeTag.at / stage.width)))
                        color: scrub.dragging ? "#0b1220" : pw.t.ink
                        font.family: pw.t.font
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        font.features: { "tnum": 1 }
                    }
                    Rectangle {
                        width: 8
                        height: 8
                        rotation: 45
                        x: Math.max(6, Math.min(parent.width - 14, timeTag.at - timeTag.x - 4))
                        y: parent.height - 5
                        z: -1
                        color: parent.color
                    }
                }

                MouseArea {
                    id: scrub
                    anchors.fill: parent
                    anchors.bottomMargin: -4
                    z: 10
                    enabled: pw.hasTrack && !pw.compact && !pw.host.editMode && !pw.volumeOsd
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    property bool dragging: false
                    property real frac: 0
                    function at(x) { return Math.max(0, Math.min(1, x / width)); }
                    onPressed: mouse => {
                        dragging = true;
                        frac = at(mouse.x);
                        pw.music.command("preview", frac);
                    }
                    onPositionChanged: mouse => {
                        if (!dragging)
                            return;
                        frac = at(mouse.x);
                        pw.music.command("preview", frac);
                    }
                    onReleased: {
                        if (!dragging)
                            return;
                        pw.music.command("seek", frac);
                        pw.livePos = frac * pw.music.dur;
                        pw.music.posStamp = Date.now();
                        pw.music.command("preview", null);
                        dragging = false;
                    }
                    onCanceled: {
                        pw.music.command("preview", null);
                        dragging = false;
                    }
                }
            }

            // ----- playlist vazia -----
            RowLayout {
                Layout.fillWidth: true
                visible: pw.empty
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: pw.host.tracksAll.length ? "Mova músicas para esta playlist em Ajustes → Biblioteca." : "Novas músicas aparecem aqui automaticamente."
                    color: pw.t.inkDim
                    font.family: pw.t.font
                    font.pixelSize: 12
                }
                Rectangle {
                    width: openText.implicitWidth + 26
                    height: 30
                    radius: 15
                    color: openArea.containsMouse ? Qt.lighter(pw.musicAccent, 1.12) : pw.musicAccent
                    Text { id: openText; anchors.centerIn: parent; text: "Abrir pasta"; color: "#0b1220"; font.family: pw.t.font; font.pixelSize: 12; font.weight: Font.DemiBold }
                    MouseArea {
                        id: openArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Qt.openUrlExternally(pw.cfg.MusicFolder)
                    }
                }
            }

            // ----- tempos -----
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                visible: !pw.compact && !pw.empty
                Text {
                    text: pw.fmt(scrub.dragging ? scrub.frac * pw.music.dur : pw.livePos)
                    color: scrub.dragging ? pw.t.ink : pw.t.inkFaint
                    font.family: pw.t.font
                    font.pixelSize: 11
                    font.features: { "tnum": 1 }
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: pw.showRemaining ? "-" + pw.fmt(Math.max(0, pw.music.dur - pw.livePos)) : pw.fmt(pw.music.dur)
                    color: remainArea.containsMouse ? pw.t.inkDim : pw.t.inkFaint
                    font.family: pw.t.font
                    font.pixelSize: 11
                    font.features: { "tnum": 1 }
                    MouseArea {
                        id: remainArea
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.showRemaining = !pw.showRemaining
                    }
                    Tip { show: remainArea.containsMouse; text: pw.showRemaining ? "Mostrar duração total" : "Mostrar quanto falta" }
                }
            }

            // ----- controles -----
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                visible: !pw.compact && !pw.empty
                spacing: 8
                IconButton {
                    icon: "weather-clear-night-symbolic"
                    size: 32
                    active: pw.host.sleepMode !== 0
                    badge: pw.host.sleepMode === 0 ? "" : (pw.host.sleepMode < 0 ? "♪" : String(pw.host.sleepLeft))
                    tooltip: pw.host.sleepMode === 0 ? "Timer de sono"
                           : (pw.host.sleepMode < 0 ? "Pausa no fim desta faixa" : `Pausa em ${pw.host.sleepLeft} min`)
                    hint: pw.host.sleepMode === 0 ? "Clique para pausar a música depois de um tempo" : "Clique para mudar o tempo ou desligar"
                    onClicked: pw.host.cycleSleep()
                }
                IconButton {
                    icon: "media-playlist-shuffle"
                    size: 32
                    active: pw.cfg.Shuffle
                    tooltip: pw.cfg.Shuffle ? "Ordem aleatória ligada" : "Ordem aleatória"
                    hint: pw.cfg.Shuffle ? "Clique para tocar na ordem da lista" : "Clique para embaralhar as faixas"
                    onClicked: pw.host.wallpaper.setConfig("Shuffle", !pw.cfg.Shuffle)
                }
                IconButton { icon: "media-skip-backward"; size: 36; tooltip: "Anterior"; hint: "Volta ao início se já passou de 4 s"; onClicked: pw.music.command("prev") }
                Rectangle {
                    id: playMainBtn
                    width: 52
                    height: 52
                    radius: 26
                    activeFocusOnTab: true
                    color: pw.count
                         ? (playArea.pressed ? Qt.darker(pw.musicAccent, 1.15)
                            : (playArea.containsMouse ? Qt.lighter(pw.musicAccent, 1.10) : pw.musicAccent))
                         : (playArea.containsMouse ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.12))
                    border.width: playMainBtn.activeFocus ? 2 : 0
                    border.color: "#FFFFFF"
                    scale: playArea.pressed ? 0.92 : (playArea.containsMouse ? 1.06 : 1)
                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Keys.onReturnPressed: pw.count ? pw.music.command("toggle") : Qt.openUrlExternally(pw.cfg.MusicFolder)
                    Keys.onSpacePressed: pw.count ? pw.music.command("toggle") : Qt.openUrlExternally(pw.cfg.MusicFolder)
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 24
                        height: 24
                        source: pw.count ? (pw.music.playing ? "media-playback-pause" : "media-playback-start") : "folder-open"
                        color: pw.count ? "#0b1220" : pw.t.ink
                        isMask: true
                    }
                    MouseArea {
                        id: playArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.count ? pw.music.command("toggle") : Qt.openUrlExternally(pw.cfg.MusicFolder)
                    }
                    Tip {
                        show: playArea.containsMouse && !playArea.pressed
                        text: !pw.count ? "Abrir pasta de músicas" : (pw.music.playing ? "Pausar" : "Tocar")
                    }
                }
                IconButton { icon: "media-skip-forward"; size: 36; tooltip: "Próxima"; onClicked: pw.music.command("next") }
                IconButton {
                    readonly property int count: pw.cfg.RepeatCount
                    icon: "media-playlist-repeat"
                    size: 32
                    active: count !== 0
                    badge: count === 0 ? "" : (count < 0 ? "∞" : String(count))
                    tooltip: count === 0 ? "Repetir esta música" : (count < 0 ? "Repetindo sem parar" : `Repete mais ${count} ${count === 1 ? "vez" : "vezes"}`)
                    hint: count < 0 ? "Clique para desligar" : "Cada clique repete mais uma vez"
                    onClicked: {
                        const steps = [0, 1, 2, 3, 5, -1];
                        pw.host.wallpaper.setConfig("RepeatCount", steps[(steps.indexOf(count) + 1) % steps.length]);
                    }
                }
                IconButton {
                    icon: pw.volumeIcon
                    size: 32
                    active: pw.cfg.MusicVolume === 0
                    tooltip: pw.cfg.MusicVolume === 0 ? "Sem som" : `Volume ${pw.cfg.MusicVolume}%`
                    hint: "Clique para ajustar · ou role o mouse sobre o player"
                    onClicked: pw.openVolume()
                }
            }
        }

        // ================= MODO PLAYLISTS E MÚSICAS (browse) =================
        ColumnLayout {
            id: browseCol
            readonly property bool isActive: pw.cardMode === "browse" && !pw.compact
            opacity: isActive ? 1 : 0
            scale: isActive ? 1.0 : 0.965
            visible: opacity > 0.01
            enabled: isActive
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Kirigami.Icon {
                    Layout.preferredWidth: 15
                    Layout.preferredHeight: 15
                    source: "media-playlist-play-symbolic"
                    color: pw.musicAccent
                    isMask: true
                }
                Text {
                    text: "Playlists e músicas"
                    color: pw.t.ink
                    font.family: pw.t.font
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    visible: pw.music.queue.length > 0
                    Layout.preferredWidth: bQueueRow.implicitWidth + 14
                    Layout.preferredHeight: 24
                    radius: 12
                    color: bQueueArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.08)
                    Row {
                        id: bQueueRow
                        anchors.centerIn: parent
                        spacing: 4
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12; height: 12
                            source: "view-media-playlist"
                            color: pw.musicAccent
                            isMask: true
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(pw.music.queue.length)
                            color: pw.t.ink
                            font.family: pw.t.font
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                        }
                    }
                    MouseArea {
                        id: bQueueArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.setCardMode("queue")
                    }
                    Tip { below: true; show: bQueueArea.containsMouse; text: "Fila · " + pw.music.queue.length; hint: "Ver músicas na fila" }
                }
                IconButton {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    icon: "emblem-music-symbolic"
                    size: 28
                    tooltip: "Voltar para o player"
                    onClicked: pw.setCardMode("music")
                }
            }

            // seletor de playlists em pílulas
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: plFlow.implicitHeight
                Flow {
                    id: plFlow
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: {
                            const out = [{ id: "", label: "Todas", count: pw.host.tracksAll.length }];
                            if (pw.host.favoriteCount > 0)
                                out.push({ id: "__favoritas__", label: "Favoritas", count: pw.host.favoriteCount });
                            for (const p of pw.host.playlistInfo)
                                out.push({ id: p.name, label: p.name, count: p.count });
                            return out;
                        }
                        delegate: Rectangle {
                            id: plPill
                            required property var modelData
                            readonly property bool selected: pw.effectiveBrowseList === modelData.id
                            readonly property bool isActive: pw.host.activeList === modelData.id
                            width: Math.min(plFlow.width, plPillRow.implicitWidth + 16)
                            height: 23
                            radius: 12
                            color: selected ? pw.musicAccent : (plPillArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07))
                            border.width: (!selected && isActive) ? 1 : 0
                            border.color: Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.55)
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Row {
                                id: plPillRow
                                anchors.centerIn: parent
                                spacing: 4
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, plFlow.width - 56)
                                    text: plPill.modelData.label
                                    elide: Text.ElideRight
                                    color: plPill.selected ? "#0b1220" : pw.t.ink
                                    font.family: pw.t.font
                                    font.pixelSize: 11
                                    font.weight: plPill.selected ? Font.DemiBold : Font.Medium
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "· " + plPill.modelData.count
                                    color: plPill.selected ? Qt.rgba(0.04, 0.07, 0.12, 0.72) : pw.t.inkDim
                                    font.family: pw.t.font
                                    font.pixelSize: 11
                                    font.features: { "tnum": 1 }
                                }
                            }
                            MouseArea {
                                id: plPillArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    pw.browseList = plPill.modelData.id;
                                    if (!pw.music.playing)
                                        pw.host.selectPlaylist(plPill.modelData.id, true);
                                }
                            }
                        }
                    }
                }
            }

            // resumo da playlist visualizada + botão Tocar playlist
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: `${pw.browseTracks.length} ${pw.browseTracks.length === 1 ? "faixa" : "faixas"} · ${pw.effectiveBrowseList === pw.host.activeList ? "playlist ativa" : "visualizando"}`
                    color: pw.t.inkDim
                    font.family: pw.t.font
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                Rectangle {
                    visible: pw.browseTracks.length > 0
                    Layout.preferredWidth: playPlRow.implicitWidth + 18
                    Layout.preferredHeight: 24
                    radius: 12
                    color: playPlArea.containsMouse ? Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.30) : Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.18)
                    border.width: 1
                    border.color: Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.45)
                    Row {
                        id: playPlRow
                        anchors.centerIn: parent
                        spacing: 4
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 11; height: 11
                            source: "media-playback-start"
                            color: pw.musicAccent
                            isMask: true
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pw.effectiveBrowseList === pw.host.activeList ? "Tocar" : "Tocar playlist"
                            color: pw.t.ink
                            font.family: pw.t.font
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }
                    MouseArea {
                        id: playPlArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            pw.host.playPlaylist(pw.effectiveBrowseList);
                            pw.setCardMode("music");
                        }
                    }
                }
            }

            // lista rolável de faixas
            Text {
                visible: pw.browseTracks.length === 0
                Layout.fillWidth: true
                Layout.topMargin: 6
                Layout.bottomMargin: 6
                wrapMode: Text.WordWrap
                text: pw.host.tracksAll.length
                    ? "Nenhuma faixa nesta playlist ainda."
                    : "Nenhuma música na biblioteca."
                color: pw.t.inkDim
                font.family: pw.t.font
                font.pixelSize: 12
            }

            Item {
                visible: pw.browseTracks.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(126, browseListCol.implicitHeight)

                Flickable {
                    id: browseFlick
                    anchors.fill: parent
                    anchors.rightMargin: browseListCol.implicitHeight > height ? 8 : 0
                    contentHeight: browseListCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: browseListCol
                        width: browseFlick.width
                        spacing: 3
                        Repeater {
                            model: pw.browseTracks
                            delegate: Rectangle {
                                id: bItem
                                required property int index
                                required property var modelData
                                readonly property bool isCur: pw.music.url === modelData.url
                                readonly property string titleText: modelData.title || pw.host.trackInfo(modelData.name || "").title || "Faixa"
                                readonly property string artistText: modelData.artist || pw.host.trackInfo(modelData.name || "").artist || "Artista desconhecido"
                                readonly property string subText: ((pw.effectiveBrowseList === "" || pw.effectiveBrowseList === "__favoritas__") && modelData.list)
                                    ? `${artistText}  ·  ${modelData.list}` : artistText
                                width: browseListCol.width
                                height: 40
                                radius: 10
                                color: isCur
                                    ? Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.15)
                                    : (bHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.03))
                                Behavior on color { ColorAnimation { duration: 100 } }

                                HoverHandler { id: bHover }

                                Rectangle {
                                    visible: bItem.isCur
                                    x: 3
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 3
                                    height: 20
                                    radius: 2
                                    color: pw.musicAccent
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (bItem.isCur)
                                            pw.music.command("toggle");
                                        else
                                            pw.host.playTrack(bItem.modelData.url, pw.effectiveBrowseList);
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 6
                                    spacing: 8

                                    Item {
                                        Layout.preferredWidth: 28
                                        Layout.preferredHeight: 28
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 6
                                            color: Qt.rgba(1, 1, 1, 0.08)
                                        }
                                        Image {
                                            id: thumbImg
                                            anchors.fill: parent
                                            source: bItem.modelData.cover ? pw.host.coverCacheUrl(bItem.modelData.url) : ""
                                            fillMode: Image.PreserveAspectCrop
                                            sourceSize: Qt.size(64, 64)
                                            asynchronous: true
                                            smooth: true
                                            mipmap: true
                                            opacity: source !== "" && status === Image.Ready ? 1 : 0
                                            visible: opacity > 0
                                            layer.enabled: true
                                            layer.effect: MultiEffect {
                                                maskEnabled: true
                                                maskSource: thumbMask
                                                maskThresholdMin: 0.5
                                                maskSpreadAtMin: 1.0
                                            }
                                        }
                                        Rectangle {
                                            id: thumbMask
                                            anchors.fill: parent
                                            radius: 6
                                            visible: false
                                            layer.enabled: true
                                            layer.smooth: true
                                        }
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 6
                                            visible: bItem.isCur || bHover.hovered
                                            color: Qt.rgba(0.03, 0.04, 0.08, 0.62)
                                        }
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            visible: bItem.isCur || bHover.hovered
                                            width: 13; height: 13
                                            source: bItem.isCur
                                                ? (pw.music.playing ? "media-playback-pause" : "media-playback-start")
                                                : "media-playback-start"
                                            color: bItem.isCur ? pw.musicAccent : pw.t.ink
                                            isMask: true
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: thumbImg.status !== Image.Ready && !bItem.isCur && !bHover.hovered
                                            text: bItem.index + 1
                                            color: pw.t.inkFaint
                                            font.family: pw.t.font
                                            font.pixelSize: 11
                                            font.features: { "tnum": 1 }
                                        }
                                    }

                                    Column {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            width: parent.width
                                            text: bItem.titleText
                                            elide: Text.ElideRight
                                            color: bItem.isCur ? pw.musicAccent : pw.t.ink
                                            font.family: pw.t.font
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                        }
                                        Text {
                                            width: parent.width
                                            text: bItem.subText
                                            elide: Text.ElideRight
                                            color: pw.t.inkDim
                                            font.family: pw.t.font
                                            font.pixelSize: 10
                                        }
                                    }

                                    Row {
                                        spacing: 2
                                        IconButton {
                                            visible: pw.effectiveBrowseList !== pw.host.activeList && !bItem.isCur && bHover.hovered
                                            icon: "media-playback-start"
                                            size: 24
                                            tooltip: "Tocar só esta faixa"
                                            hint: "Toca agora sem trocar a playlist ativa"
                                            onClicked: pw.host.playSolo(bItem.modelData.url)
                                        }
                                        IconButton {
                                            visible: bHover.hovered
                                            icon: "media-playlist-append-symbolic"
                                            size: 24
                                            tooltip: "Tocar a seguir"
                                            hint: "Entra no topo da fila"
                                            onClicked: pw.host.enqueueNext(bItem.modelData.url)
                                        }
                                        IconButton {
                                            visible: !!bItem.modelData.favorite || bHover.hovered
                                            icon: bItem.modelData.favorite
                                                ? Qt.resolvedUrl("../assets/icons/heart-filled.svg")
                                                : Qt.resolvedUrl("../assets/icons/heart-outline.svg")
                                            size: 24
                                            active: !!bItem.modelData.favorite
                                            accentColor: "#F43F5E"
                                            tooltip: bItem.modelData.favorite ? "Remover favorito" : "Favoritar"
                                            onClicked: pw.host.toggleFavorite(bItem.modelData.url)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // barra de rolagem discreta
                Rectangle {
                    visible: browseListCol.implicitHeight > browseFlick.height
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 3
                    radius: 2
                    color: Qt.rgba(1, 1, 1, 0.08)
                    Rectangle {
                        width: parent.width
                        radius: 2
                        color: Qt.rgba(1, 1, 1, 0.30)
                        height: Math.max(24, parent.height * (browseFlick.height / Math.max(1, browseListCol.implicitHeight)))
                        y: (parent.height - height) * Math.max(0, Math.min(1, browseFlick.contentY / Math.max(1, browseListCol.implicitHeight - browseFlick.height)))
                    }
                }
            }

            // mini barra do que está tocando agora
            Rectangle {
                visible: pw.hasTrack
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.rgba(1, 1, 1, 0.08)
            }
            RowLayout {
                visible: pw.hasTrack
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                spacing: 8
                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    radius: 14
                    color: pw.musicAccent
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 14; height: 14
                        source: pw.music.playing ? "media-playback-pause" : "media-playback-start"
                        color: "#0b1220"
                        isMask: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.music.command("toggle")
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: miniInfoCol.implicitHeight
                    Column {
                        id: miniInfoCol
                        width: parent.width
                        spacing: 0
                        Text {
                            width: parent.width
                            text: pw.music.info.title || pw.music.name
                            elide: Text.ElideRight
                            color: pw.t.ink
                            font.family: pw.t.font
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Text {
                            width: parent.width
                            visible: (pw.music.info.artist || "") !== ""
                            text: pw.music.info.artist || ""
                            elide: Text.ElideRight
                            color: pw.t.inkDim
                            font.family: pw.t.font
                            font.pixelSize: 10
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.setCardMode("music")
                    }
                }
                IconButton {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    icon: "media-skip-backward"
                    size: 26
                    onClicked: pw.music.command("prev")
                }
                IconButton {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    icon: "media-skip-forward"
                    size: 26
                    onClicked: pw.music.command("next")
                }
            }
        }

        // ================= MODO POMODORO =================
        ColumnLayout {
            id: pomoCol
            readonly property bool isActive: pw.cardMode === "pomodoro" && !pw.compact
            opacity: isActive ? 1 : 0
            scale: isActive ? 1.0 : 0.965
            visible: opacity > 0.01
            enabled: isActive
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                // abas de fase (clique troca; com tempo corrido pede um segundo clique)
                Row {
                    spacing: 3
                    Repeater {
                        model: [{ id: "focus", t: "Foco", tip: "Foco" }, { id: "short", t: "Curta", tip: "Pausa curta" }, { id: "long", t: "Longa", tip: "Pausa longa" }]
                        Rectangle {
                            id: phTab
                            required property var modelData
                            readonly property bool on: pw.host.pomoPhase === modelData.id
                            readonly property bool pending: pw.host.pomoSwitchPending === modelData.id
                            width: phText.implicitWidth + 14
                            height: 22
                            radius: 11
                            color: on ? Qt.rgba(0, 0, 0, 0.30) : (phArea.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent")
                            border.width: pending ? 1 : 0
                            border.color: "#FFFFFF"
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Text {
                                id: phText
                                anchors.centerIn: parent
                                text: phTab.modelData.t
                                color: phTab.on ? "#FFFFFF" : pw.host.pomoSoft
                                font.family: pw.t.font
                                font.pixelSize: 12
                                font.weight: phTab.on ? Font.DemiBold : Font.Medium
                            }
                            MouseArea {
                                id: phArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !pw.host.editMode
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pw.host.pomoSelectPhase(phTab.modelData.id)
                            }
                            Tip {
                                below: true
                                show: phArea.containsMouse && !phArea.pressed
                                text: phTab.modelData.tip
                                hint: phTab.on ? "Etapa atual" : "Trocar para esta etapa"
                            }
                        }
                    }
                }
                // 4 pontinhos de ciclos concluídos
                Row {
                    spacing: 5
                    Layout.leftMargin: 2
                    Repeater {
                        model: pw.host.pomoLongEvery
                        Rectangle {
                            required property int index
                            readonly property bool done: index < (pw.host.pomoPhase === "long" ? pw.host.pomoLongEvery : pw.host.pomoCycleIndex % pw.host.pomoLongEvery)
                            width: 6; height: 6; radius: 3
                            color: done ? "#FFFFFF" : Qt.rgba(1, 0.88, 0.88, 0.28)
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                // indicador compacto quando o Modo Foco está ativo
                Rectangle {
                    visible: pw.host.focusMode
                    opacity: noisePill.open ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                    Layout.preferredWidth: focusTagRow.implicitWidth + 12
                    Layout.preferredHeight: 22
                    radius: 11
                    color: Qt.rgba(0, 0, 0, 0.24)
                    border.width: 1
                    border.color: Qt.rgba(1, 0.85, 0.85, 0.35)
                    Row {
                        id: focusTagRow
                        anchors.centerIn: parent
                        spacing: 4
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 11; height: 11
                            source: pw.cfg.FocusDoNotDisturb !== false
                                ? "notifications-disabled-symbolic"
                                : Qt.resolvedUrl("../assets/icons/focus-target.svg")
                            color: pw.host.pomoSoft
                            isMask: true
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pw.cfg.FocusDoNotDisturb !== false ? "DND" : "Foco"
                            color: "#FFFFFF"
                            font.family: pw.t.font
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                        }
                    }
                    MouseArea {
                        id: focusTagArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }
                    Tip {
                        below: true
                        show: focusTagArea.containsMouse
                        text: pw.cfg.FocusDoNotDisturb !== false ? "Modo Foco e Não Perturbe ativos" : "Modo Foco ativo"
                        hint: "Notificações e distrações visuais reduzidas"
                    }
                }
                // ruído branco: só um ícone; clique liga/desliga, com ele ligado o volume abre ao passar o mouse
                // o slot ocupa só 28 px no layout; o controle aberto cresce para a esquerda por cima do selo DND
                Item {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    z: 5
                Rectangle {
                    id: noisePill
                    readonly property bool on: !!pw.cfg.PomodoroWhiteNoise
                    readonly property int vol: Number(pw.cfg.PomodoroNoiseVolume) || 40
                    readonly property bool open: on && (noiseHover.hovered || noiseDrag.pressed || noiseLinger.running)
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: open ? 96 : 28
                    height: 28
                    radius: 14
                    clip: true
                    color: open ? Qt.rgba(0.30, 0.06, 0.06, 0.96)
                         : (noiseIconArea.containsMouse ? Qt.rgba(1, 0.80, 0.82, 0.14) : (on ? Qt.rgba(1, 0.80, 0.82, 0.12) : "transparent"))
                    border.width: (on || noiseIconArea.containsMouse) ? 1 : 0
                    border.color: Qt.rgba(1, 0.85, 0.85, on ? 0.40 : 0.28)
                    Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 140 } }
                    activeFocusOnTab: true
                    Keys.onReturnPressed: pw.host.togglePomoNoise()
                    Keys.onSpacePressed: pw.host.togglePomoNoise()
                    Keys.onLeftPressed: pw.host.wallpaper.setConfig("PomodoroNoiseVolume", Math.max(5, vol - 5))
                    Keys.onRightPressed: pw.host.wallpaper.setConfig("PomodoroNoiseVolume", Math.min(100, vol + 5))

                    HoverHandler { id: noiseHover }
                    Timer { id: noiseLinger; interval: 700 }
                    Connections {
                        target: noiseHover
                        function onHoveredChanged() { if (!noiseHover.hovered && noisePill.on) noiseLinger.restart(); }
                    }
                    WheelHandler {
                        enabled: noisePill.on && !pw.host.editMode
                        onWheel: event => {
                            const step = event.angleDelta.y > 0 ? 5 : -5;
                            pw.host.wallpaper.setConfig("PomodoroNoiseVolume", Math.max(5, Math.min(100, noisePill.vol + step)));
                        }
                    }

                    // mini-volume (aparece à esquerda do ícone)
                    Item {
                        id: noiseSlider
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: noiseIcon.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        height: 16
                        opacity: noisePill.open ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                        Rectangle {
                            id: noiseTrack
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 3
                            radius: 1.5
                            color: Qt.rgba(1, 0.88, 0.88, 0.22)
                            Rectangle {
                                width: parent.width * noisePill.vol / 100
                                height: parent.height
                                radius: parent.radius
                                color: "#FFFFFF"
                            }
                        }
                        Rectangle {
                            x: noiseTrack.width * noisePill.vol / 100 - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 10; height: 10; radius: 5
                            color: "#FFFFFF"
                            scale: noiseDrag.pressed ? 1.2 : 1
                            Behavior on scale { NumberAnimation { duration: 120 } }
                        }
                        MouseArea {
                            id: noiseDrag
                            anchors.fill: parent
                            anchors.margins: -6
                            preventStealing: true
                            enabled: noisePill.open && !pw.host.editMode
                            cursorShape: Qt.PointingHandCursor
                            function setAt(x) {
                                const v = Math.round(Math.max(5, Math.min(100, (x - 6) / noiseTrack.width * 100)) / 5) * 5;
                                if (v !== noisePill.vol)
                                    pw.host.wallpaper.setConfig("PomodoroNoiseVolume", v);
                            }
                            onPressed: mouse => setAt(mouse.x)
                            onPositionChanged: mouse => { if (pressed) setAt(mouse.x); }
                        }
                    }

                    Kirigami.Icon {
                        id: noiseIcon
                        anchors.right: parent.right
                        anchors.rightMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14; height: 14
                        source: Qt.resolvedUrl("../assets/icons/white-noise.svg")
                        color: noisePill.on ? "#FFFFFF" : (noiseIconArea.containsMouse ? pw.t.ink : pw.host.pomoSoft)
                        opacity: noisePill.on ? 1 : 0.75
                        isMask: true
                    }
                    MouseArea {
                        id: noiseIconArea
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 28
                        hoverEnabled: true
                        enabled: !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.host.togglePomoNoise()
                    }
                    Tip {
                        below: true
                        show: noiseIconArea.containsMouse && !noiseIconArea.pressed
                        text: noisePill.on ? `Ruído branco · ${noisePill.vol}%` : "Ruído branco"
                        hint: noisePill.on ? "Clique para desligar · role para ajustar o volume" : "Clique para ligar · toca só durante o foco"
                    }
                }
                }
                IconButton {
                    icon: "configure-symbolic"
                    size: 28
                    accentColor: pw.host.pomoSoft
                    tooltip: "Ajustes do Pomodoro"
                    hint: "Ritmo, tempos, alertas sonoros e Modo Foco"
                    onClicked: pw.host.openPomodoroSettings()
                }
                IconButton {
                    icon: "emblem-music-symbolic"
                    size: 28
                    accentColor: pw.host.pomoSoft
                    tooltip: "Voltar para a música"
                    hint: "Pausa o foco e restaura o player"
                    onClicked: pw.returnToMusic()
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 8
                text: pw.host.pomoFmt(pw.host.pomoSecondsLeft)
                color: "#FFFFFF"
                font.family: pw.t.font
                font.pixelSize: 56
                font.weight: Font.Light
                font.letterSpacing: -1.4
                font.features: { "tnum": 1 }
            }

            // linha reservada de frase / aviso (evita salto de altura)
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 20
                Text {
                    anchors.fill: parent
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: pw.pomoPhrase
                    color: pw.host.pomoNotice !== "" ? "#FFFFFF" : Qt.rgba(1, 0.92, 0.92, 0.80)
                    font.family: pw.t.font
                    font.pixelSize: 12
                    font.weight: pw.host.pomoNotice !== "" ? Font.Medium : Font.Normal
                    elide: Text.ElideRight
                }
            }

            // barra de progresso
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 4
                radius: 2
                color: Qt.rgba(1, 0.88, 0.88, 0.18)
                Rectangle {
                    width: pw.host.pomoProgress > 0 ? Math.max(height, parent.width * pw.host.pomoProgress) : 0
                    height: parent.height
                    radius: parent.radius
                    color: pw.host.pomoBar
                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 180 } }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 4
                spacing: 14
                IconButton {
                    icon: "view-refresh-symbolic"
                    size: 36
                    accentColor: pw.host.pomoSoft
                    tooltip: "Reiniciar"
                    hint: "Zera o ciclo atual e restaura a área de trabalho"
                    onClicked: pw.host.pomoReset()
                }
                Rectangle {
                    id: pomoPlayBtn
                    Layout.preferredWidth: 56; Layout.preferredHeight: 56
                    radius: 28
                    activeFocusOnTab: true
                    color: pomoPlayArea.pressed ? pw.host.pomoColorDeep
                         : (pomoPlayArea.containsMouse ? pw.host.pomoColorLight : pw.host.pomoColor)
                    border.width: pomoPlayBtn.activeFocus ? 2 : 1
                    border.color: pomoPlayBtn.activeFocus ? "#FFFFFF" : Qt.rgba(1, 0.85, 0.85, pw.host.pomoRunning ? 0.45 : 0.28)
                    scale: pomoPlayArea.pressed ? 0.92 : (pomoPlayArea.containsMouse ? 1.06 : 1)
                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Keys.onReturnPressed: pw.host.pomoToggle()
                    Keys.onSpacePressed: pw.host.pomoToggle()
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 24; height: 24
                        source: pw.host.pomoRunning ? "media-playback-pause" : "media-playback-start"
                        color: "#FFFFFF"
                        isMask: true
                    }
                    MouseArea {
                        id: pomoPlayArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.host.pomoToggle()
                    }
                    Tip {
                        show: pomoPlayArea.containsMouse && !pomoPlayArea.pressed
                        text: pw.host.pomoRunning ? "Pausar foco" : "Iniciar foco"
                        hint: pw.host.pomoRunning ? "Pausa o timer e restaura notificações" : "Ativa o Modo Foco e o Não Perturbe"
                    }
                }
                IconButton {
                    icon: "media-skip-forward"
                    size: 36
                    accentColor: pw.host.pomoSoft
                    tooltip: "Pular etapa"
                    hint: "Avança para a próxima etapa do ciclo"
                    onClicked: pw.host.pomoSkip()
                }
                IconButton {
                    icon: Qt.resolvedUrl("../assets/icons/focus-target.svg")
                    size: 36
                    active: pw.host.focusMode
                    accentColor: pw.host.pomoSoft
                    tooltip: pw.host.focusMode ? "Sair do modo foco" : "Modo foco"
                    hint: "Escurece a tela e silencia notificações"
                    onClicked: pw.host.toggleFocus()
                }
            }

            // rodapé: tarefa atual (abre a lista) e tempo de foco de hoje (abre as estatísticas)
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 26
                spacing: 8
                Rectangle {
                    id: taskChip
                    Layout.fillWidth: true
                    Layout.preferredHeight: 26
                    radius: 13
                    color: taskChipArea.containsMouse ? Qt.rgba(0, 0, 0, 0.30) : Qt.rgba(0, 0, 0, 0.20)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        spacing: 6
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 13; height: 13
                            source: "view-task-symbolic"
                            color: pw.host.pomoSoft
                            isMask: true
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 19
                            text: pw.host.pomoCurrentTask
                                ? `${pw.host.pomoCurrentTask.name}  ${pw.host.pomoCurrentTask.done_count}/${pw.host.pomoCurrentTask.est}`
                                : (pw.host.pomoTasks.length > 0 ? "Tarefas concluídas" : "Adicionar tarefas")
                            color: pw.host.pomoCurrentTask ? "#FFFFFF" : pw.host.pomoSoft
                            font.family: pw.t.font
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: taskChipArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.setCardMode("tasks")
                    }
                }
                Rectangle {
                    Layout.preferredWidth: todayRow.implicitWidth + 20
                    Layout.preferredHeight: 26
                    radius: 13
                    color: statChipArea.containsMouse ? Qt.rgba(0, 0, 0, 0.30) : Qt.rgba(0, 0, 0, 0.20)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Row {
                        id: todayRow
                        anchors.centerIn: parent
                        spacing: 6
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 13; height: 13
                            source: "office-chart-bar-symbolic"
                            color: pw.host.pomoSoft
                            isMask: true
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Hoje " + pw.host.pomoFmtHours(pw.host.pomoStats ? pw.host.pomoStats.today.minutes : 0)
                            color: "#FFFFFF"
                            font.family: pw.t.font
                            font.pixelSize: 12
                            font.features: { "tnum": 1 }
                        }
                    }
                    MouseArea {
                        id: statChipArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.setCardMode("stats")
                    }
                }
            }
        }

        PomoTasksPanel {
            id: tasksPanel
            pw: pw
        }

        PomoStatsPanel {
            id: statsPanel
            pw: pw
        }

        // ================= MODO FILA ("A seguir") =================
        ColumnLayout {
            id: queueCol
            readonly property bool isActive: pw.cardMode === "queue" && !pw.compact
            opacity: isActive ? 1 : 0
            scale: isActive ? 1.0 : 0.965
            visible: opacity > 0.01
            enabled: isActive
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Kirigami.Icon {
                    width: 15; height: 15
                    source: "view-media-playlist"
                    color: pw.musicAccent
                    isMask: true
                }
                Text {
                    text: pw.music.queue.length ? `A seguir (${pw.music.queue.length})` : "Fila"
                    color: pw.t.ink
                    font.family: pw.t.font
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    visible: pw.music.queue.length > 0
                    width: clrTxt.implicitWidth + 18
                    height: 24
                    radius: 12
                    color: clrArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.08)
                    Text { id: clrTxt; anchors.centerIn: parent; text: "Limpar"; color: pw.t.inkDim; font.family: pw.t.font; font.pixelSize: 11; font.weight: Font.Medium }
                    MouseArea { id: clrArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pw.host.clearQueue() }
                }
                IconButton {
                    icon: "emblem-music-symbolic"
                    size: 28
                    tooltip: "Voltar para a música"
                    onClicked: pw.setCardMode("music")
                }
            }

            Text {
                visible: pw.music.queue.length === 0
                Layout.fillWidth: true
                Layout.topMargin: 8
                Layout.bottomMargin: 8
                wrapMode: Text.WordWrap
                text: "Fila vazia. Adicione músicas pelo botão de fila em Ajustes → Biblioteca."
                color: pw.t.inkDim
                font.family: pw.t.font
                font.pixelSize: 12
            }

            Flickable {
                visible: pw.music.queue.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(180, qListCol.implicitHeight)
                contentHeight: qListCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: qListCol
                    width: parent.width
                    spacing: 4
                    Repeater {
                        model: pw.music.queue
                        delegate: Rectangle {
                            id: qItem
                            required property int index
                            required property string modelData
                            readonly property var track: pw.host.tracksByUrl[modelData] || {}
                            readonly property string titleText: track.title || pw.host.trackInfo(track.name || "").title || "Faixa"
                            readonly property string artistText: track.artist || pw.host.trackInfo(track.name || "").artist || ""
                            width: qListCol.width
                            height: 40
                            radius: 10
                            color: qRowArea.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(1, 1, 1, 0.03)

                            MouseArea {
                                id: qRowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { pw.host.playQueueIndex(qItem.index); pw.setCardMode("music"); }
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 6
                                spacing: 8
                                Text {
                                    text: qItem.index + 1
                                    color: pw.t.inkFaint
                                    font.family: pw.t.font
                                    font.pixelSize: 11
                                    font.features: { "tnum": 1 }
                                }
                                Column {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        width: parent.width
                                        text: qItem.titleText
                                        elide: Text.ElideRight
                                        color: pw.t.ink
                                        font.family: pw.t.font
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }
                                    Text {
                                        width: parent.width
                                        visible: qItem.artistText !== ""
                                        text: qItem.artistText
                                        elide: Text.ElideRight
                                        color: pw.t.inkDim
                                        font.family: pw.t.font
                                        font.pixelSize: 10
                                    }
                                }
                                IconButton {
                                    icon: "go-up-symbolic"
                                    size: 24
                                    visible: qItem.index > 0
                                    onClicked: pw.host.moveQueue(qItem.index, qItem.index - 1)
                                }
                                IconButton {
                                    icon: "go-down-symbolic"
                                    size: 24
                                    visible: qItem.index < pw.music.queue.length - 1
                                    onClicked: pw.host.moveQueue(qItem.index, qItem.index + 1)
                                }
                                IconButton {
                                    icon: "window-close-symbolic"
                                    size: 24
                                    onClicked: pw.host.removeQueue(qItem.index)
                                }
                            }
                        }
                    }
                }
            }
        }

        // ================= MODO LETRA DA MÚSICA (dedicado) =================
        ColumnLayout {
            id: lyricsCol
            property bool showSyncBar: false
            readonly property bool isActive: pw.cardMode === "lyrics" && !pw.compact
            opacity: isActive ? 1 : 0
            scale: isActive ? 1.0 : 0.965
            visible: opacity > 0.01
            enabled: isActive
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Kirigami.Icon {
                    Layout.preferredWidth: 15; Layout.preferredHeight: 15
                    source: Qt.resolvedUrl("../assets/icons/lyrics.svg")
                    color: pw.musicAccent
                    isMask: true
                }
                Text {
                    Layout.fillWidth: true
                    text: pw.hasTrack ? (pw.music.info.title || pw.music.name) : "Letra da música"
                    elide: Text.ElideRight
                    color: pw.t.ink
                    font.family: pw.t.font
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    id: syncChip
                    visible: pw.hasTrack && pw.music.lyrics.length > 0
                    readonly property bool hasOffset: Math.abs(pw.host.currentLyricOffset) >= 0.05
                    Layout.preferredWidth: offBadgeTxt.implicitWidth + 14
                    Layout.preferredHeight: 22
                    radius: 11
                    color: lyricsCol.showSyncBar
                         ? Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.22)
                         : (syncChipArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.08))
                    border.width: (lyricsCol.showSyncBar || syncChip.hasOffset) ? 1 : 0
                    border.color: Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, lyricsCol.showSyncBar ? 0.55 : 0.35)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Text {
                        id: offBadgeTxt
                        anchors.centerIn: parent
                        text: syncChip.hasOffset
                            ? ((pw.host.currentLyricOffset > 0 ? "+" : "") + pw.host.currentLyricOffset.toFixed(1) + "s")
                            : "± Sinc"
                        color: (lyricsCol.showSyncBar || syncChip.hasOffset) ? pw.musicAccent : pw.t.inkDim
                        font.family: pw.t.font
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                    }
                    MouseArea {
                        id: syncChipArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: lyricsCol.showSyncBar = !lyricsCol.showSyncBar
                    }
                    Tip {
                        below: true
                        show: syncChipArea.containsMouse
                        text: "Ajustar sincronia"
                        hint: "Calibra avanço/atraso da letra em tempo real"
                    }
                }
                IconButton {
                    icon: "view-refresh-symbolic"
                    size: 26
                    enabled: pw.hasTrack && !pw.host.lyricsBusy && !pw.host.editMode
                    opacity: pw.host.lyricsBusy ? 0.5 : 1
                    tooltip: "Buscar letra oficial"
                    hint: "Busca correspondência exata no LRCLIB"
                    onClicked: pw.host.fetchTrackLyrics()
                }
                IconButton {
                    icon: "emblem-music-symbolic"
                    size: 28
                    tooltip: "Voltar para a música"
                    onClicked: pw.setCardMode("music")
                }
            }

            Rectangle {
                id: lyricsStage
                Layout.fillWidth: true
                Layout.preferredHeight: 168
                radius: 12
                color: Qt.rgba(0, 0, 0, 0.22)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.06)
                clip: true

                readonly property var st: pw.lyricState
                readonly property bool hasLine: pw.music.lyrics.length > 0 && (st.mode === "active" || st.mode === "approach")

                // estado vazio: sem .lrc carregado
                Column {
                    anchors.centerIn: parent
                    width: parent.width - 36
                    spacing: 10
                    visible: pw.music.lyrics.length === 0

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: pw.host.lyricsBusy ? "Buscando letra oficial no LRCLIB…" : "Sem letra sincronizada para esta faixa"
                        color: pw.t.inkDim
                        font.family: pw.t.font
                        font.pixelSize: 13
                        font.weight: Font.Medium
                    }
                    Text {
                        width: parent.width
                        visible: pw.host.lyricsStatus !== ""
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: pw.host.lyricsStatus
                        color: pw.t.inkFaint
                        font.family: pw.t.font
                        font.pixelSize: 11
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: fetchBtnTxt.implicitWidth + 24
                        height: 28
                        radius: 14
                        enabled: pw.hasTrack && !pw.host.lyricsBusy && !pw.host.editMode
                        opacity: enabled ? 1 : 0.45
                        color: fetchBtnArea.pressed ? Qt.darker(pw.musicAccent, 1.15)
                             : (fetchBtnArea.containsMouse ? Qt.lighter(pw.musicAccent, 1.1) : pw.musicAccent)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Text {
                            id: fetchBtnTxt
                            anchors.centerIn: parent
                            text: pw.host.lyricsBusy ? "Buscando…" : "Buscar letra oficial"
                            color: "#0b1220"
                            font.family: pw.t.font
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: fetchBtnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: parent.enabled
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pw.host.fetchTrackLyrics()
                        }
                    }
                }

                // versos sincronizados palavra por palavra
                Column {
                    anchors.centerIn: parent
                    width: parent.width - 28
                    spacing: 10
                    visible: pw.music.lyrics.length > 0 && opacity > 0.01
                    opacity: lyricsStage.hasLine
                           ? (lyricsStage.st.mode === "active" ? 1.0 : (0.16 + 0.58 * lyricsStage.st.approach))
                           : 0
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    transform: Translate {
                        y: lyricsStage.st.mode === "approach" ? (1.0 - lyricsStage.st.approach) * 8 : 0
                        Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    }

                    Text {
                        width: parent.width
                        visible: !!pw.cfg.LyricsShowNext && lyricsStage.st.prevText !== ""
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: lyricsStage.st.prevText
                        color: Qt.rgba(0.93, 0.95, 0.98, 0.34)
                        font.family: pw.t.font
                        font.pixelSize: 12
                    }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        textFormat: Text.RichText
                        text: lyricsStage.st.html
                        lineHeight: 1.24
                        font.family: pw.t.font
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }

                    Text {
                        width: parent.width
                        visible: !!pw.cfg.LyricsShowNext && lyricsStage.st.nextText !== ""
                        opacity: lyricsStage.st.nextAlpha > 0 ? Math.min(1, lyricsStage.st.nextAlpha * 1.4) : 0
                        Behavior on opacity { NumberAnimation { duration: 180 } }
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: lyricsStage.st.nextText
                        color: Qt.rgba(0.93, 0.95, 0.98, 0.50)
                        font.family: pw.t.font
                        font.pixelSize: 13
                    }
                }

                // indicador discreto durante pausas instrumentais
                Row {
                    id: lyricsInstIndicator
                    anchors.centerIn: parent
                    spacing: 7
                    visible: pw.music.lyrics.length > 0 && opacity > 0.01
                    opacity: lyricsStage.st.mode === "instrumental" ? 0.78 : 0
                    Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.InOutCubic } }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "♪"
                        color: pw.musicAccent
                        font.family: pw.t.font
                        font.pixelSize: 15
                    }
                    Repeater {
                        model: 3
                        Rectangle {
                            id: lDot
                            required property int index
                            anchors.verticalCenter: parent.verticalCenter
                            width: 5; height: 5; radius: 2.5
                            color: pw.t.inkDim
                            opacity: 0.35
                            SequentialAnimation on opacity {
                                running: lyricsInstIndicator.visible && pw.music.playing
                                loops: Animation.Infinite
                                PauseAnimation { duration: lDot.index * 220 }
                                NumberAnimation { to: 0.95; duration: 480; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 0.30; duration: 480; easing.type: Easing.InOutSine }
                                PauseAnimation { duration: (2 - lDot.index) * 220 }
                            }
                        }
                    }
                }

                // estado ocioso ao fim da letra
                Text {
                    anchors.centerIn: parent
                    visible: pw.music.lyrics.length > 0 && lyricsStage.st.mode === "idle"
                    text: "♪"
                    color: pw.t.inkDim
                    opacity: 0.38
                    font.family: pw.t.font
                    font.pixelSize: 20
                }
            }

            // barra rápida de calibragem de sincronia em tempo real
            RowLayout {
                id: syncBar
                Layout.fillWidth: true
                visible: lyricsCol.showSyncBar && pw.hasTrack
                spacing: 6
                Repeater {
                    model: [
                        { label: "−0,5s", delta: -0.5, reset: false },
                        { label: "−0,1s", delta: -0.1, reset: false },
                        { label: "Zerar", delta: 0.0, reset: true },
                        { label: "+0,1s", delta: 0.1, reset: false },
                        { label: "+0,5s", delta: 0.5, reset: false }
                    ]
                    delegate: Rectangle {
                        id: syncBtn
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        radius: 12
                        color: syncBtnArea.pressed ? Qt.rgba(pw.musicAccent.r, pw.musicAccent.g, pw.musicAccent.b, 0.24)
                             : (syncBtnArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07))
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Text {
                            anchors.centerIn: parent
                            text: syncBtn.modelData.label
                            color: syncBtn.modelData.reset && Math.abs(pw.host.currentLyricOffset) < 0.05 ? pw.musicAccent : pw.t.ink
                            font.family: pw.t.font
                            font.pixelSize: 10
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                        }
                        MouseArea {
                            id: syncBtnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !pw.host.editMode
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (syncBtn.modelData.reset)
                                    pw.host.resetLyricOffset();
                                else
                                    pw.host.adjustLyricOffset(syncBtn.modelData.delta);
                            }
                        }
                    }
                }
            }

            // barra de progresso fina
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 3
                radius: 1.5
                color: Qt.rgba(1, 1, 1, 0.12)
                Rectangle {
                    width: parent.width * pw.liveFrac
                    height: parent.height
                    radius: parent.radius
                    color: pw.musicAccent
                }
            }

            // mini barra de reprodução
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    radius: 14
                    color: pw.musicAccent
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 14; height: 14
                        source: pw.music.playing ? "media-playback-pause" : "media-playback-start"
                        color: "#0b1220"
                        isMask: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pw.music.command("toggle")
                    }
                }
                Text {
                    text: pw.fmt(pw.livePos) + " / " + pw.fmt(pw.music.dur)
                    color: pw.t.inkDim
                    font.family: pw.t.font
                    font.pixelSize: 11
                    font.features: { "tnum": 1 }
                }
                Item { Layout.fillWidth: true }
                IconButton {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    icon: "media-skip-backward"
                    size: 26
                    onClicked: pw.music.command("prev")
                }
                IconButton {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    icon: "media-skip-forward"
                    size: 26
                    onClicked: pw.music.command("next")
                }
            }
        }
    }

    // camada única de dica flutuante acima de todo o card (evita sobreposição com título/capa)
    property var activeTipAnchor: null
    property string activeTipText: ""
    property string activeTipHint: ""
    property bool activeTipBelow: false

    function showTip(anchor, text, hint, below) {
        activeTipAnchor = anchor;
        activeTipText = text || "";
        activeTipHint = hint || "";
        activeTipBelow = !!below;
    }
    function hideTip(anchor) {
        if (!anchor || activeTipAnchor === anchor) {
            activeTipAnchor = null;
            activeTipText = "";
            activeTipHint = "";
        }
    }
    function clearTip() {
        activeTipAnchor = null;
        activeTipText = "";
        activeTipHint = "";
    }

    TextMetrics {
        id: fTipTitleMetrics
        font.family: pw.t.font
        font.pixelSize: 12
        font.weight: Font.Medium
        text: pw.activeTipText
    }
    TextMetrics {
        id: fTipHintMetrics
        font.family: pw.t.font
        font.pixelSize: 11
        text: pw.activeTipHint
    }

    Rectangle {
        id: floatingTip
        readonly property bool shown: !!pw.activeTipAnchor && pw.activeTipText !== "" && !pw.host.editMode
        readonly property point anchorPos: pw.activeTipAnchor ? pw.activeTipAnchor.mapToItem(pw, 0, 0) : Qt.point(0, 0)
        readonly property real anchorW: pw.activeTipAnchor ? pw.activeTipAnchor.width : 0
        readonly property real anchorH: pw.activeTipAnchor ? pw.activeTipAnchor.height : 0
        z: 2000
        x: {
            const want = anchorPos.x + (anchorW - width) / 2;
            return Math.max(-6, Math.min(want, pw.width - width + 6));
        }
        y: pw.activeTipBelow
            ? (anchorPos.y + anchorH + 8 + (shown ? 0 : -4))
            : (anchorPos.y - height - 8 + (shown ? 0 : 4))
        Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        opacity: shown ? 1 : 0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 130 } }
        width: Math.min(250, Math.max(fTipTitleMetrics.advanceWidth, pw.activeTipHint !== "" ? fTipHintMetrics.advanceWidth : 0) + 26)
        height: fTipCol.implicitHeight + 14
        radius: 10
        color: Qt.rgba(0.03, 0.045, 0.08, 0.97)
        border.width: 1
        border.color: pw.isPomodoro ? Qt.alpha(pw.host.pomoColor, 0.35) : Qt.rgba(1, 1, 1, 0.14)
        Column {
            id: fTipCol
            anchors.centerIn: parent
            width: parent.width - 22
            spacing: 2
            Text {
                id: fTipTitle
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: pw.activeTipText
                color: pw.t.ink
                font.family: pw.t.font
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            Text {
                id: fTipHint
                width: parent.width
                visible: pw.activeTipHint !== ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: pw.activeTipHint
                color: pw.t.inkDim
                font.family: pw.t.font
                font.pixelSize: 11
            }
        }
    }

    // dica flutuante: delega para a camada global acima do cartão
    component Tip: Item {
        id: tip
        property string text: ""
        property string hint: ""
        property bool show: false
        property bool below: false
        property bool armed: false
        visible: false
        onShowChanged: {
            if (show && !pw.host.editMode)
                delay.restart();
            else {
                delay.stop();
                armed = false;
                pw.hideTip(parent);
            }
        }
        onTextChanged: if (armed) pw.showTip(parent, tip.text, tip.hint, tip.below)
        onHintChanged: if (armed) pw.showTip(parent, tip.text, tip.hint, tip.below)
        Component.onDestruction: pw.hideTip(parent)
        Timer {
            id: delay
            interval: 420
            onTriggered: {
                if (tip.show && !pw.host.editMode && tip.parent) {
                    tip.armed = true;
                    pw.showTip(tip.parent, tip.text, tip.hint, tip.below);
                }
            }
        }
    }

    component IconButton: Rectangle {
        id: ib
        property var icon: ""
        property int size: 32
        property bool active: false
        property color accentColor: pw.musicAccent
        property string tooltip: ""
        property string hint: ""
        property string badge: ""
        signal clicked
        width: size
        height: size
        radius: size / 2
        activeFocusOnTab: true
        color: ma.pressed
             ? Qt.rgba(ib.accentColor.r, ib.accentColor.g, ib.accentColor.b, 0.24)
             : (ma.containsMouse
                ? Qt.rgba(ib.accentColor.r, ib.accentColor.g, ib.accentColor.b, 0.14)
                : (ib.active ? Qt.rgba(ib.accentColor.r, ib.accentColor.g, ib.accentColor.b, 0.12) : "transparent"))
        border.width: ib.activeFocus ? 1.5 : ((ib.active || ma.containsMouse) ? 1 : 0)
        border.color: ib.activeFocus
            ? ib.accentColor
            : Qt.rgba(ib.accentColor.r, ib.accentColor.g, ib.accentColor.b, ib.active ? 0.45 : 0.28)
        scale: ma.pressed ? 0.91 : (ma.containsMouse ? 1.06 : 1.0)
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on border.color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Keys.onReturnPressed: ib.clicked()
        Keys.onSpacePressed: ib.clicked()
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.round(ib.size * 0.52)
            height: width
            source: ib.icon
            color: ib.active ? ib.accentColor : (ma.containsMouse ? pw.t.ink : pw.t.inkDim)
            isMask: true
        }
        Rectangle {
            id: bdg
            property string shownBadge: ""
            visible: opacity > 0.01
            opacity: ib.badge !== "" ? 1 : 0
            scale: ib.badge !== "" ? 1.0 : 0.25
            transform: Scale {
                id: bdgPop
                origin.x: bdg.width / 2
                origin.y: bdg.height / 2
                xScale: 1
                yScale: 1
            }
            Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: ib.badge !== "" ? Easing.OutBack : Easing.InBack } }
            x: parent.width * 0.5 + 1
            y: parent.height * 0.5 - height - 1
            width: bdg.shownBadge === "∞" ? 24 : Math.max(height, bdgText.implicitWidth + 10)
            height: 18
            radius: height / 2
            color: ib.accentColor
            border.width: 2
            border.color: Qt.rgba(0.04, 0.06, 0.10, 1)
            Shape {
                visible: bdg.shownBadge === "∞"
                anchors.centerIn: parent
                width: 13
                height: 7
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "#0b1220"
                    strokeWidth: 1.7
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: "M 6.5 3.5 C 5 1, 1 0.6, 1 3.5 C 1 6.4, 5 6, 6.5 3.5 C 8 1, 12 0.6, 12 3.5 C 12 6.4, 8 6, 6.5 3.5 Z" }
                }
            }
            Text {
                id: bdgText
                visible: bdg.shownBadge !== "∞"
                anchors.fill: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: bdg.shownBadge
                color: "#0b1220"
                font.family: pw.t.font
                font.pixelSize: 11
                font.weight: Font.Bold
                font.features: { "tnum": 1 }
            }
            SequentialAnimation {
                id: pop
                ParallelAnimation {
                    NumberAnimation { target: bdgPop; property: "xScale"; to: 1.32; duration: 110; easing.type: Easing.OutCubic }
                    NumberAnimation { target: bdgPop; property: "yScale"; to: 1.32; duration: 110; easing.type: Easing.OutCubic }
                }
                ParallelAnimation {
                    NumberAnimation { target: bdgPop; property: "xScale"; to: 1.0; duration: 180; easing.type: Easing.OutBack }
                    NumberAnimation { target: bdgPop; property: "yScale"; to: 1.0; duration: 180; easing.type: Easing.OutBack }
                }
            }
        }
        onBadgeChanged: {
            if (badge !== "") {
                bdg.shownBadge = badge;
                pop.restart();
            }
        }
        Tip { show: ma.containsMouse && !ma.pressed; text: ib.tooltip; hint: ib.hint }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            enabled: !pw.host.editMode
            cursorShape: Qt.PointingHandCursor
            onClicked: ib.clicked()
        }
    }
}
