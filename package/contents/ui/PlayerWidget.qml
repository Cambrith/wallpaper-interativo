/*
 * Player de música, posicionável. A interface é QML (clicável e arrastável);
 * uma mini página web (audio/audio.html) toca o áudio e desenha o visualizador real.
 */
import QtQuick
import QtQuick.Layouts
import QtWebEngine
import QtQuick.Effects
import org.kde.kirigami as Kirigami

Movable {
    id: pw

    keyX: "PlayerX"
    keyY: "PlayerY"
    label: "Player"

    readonly property var cfg: host.cfg
    readonly property var t: host.theme
    readonly property var music: host.music
    readonly property bool compact: cfg.PlayerStyle === "compacto"
    readonly property int count: host.playlist.count
    readonly property bool hasTrack: music.name !== ""
    readonly property bool empty: count === 0

    visible: cfg.ShowPlayer && !(cfg.PlayerHideWhenIdle && !music.playing && !host.editMode)
    width: compact ? 320 : 380
    height: card.height

    function run(js) {
        if (pw.music.ready)
            engine.runJavaScript(`window.wp && (${js})`);
    }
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
        height: content.implicitHeight + (pw.compact ? 24 : 36)
        radius: pw.t.radius
        color: pw.t.glass
        border.width: 1
        border.color: pw.t.edge

        ColumnLayout {
            id: content
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: pw.compact ? 12 : 18
            spacing: pw.compact ? 8 : 12

            // ----- capa + título -----
            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                // capa do álbum (do arquivo); sem capa, uma arte gerada a partir do nome da música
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
                    // sem música tocando: um disco de vinil sobre um fundo escuro com brilho suave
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
                                GradientStop { position: 0; color: Qt.rgba(pw.t.accent.r, pw.t.accent.g, pw.t.accent.b, 0.20) }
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
                                color: Qt.darker(pw.t.accent, 1.7)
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
                        // cantos arredondados (a textura fica em cache: custo só quando a capa muda)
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
                    // contorno fino para a capa não "vazar" no fundo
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

                // playlist atual: clique para ir para a próxima (só aparece se houver subpastas)
                Rectangle {
                    id: listChip
                    visible: !pw.compact && pw.host.playlistNames.length > 0
                    Layout.alignment: Qt.AlignTop
                    Layout.maximumWidth: 120
                    Layout.preferredWidth: chipRow.implicitWidth + 20
                    implicitHeight: 26
                    radius: 13
                    color: chipArea.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.07)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, listChip.width - 20)
                        spacing: 6
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 13
                            height: 13
                            source: "media-playlist-play-symbolic"
                            color: pw.host.activeList ? pw.t.accent : pw.t.inkDim
                            isMask: true
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, listChip.Layout.maximumWidth - 52)
                            text: pw.host.activeList || "Todas"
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
                }

                // no modo compacto, os botões ficam na mesma linha
                RowLayout {
                    visible: pw.compact && !pw.empty
                    spacing: 2
                    IconButton { icon: pw.music.playing ? "media-playback-pause" : "media-playback-start"; size: 34; onClicked: pw.music.command("toggle") }
                    IconButton { icon: "media-skip-forward"; size: 30; onClicked: pw.music.command("next") }
                }
            }

            // ----- visualizador (página web transparente, só desenha) -----
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: pw.compact ? 28 : 56
                visible: pw.cfg.ShowVisualizer && !pw.empty

                WebEngineView {
                    id: engine
                    anchors.fill: parent
                    // só entra na cena enquanto toca (parado, não custa nada para desenhar;
                    // o áudio continua funcionando mesmo com a página escondida)
                    visible: pw.music.playing
                    enabled: false // não pega mouse nem foco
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
                    // a página publica o estado no título (JSON)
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
                        } catch (e) {}
                    }
                    onNavigationRequested: function (request) {
                        if (!request.url.toString().startsWith("file://"))
                            request.reject();
                    }
                }

                // repouso enquanto nada toca: as mesmas barras, baixinhas
                Row {
                    id: rest
                    anchors.bottom: parent.bottom
                    width: parent.width
                    spacing: 3
                    visible: !pw.music.playing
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
                    color: openArea.containsMouse ? Qt.lighter(pw.t.accent, 1.12) : pw.t.accent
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

            // ----- barra de progresso -----
            ColumnLayout {
                Layout.fillWidth: true
                visible: !pw.compact && !pw.empty
                spacing: 4
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 14
                    Rectangle {
                        id: track
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: seekArea.containsMouse ? 5 : 3
                        radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.12)
                        Behavior on height { NumberAnimation { duration: 100 } }
                        Rectangle {
                            id: fill
                            width: pw.music.dur > 0 ? parent.width * Math.min(1, pw.music.pos / pw.music.dur) : 0
                            height: parent.height
                            radius: parent.radius
                            color: pw.t.accent
                        }
                        Rectangle {
                            x: fill.width - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12
                            height: 12
                            radius: 6
                            color: pw.t.ink
                            opacity: seekArea.containsMouse && pw.hasTrack ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 120 } }
                        }
                    }
                    MouseArea {
                        id: seekArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: pw.hasTrack && !pw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => pw.music.command("seek", mouse.x / width)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: pw.fmt(pw.music.pos); color: pw.t.inkFaint; font.family: pw.t.font; font.pixelSize: 11; font.features: { "tnum": 1 } }
                    Item { Layout.fillWidth: true }
                    Text { text: pw.fmt(pw.music.dur); color: pw.t.inkFaint; font.family: pw.t.font; font.pixelSize: 11; font.features: { "tnum": 1 } }
                }
            }

            // ----- controles -----
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                visible: !pw.compact && !pw.empty
                spacing: 14
                IconButton {
                    icon: "media-playlist-shuffle"
                    size: 32
                    active: pw.cfg.Shuffle
                    tooltip: "Ordem aleatória"
                    onClicked: pw.host.wallpaper.setConfig("Shuffle", !pw.cfg.Shuffle)
                }
                IconButton { icon: "media-skip-backward"; size: 36; onClicked: pw.music.command("prev") }
                // botão principal
                Rectangle {
                    width: 52
                    height: 52
                    radius: 26
                    color: pw.count ? pw.t.accent : Qt.rgba(1, 1, 1, 0.12)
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
                }
                IconButton { icon: "media-skip-forward"; size: 36; onClicked: pw.music.command("next") }
                // cada clique repete mais uma vez: desligado → 1× → 2× → 3× → 5× → sem parar → desligado
                IconButton {
                    readonly property int count: pw.cfg.RepeatCount
                    icon: "media-playlist-repeat"
                    size: 32
                    active: count !== 0
                    badge: count === 0 ? "" : (count < 0 ? "∞" : String(count))
                    tooltip: count === 0 ? "Repetir esta música" : (count < 0 ? "Repetindo sem parar" : `Repetir ${count} ${count === 1 ? "vez" : "vezes"}`)
                    onClicked: {
                        const steps = [0, 1, 2, 3, 5, -1];
                        pw.host.wallpaper.setConfig("RepeatCount", steps[(steps.indexOf(count) + 1) % steps.length]);
                    }
                }
            }
        }
    }

    component IconButton: Rectangle {
        id: ib
        property string icon
        property int size: 32
        property bool active: false
        property string tooltip: ""
        property string badge: ""     // selo com número no canto (ex.: repetições)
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
            color: ib.active ? pw.t.accent : (ma.containsMouse ? pw.t.ink : pw.t.inkDim)
            isMask: true
        }
        // selo: círculo na cor de destaque com o número centralizado; dá uma "pulada" quando muda
        Rectangle {
            id: bdg
            visible: ib.badge !== ""
            x: parent.width * 0.5 + 1
            y: parent.height * 0.5 - height - 1
            width: Math.max(height, bdgText.implicitWidth + (ib.badge === "∞" ? 4 : 10))
            height: 18
            radius: height / 2
            color: pw.t.accent
            border.width: 2
            border.color: Qt.rgba(0.04, 0.06, 0.10, 1)
            Text {
                id: bdgText
                anchors.fill: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: ib.badge
                color: "#0b1220"
                font.family: pw.t.font
                font.pixelSize: ib.badge === "∞" ? 16 : 11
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
