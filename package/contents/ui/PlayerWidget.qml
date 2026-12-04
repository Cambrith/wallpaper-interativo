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

    readonly property var cfg: host.cfg
    readonly property var t: host.theme
    readonly property var music: host.music
    // modo interno do card: "music", "pomodoro", "queue"
    property string cardMode: "music"
    onCompactChanged: if (compact) cardMode = "music"

    // cor do player: tirada da capa quando a opção está ligada (muda com transição suave)
    property color accent: host.playerAccent
    Behavior on accent { ColorAnimation { duration: 600; easing.type: Easing.InOutQuad } }

    // letra sincronizada: linha atual pela posição "ao vivo"
    readonly property bool showLyrics: cfg.ShowLyrics && music.lyrics.length > 0 && !compact
    property real livePos: 0
    readonly property real liveFrac: music.dur > 0 ? Math.max(0, Math.min(1, livePos / music.dur)) : 0
    property bool showRemaining: false
    Connections {
        target: pw.music
        function onPosChanged() { pw.livePos = pw.music.pos; }
        function onUrlChanged() { pw.livePos = 0; }
    }
    Timer {
        interval: 200
        repeat: true
        running: pw.music.playing && pw.visible && pw.host.wallpaper.desktopVisible
        onTriggered: pw.livePos = pw.music.pos + (Date.now() - pw.music.posStamp) / 1000
    }
    readonly property int lyricIndex: {
        const L = music.lyrics;
        const pos = livePos + pw.host.currentLyricOffset;
        let i = -1;
        for (let k = 0; k < L.length && L[k].t <= pos + 0.15; k++)
            i = k;
        return i;
    }
    readonly property string lyricLine: lyricIndex >= 0 ? music.lyrics[lyricIndex].text : ""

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

    readonly property bool hiddenByFocus: host.focusMode && !!cfg.FocusHidePlayer && cardMode !== "pomodoro" && !host.editMode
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
               : (pw.cardMode === "queue" ? queueCol.implicitHeight
               : content.implicitHeight)) + (pw.compact ? 24 : 36)
        Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        radius: pw.t.radius
        color: pw.t.glass
        border.width: 1
        border.color: pw.t.edge

        WheelHandler {
            enabled: !pw.host.editMode && !pw.empty && pw.cardMode === "music"
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => pw.changeVolume(event.angleDelta.y > 0 ? 5 : (event.angleDelta.y < 0 ? -5 : 0))
        }

        // ================= MODO MÚSICA (principal) =================
        ColumnLayout {
            id: content
            visible: pw.cardMode === "music"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: pw.compact ? 12 : 18
            spacing: pw.compact ? 8 : 12

            // ----- capa + título + chips -----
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
                                GradientStop { position: 0; color: Qt.rgba(pw.accent.r, pw.accent.g, pw.accent.b, 0.20) }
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
                                color: Qt.darker(pw.accent, 1.7)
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
                        sourceSize: Qt.size(160, 160)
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

                // cantinho superior direito: favoritar / fila / pomodoro + playlist
                ColumnLayout {
                    visible: !pw.compact && (pw.hasTrack || pw.host.playlistNames.length > 0 || pw.host.favoriteCount > 0 || pw.cfg.ShowPomodoro || pw.music.queue.length > 0)
                    Layout.alignment: Qt.AlignTop | Qt.AlignRight
                    spacing: 6

                    Row {
                        Layout.alignment: Qt.AlignRight
                        spacing: 6

                        // favoritar faixa atual
                        Rectangle {
                            visible: pw.hasTrack
                            width: 26
                            height: 26
                            radius: 13
                            color: favArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 13; height: 13
                                source: "emblem-favorite-symbolic"
                                color: pw.isFavorite ? pw.accent : pw.t.inkDim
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
                                show: favArea.containsMouse
                                text: pw.isFavorite ? "Remover dos favoritos" : "Favoritar música"
                                hint: pw.isFavorite ? "Tira da playlist Favoritas" : "Adiciona na playlist Favoritas"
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
                                    color: pw.accent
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
                                onClicked: pw.cardMode = "queue"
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
                            color: pChipArea.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                            border.width: pw.host.pomoRunning ? 1 : 0
                            border.color: Qt.rgba(pw.accent.r, pw.accent.g, pw.accent.b, 0.45)
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Row {
                                id: pChipRow
                                anchors.centerIn: parent
                                spacing: 5
                                Kirigami.Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 13; height: 13
                                    source: "chronometer-symbolic"
                                    color: pw.host.pomoRunning ? pw.accent : pw.t.inkDim
                                    isMask: true
                                }
                                Text {
                                    visible: pw.host.pomoRunning
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: pw.host.pomoFmt(pw.host.pomoSecondsLeft)
                                    color: pw.accent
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
                                onClicked: pw.cardMode = "pomodoro"
                            }
                            Tip {
                                below: true
                                show: pChipArea.containsMouse
                                text: pw.host.pomoRunning ? ("Pomodoro · " + pw.host.pomoFmt(pw.host.pomoSecondsLeft)) : "Pomodoro"
                                hint: "Alternar para o timer de foco"
                            }
                        }
                    }

                    // playlist atual
                    Rectangle {
                        id: listChip
                        visible: pw.host.playlistNames.length > 0 || pw.host.favoriteCount > 0
                        Layout.alignment: Qt.AlignRight
                        Layout.maximumWidth: 108
                        Layout.preferredWidth: chipRow.implicitWidth + 18
                        implicitHeight: 24
                        radius: 12
                        color: chipArea.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.07)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        readonly property string listTitle: pw.host.activeList === "__favoritas__" ? "Favoritas" : (pw.host.activeList || "Todas")
                        Row {
                            id: chipRow
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, listChip.width - 18)
                            spacing: 5
                            Kirigami.Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 12
                                height: 12
                                source: pw.host.activeList === "__favoritas__" ? "emblem-favorite-symbolic" : "media-playlist-play-symbolic"
                                color: pw.host.activeList ? pw.accent : pw.t.inkDim
                                isMask: true
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, listChip.Layout.maximumWidth - 44)
                                text: listChip.listTitle
                                elide: Text.ElideRight
                                color: pw.t.ink
                                font.family: pw.t.font
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                        MouseArea {
                            id: chipArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !pw.host.editMode
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pw.host.nextPlaylist()
                        }
                        Tip {
                            below: true
                            show: chipArea.containsMouse
                            text: "Playlist: " + listChip.listTitle
                            hint: "Clique para ir para a próxima"
                        }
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
                    opacity: pw.volumeOsd ? 0 : (pw.showLyrics && pw.lyricLine !== "" ? 0.28 : 1)
                    Behavior on opacity { NumberAnimation { duration: 300 } }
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
                            m.playing = !!s.playing;
                            m.index = s.index ?? -1;
                            m.url = s.url || "";
                            m.name = s.name || "";
                            m.pos = s.pos || 0;
                            m.dur = s.dur || 0;
                            if (typeof s.bass === "number")
                                m.bass = s.bass;
                            if (Array.isArray(s.queue))
                                m.queue = s.queue;
                        } catch (e) {}
                    }
                    onNavigationRequested: function (request) {
                        if (!request.url.toString().startsWith("file://"))
                            request.reject();
                    }
                }

                Item {
                    id: lyricBox
                    anchors.fill: parent
                    anchors.bottomMargin: stage.lineZone
                    visible: pw.showLyrics && pw.hasTrack && !pw.volumeOsd
                    property string shown: pw.lyricLine
                    onShownChanged: lyricSwap.restart()
                    Text {
                        id: lyricText
                        anchors.fill: parent
                        anchors.leftMargin: 4
                        anchors.rightMargin: 4
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: ""
                        color: pw.t.ink
                        style: Text.Outline
                        styleColor: Qt.rgba(0.02, 0.03, 0.06, 0.55)
                        font.family: pw.t.font
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    SequentialAnimation {
                        id: lyricSwap
                        NumberAnimation { target: lyricText; property: "opacity"; to: 0; duration: 140 }
                        ScriptAction { script: lyricText.text = lyricBox.shown }
                        NumberAnimation { target: lyricText; property: "opacity"; to: 1; duration: 220 }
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
                                color: pw.cfg.MusicVolume === 0 ? pw.accent : pw.t.ink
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
                                    color: pw.accent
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
                                border.color: pw.accent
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
                            color: pw.accent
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
                        border.color: pw.accent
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
                    color: scrub.dragging ? pw.accent : Qt.rgba(0.03, 0.045, 0.08, 0.96)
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
                    color: openArea.containsMouse ? Qt.lighter(pw.accent, 1.12) : pw.accent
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
                    width: 52
                    height: 52
                    radius: 26
                    color: pw.count ? pw.accent : Qt.rgba(1, 1, 1, 0.12)
                    scale: playArea.pressed ? 0.92 : (playArea.containsMouse ? 1.06 : 1)
                    Behavior on scale { NumberAnimation { duration: 120 } }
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

        // ================= MODO POMODORO =================
        ColumnLayout {
            id: pomoCol
            visible: pw.cardMode === "pomodoro" && !pw.compact
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Kirigami.Icon {
                    width: 15; height: 15
                    source: "chronometer-symbolic"
                    color: pw.accent
                    isMask: true
                }
                Text {
                    text: pw.host.pomoPhase === "focus" ? "Pomodoro · Foco"
                        : (pw.host.pomoPhase === "long" ? "Pausa longa" : "Pausa curta")
                    color: pw.t.ink
                    font.family: pw.t.font
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                // 4 pontinhos de ciclos concluídos
                Row {
                    spacing: 5
                    Layout.leftMargin: 4
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            readonly property bool done: index < (pw.host.pomoCompleted % 4 === 0 && pw.host.pomoCompleted > 0 && pw.host.pomoPhase === "long" ? 4 : pw.host.pomoCompleted % 4)
                            width: 6; height: 6; radius: 3
                            color: done ? pw.accent : Qt.rgba(1, 1, 1, 0.18)
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                IconButton {
                    icon: "emblem-music-symbolic"
                    size: 28
                    tooltip: "Voltar para a música"
                    onClicked: pw.cardMode = "music"
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 2
                text: pw.host.pomoFmt(pw.host.pomoSecondsLeft)
                color: pw.t.ink
                font.family: pw.t.font
                font.pixelSize: 44
                font.weight: Font.Light
                font.letterSpacing: -1.0
                font.features: { "tnum": 1 }
            }

            // barra de progresso
            Rectangle {
                Layout.fillWidth: true
                height: 3
                radius: 1.5
                color: Qt.rgba(1, 1, 1, 0.12)
                Rectangle {
                    readonly property real frac: pw.host.pomoTotalSeconds > 0
                        ? Math.max(0, Math.min(1, 1 - pw.host.pomoSecondsLeft / pw.host.pomoTotalSeconds)) : 0
                    width: Math.max(height, parent.width * frac)
                    height: parent.height
                    radius: parent.radius
                    color: pw.accent
                }
            }

            Text {
                Layout.fillWidth: true
                visible: pw.host.pomoNotice !== ""
                horizontalAlignment: Text.AlignHCenter
                text: pw.host.pomoNotice
                color: pw.accent
                font.family: pw.t.font
                font.pixelSize: 12
                elide: Text.ElideRight
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 12
                IconButton {
                    icon: "view-refresh-symbolic"
                    size: 34
                    tooltip: "Reiniciar"
                    onClicked: pw.host.pomoReset()
                }
                Rectangle {
                    width: 52; height: 52; radius: 26
                    color: pw.accent
                    scale: pomoPlayArea.pressed ? 0.92 : (pomoPlayArea.containsMouse ? 1.06 : 1)
                    Behavior on scale { NumberAnimation { duration: 120 } }
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 24; height: 24
                        source: pw.host.pomoRunning ? "media-playback-pause" : "media-playback-start"
                        color: "#0b1220"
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
                    Tip { show: pomoPlayArea.containsMouse && !pomoPlayArea.pressed; text: pw.host.pomoRunning ? "Pausar" : "Iniciar" }
                }
                IconButton {
                    icon: "media-skip-forward"
                    size: 34
                    tooltip: "Pular etapa"
                    onClicked: pw.host.pomoSkip()
                }
                IconButton {
                    icon: "view-private-symbolic"
                    size: 34
                    active: pw.host.focusMode
                    tooltip: pw.host.focusMode ? "Sair do modo foco" : "Modo foco"
                    hint: "Escurece a tela mantendo o timer visível"
                    onClicked: pw.host.toggleFocus()
                }
            }
        }

        // ================= MODO FILA ("A seguir") =================
        ColumnLayout {
            id: queueCol
            visible: pw.cardMode === "queue" && !pw.compact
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
                    color: pw.accent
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
                    onClicked: pw.cardMode = "music"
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
                                onClicked: { pw.host.playQueueIndex(qItem.index); pw.cardMode = "music"; }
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
    }

    // dica flutuante: aparece depois de um instante com o mouse parado, sobe com fade
    component Tip: Rectangle {
        id: tip
        property string text
        property string hint: ""
        property bool show: false
        property bool below: false
        readonly property bool shown: armed && text !== "" && !pw.host.editMode
        property bool armed: false
        onShowChanged: { if (show) delay.restart(); else { delay.stop(); armed = false; } }
        Timer { id: delay; interval: 450; onTriggered: tip.armed = true }

        z: 1000
        x: {
            const want = (parent.width - width) / 2;
            if (!shown)
                return want;
            const p = parent.mapToItem(pw, 0, 0);
            return Math.max(-p.x - 6, Math.min(want, pw.width - p.x - width + 6));
        }
        y: below ? parent.height + 8 + (shown ? 0 : -4) : -height - 8 + (shown ? 0 : 4)
        Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        width: Math.min(240, tipCol.implicitWidth + 22)
        height: tipCol.implicitHeight + 14
        radius: 10
        color: Qt.rgba(0.03, 0.045, 0.08, 0.96)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.10)
        Column {
            id: tipCol
            anchors.centerIn: parent
            width: Math.min(218, Math.max(tipTitle.implicitWidth, tipHint.visible ? tipHint.implicitWidth : 0))
            spacing: 2
            Text {
                id: tipTitle
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: tip.text
                color: pw.t.ink
                font.family: pw.t.font
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            Text {
                id: tipHint
                width: parent.width
                visible: tip.hint !== ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: tip.hint
                color: pw.t.inkDim
                font.family: pw.t.font
                font.pixelSize: 11
            }
        }
    }

    component IconButton: Rectangle {
        id: ib
        property string icon
        property int size: 32
        property bool active: false
        property string tooltip: ""
        property string hint: ""
        property string badge: ""
        signal clicked
        width: size
        height: size
        radius: size / 2
        color: ma.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.round(ib.size * 0.52)
            height: width
            source: ib.icon
            color: ib.active ? pw.accent : (ma.containsMouse ? pw.t.ink : pw.t.inkDim)
            isMask: true
        }
        Rectangle {
            id: bdg
            visible: ib.badge !== ""
            x: parent.width * 0.5 + 1
            y: parent.height * 0.5 - height - 1
            width: ib.badge === "∞" ? 24 : Math.max(height, bdgText.implicitWidth + 10)
            height: 18
            radius: height / 2
            color: pw.accent
            border.width: 2
            border.color: Qt.rgba(0.04, 0.06, 0.10, 1)
            Shape {
                visible: ib.badge === "∞"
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
                visible: ib.badge !== "∞"
                anchors.fill: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: ib.badge
                color: "#0b1220"
                font.family: pw.t.font
                font.pixelSize: 11
                font.weight: Font.Bold
                font.features: { "tnum": 1 }
            }
            SequentialAnimation {
                id: pop
                NumberAnimation { target: bdg; property: "scale"; to: 1.35; duration: 110; easing.type: Easing.OutCubic }
                NumberAnimation { target: bdg; property: "scale"; to: 1.0; duration: 180; easing.type: Easing.OutBack }
            }
        }
        onBadgeChanged: if (badge !== "") pop.restart()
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
