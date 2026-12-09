/*
 * Painel de ajustes do papel de parede, organizado em 3 categorias (8 seções).
 * Tudo vale na hora e fica salvo na configuração do Plasma.
 *
 * Regras de layout: toda linha tem altura fixa, texto à esquerda (rótulo + descrição de
 * uma linha, cortada com "…" se precisar) e controle à direita. Nada quebra linha
 * fora de lugar.
 */
import QtQuick
import QtCore
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Controls.Basic as B
import org.kde.kirigami as Kirigami

Rectangle {
    id: panel

    required property var host
    property bool shown: false
    signal closeRequested
    signal editRequested

    readonly property var t: host.theme
    readonly property var cfg: host.cfg
    readonly property var wp: host.wallpaper

    // tipografia
    readonly property int fsTitle: 22
    readonly property int fsLabel: 13
    readonly property int fsDesc: 12
    readonly property int fsSmall: 11

    property string section: "fundo"
    readonly property color activeAccent: section === "foco" ? "#E53935" : t.accent
    readonly property color activeOnAccent: section === "foco" ? "#FFFFFF" : "#0b1220"

    readonly property var sections: [
        { id: "fundo", group: "Ambiente", name: "Fundo", icon: "camera-video-symbolic", desc: "Vídeos de fundo, reprodução e ajustes de imagem." },
        { id: "atmosfera", group: "Ambiente", name: "Atmosfera", icon: "weather-showers-symbolic", desc: "Luz ambiente, luz reativa à música e clima visual." },
        { id: "foco", group: "Mídia e Foco", name: "Pomodoro e Foco", icon: Qt.resolvedUrl("../assets/icons/pomodoro.svg"), desc: "Ritmo, tempos, alertas, ruído branco e automação do Modo Foco." },
        { id: "player", group: "Mídia e Foco", name: "Player", icon: "media-playlist-play-symbolic", desc: "Aparência do cartão, reprodução, letras e equalizador." },
        { id: "musicas", group: "Mídia e Foco", name: "Biblioteca", icon: "folder-music-symbolic", desc: "Pasta, espaço em disco, playlists, organização e faixas." },
        { id: "relogio", group: "Widgets", name: "Relógio e Clima", icon: "clock-symbolic", desc: "Hora, data, previsão Open-Meteo, alinhamento e estilo." },
        { id: "desempenho", group: "Widgets", name: "Sistema e Agentes", icon: "speedometer-symbolic", desc: "Cartão de desempenho do hardware e estúdio de agentes de IA." },
        { id: "aparencia", group: "Widgets", name: "Layout e Aparência", icon: "games-config-theme-symbolic", desc: "Organização dos widgets na tela e cor de destaque." }
    ]
    readonly property var current: sections.find(s => s.id === section) || sections[0]
    function scrollToTop() { flick.contentY = 0; }

    // estado auxiliar de biblioteca, busca e equalizador
    property string playlistMsg: ""
    property bool playlistMsgOk: true
    readonly property int pendingCount: host.tracksAll.filter(t => !t.complete).length
    property string trackFilter: "todas"       // "todas", "favoritas", "incompletas"
    property string trackSort: "nome"          // "nome", "artista", "album", "ano"
    property int opusBitrate: 160
    readonly property var eqPresets: [
        { id: "padrao", name: "Padrão", bands: [0, 0, 0, 0, 0] },
        { id: "graves", name: "Graves", bands: [5, 3, 0, 1, 2] },
        { id: "voz", name: "Voz", bands: [-2, 1, 4, 3, 0] },
        { id: "noite", name: "Noite", bands: [3, 1, 0, -2, -3] },
        { id: "rock", name: "Rock", bands: [4, 2, -1, 3, 4] }
    ]
    readonly property var eqLabels: ["60 Hz", "230 Hz", "910 Hz", "3.6 kHz", "12 kHz"]
    readonly property var eqBands: {
        const parts = String(cfg.EqBands || "0,0,0,0,0").split(",").map(x => Number(x));
        const out = [0, 0, 0, 0, 0];
        for (let i = 0; i < 5; i++)
            if (isFinite(parts[i])) out[i] = Math.max(-12, Math.min(12, Math.round(parts[i])));
        return out;
    }
    readonly property var playlistVideoMap: {
        try { return JSON.parse(cfg.PlaylistVideos || "{}"); } catch (e) { return ({}); }
    }
    function setEqBand(idx, val) {
        const arr = eqBands.slice();
        arr[idx] = Math.max(-12, Math.min(12, Math.round(val)));
        set("EqPreset", "custom");
        set("EqBands", arr.join(","));
    }
    function applyEqPreset(preset) {
        set("EqPreset", preset.id);
        set("EqBands", preset.bands.join(","));
        if (!cfg.EqEnabled && preset.id !== "padrao")
            set("EqEnabled", true);
    }
    readonly property var filteredTracks: {
        const pl = host.playlist;
        const q = trackSearch.text.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < pl.count; i++) {
            const it = pl.get(i);
            const guess = host.trackInfo(it.fileBaseName);
            const title = it.title || guess.title;
            const artist = it.artist || guess.artist;
            const album = it.album || "";
            if (trackFilter === "incompletas" && it.complete)
                continue;
            if (trackFilter === "favoritas" && !it.favorite)
                continue;
            if (q !== "" && title.toLowerCase().indexOf(q) < 0
                && artist.toLowerCase().indexOf(q) < 0
                && album.toLowerCase().indexOf(q) < 0)
                continue;
            out.push({
                playlistIndex: i,
                fileBaseName: it.fileBaseName,
                fileUrl: it.fileUrl,
                filePath: it.filePath,
                title: it.title,
                artist: it.artist,
                album: it.album,
                year: it.year,
                complete: it.complete,
                favorite: !!it.favorite,
                list: it.list,
                showTitle: title,
                showArtist: artist
            });
        }
        const s = trackSort;
        out.sort((a, b) => {
            if (s === "artista") return (a.showArtist || "\uffff").localeCompare(b.showArtist || "\uffff") || a.showTitle.localeCompare(b.showTitle);
            if (s === "album") return (a.album || "\uffff").localeCompare(b.album || "\uffff") || a.showTitle.localeCompare(b.showTitle);
            if (s === "ano") return (b.year || "").localeCompare(a.year || "") || a.showTitle.localeCompare(b.showTitle);
            return a.showTitle.localeCompare(b.showTitle);
        });
        return out;
    }

    function createPlaylist() {
        const n = newPlaylist.text.trim();
        if (!n)
            return;
        host.createPlaylist(n, r => {
            playlistMsgOk = !!r.ok;
            playlistMsg = r.ok ? `Playlist “${r.nome}” criada. Mova faixas para ela pelo lápis.` : (r.erro || "Não foi possível criar");
            if (r.ok) {
                newPlaylist.text = "";
                wp.setConfig("MusicPlaylist", r.nome);
            }
        });
    }
    function set(key, value) { wp.setConfig(key, value); }
    function pathLabel(url) {
        return decodeURIComponent(String(url).replace("file://", "")).replace(/^\/home\/[^/]+/, "~");
    }
    function fileName(url) {
        if (!url) return "Usar vídeo principal";
        const p = decodeURIComponent(String(url));
        return p.slice(p.lastIndexOf("/") + 1);
    }
    function fmtMb(bytes) {
        const mb = (Number(bytes) || 0) / 1048576;
        return mb >= 100 ? Math.round(mb) + " MB" : mb.toFixed(1).replace(".", ",") + " MB";
    }
    function fmtOffset(sec) {
        const v = Number(sec) || 0;
        if (Math.abs(v) < 0.05) return "0,0 s";
        return (v > 0 ? "+" : "") + v.toFixed(1).replace(".", ",") + " s";
    }
    function pickVideo(key, playlistName) {
        videoDialog.targetKey = key;
        videoDialog.targetPlaylist = playlistName || "";
        videoDialog.open();
    }

    width: 830
    height: Math.min(650, host.height - host.safeTop - 40)
    radius: 22
    color: Qt.rgba(0.035, 0.05, 0.085, 0.93)
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.08)
    visible: opacity > 0
    opacity: shown ? 1 : 0
    scale: shown ? 1 : 0.97
    transformOrigin: Item.BottomRight
    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

    // engole cliques e rolagem no fundo do painel (não passam para a área de trabalho)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ================= barra lateral =================
        Item {
            Layout.fillHeight: true
            Layout.preferredWidth: 215

            Rectangle {
                anchors.right: parent.right
                width: 1
                height: parent.height
                color: Qt.rgba(1, 1, 1, 0.06)
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                anchors.topMargin: 24
                spacing: 2

                Text {
                    Layout.leftMargin: 10
                    text: "Ajustes"
                    color: panel.t.ink
                    font.family: panel.t.font
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.leftMargin: 10
                    Layout.bottomMargin: 10
                    text: "Papel de parede"
                    color: panel.t.inkDim
                    font.family: panel.t.font
                    font.pixelSize: panel.fsDesc
                }

                Repeater {
                    model: panel.sections
                    delegate: Column {
                        id: navWrap
                        required property int index
                        required property var modelData
                        readonly property bool showGroup: index === 0 || panel.sections[index - 1].group !== modelData.group
                        readonly property bool sel: panel.section === modelData.id
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            visible: navWrap.showGroup
                            leftPadding: 12
                            topPadding: navWrap.index === 0 ? 4 : 12
                            bottomPadding: 4
                            text: navWrap.modelData.group
                            color: panel.t.inkFaint
                            font.family: panel.t.font
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.capitalization: Font.AllUppercase
                            font.letterSpacing: 1.2
                        }

                        Rectangle {
                            id: nav
                            width: parent.width
                            height: 36
                            radius: 10
                            color: navWrap.sel ? Qt.rgba(1, 1, 1, 0.085) : (navArea.containsMouse ? Qt.rgba(1, 1, 1, 0.04) : "transparent")
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Rectangle {
                                visible: navWrap.sel
                                x: 3
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: 18
                                radius: 1.5
                                color: panel.activeAccent
                            }

                            Kirigami.Icon {
                                id: navIcon
                                anchors.left: parent.left
                                anchors.leftMargin: 13
                                anchors.verticalCenter: parent.verticalCenter
                                width: 16
                                height: 16
                                source: navWrap.modelData.icon
                                color: navWrap.sel ? panel.activeAccent : panel.t.inkDim
                                isMask: true
                            }
                            Text {
                                anchors.left: navIcon.right
                                anchors.leftMargin: 11
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: navWrap.modelData.name
                                elide: Text.ElideRight
                                color: navWrap.sel ? panel.t.ink : panel.t.inkDim
                                font.family: panel.t.font
                                font.pixelSize: panel.fsLabel
                                font.weight: navWrap.sel ? Font.Medium : Font.Normal
                            }
                            MouseArea {
                                id: navArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    panel.section = navWrap.modelData.id;
                                    panel.scrollToTop();
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 10
                    Layout.rightMargin: 6
                    wrapMode: Text.WordWrap
                    lineHeight: 1.3
                    text: "Segure e arraste qualquer widget na área de trabalho para mudar de lugar."
                    color: panel.t.inkFaint
                    font.family: panel.t.font
                    font.pixelSize: panel.fsSmall
                }
            }
        }

        // ================= conteúdo =================
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // cabeçalho da seção
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 88
                Text {
                    id: titleText
                    x: 28
                    y: 26
                    text: panel.current.name
                    color: panel.t.ink
                    font.family: panel.t.font
                    font.pixelSize: panel.fsTitle
                    font.weight: Font.DemiBold
                }
                Text {
                    anchors.left: titleText.left
                    anchors.top: titleText.bottom
                    anchors.topMargin: 4
                    anchors.right: parent.right
                    anchors.rightMargin: 64
                    text: panel.current.desc
                    elide: Text.ElideRight
                    color: panel.t.inkDim
                    font.family: panel.t.font
                    font.pixelSize: panel.fsDesc
                }
                RoundIcon {
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    y: 22
                    icon: "window-close-symbolic"
                    onClicked: panel.closeRequested()
                }
            }

            Flickable {
                id: flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: (pages.children[pages.currentIndex]?.implicitHeight ?? 0) + 28
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                B.ScrollBar.vertical: B.ScrollBar {
                    policy: B.ScrollBar.AsNeeded
                    contentItem: Rectangle { implicitWidth: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.18) }
                }

                StackLayout {
                    id: pages
                    x: 28
                    width: flick.width - 56
                    currentIndex: panel.sections.findIndex(s => s.id === panel.section)

                    // ===== 1. Fundo =====
                    ColumnLayout {
                        spacing: 0
                        Group {
                            title: "Reprodução"
                            Row2 {
                                label: "Animação de fundo"
                                desc: panel.wp.userPausedVideo ? "Pausada manualmente" : "Em reprodução contínua"
                                Pill { text: panel.wp.userPausedVideo ? "Retomar" : "Pausar"; onClicked: panel.wp.userPausedVideo = !panel.wp.userPausedVideo }
                            }
                            ToggleRow { label: "Pausar quando coberto por janela"; desc: "Economiza bateria e GPU quando você abre programas"; key: "PauseWhenMaximized" }
                            SliderRow { label: "Velocidade do vídeo"; key: "PlaybackRate"; from: 0.25; to: 2; step: 0.05; fmt: v => v.toFixed(2).replace(".", ",") + "×" }
                        }
                        Group {
                            title: "Vídeos de fundo"
                            Row2 {
                                label: "Troca automática"
                                desc: "Escolha usar sempre um vídeo ou alternar por hora ou playlist"
                                Segmented {
                                    options: [{ v: "unico", t: "Vídeo único" }, { v: "hora", t: "Por hora" }, { v: "playlist", t: "Por playlist" }]
                                    value: panel.cfg.VideoMode || "unico"
                                    onPicked: v => panel.set("VideoMode", v)
                                }
                            }
                            Row2 {
                                label: "Vídeo principal"
                                desc: panel.fileName(panel.cfg.VideoUrl)
                                Pill { text: "Escolher…"; onClicked: panel.pickVideo("VideoUrl", "") }
                            }
                            Row2 {
                                visible: panel.cfg.VideoMode === "hora"
                                label: "Manhã (5h às 12h)"
                                desc: panel.fileName(panel.cfg.VideoMorning)
                                Pill { visible: !!panel.cfg.VideoMorning; text: "Limpar"; onClicked: panel.set("VideoMorning", "") }
                                Pill { text: "Escolher…"; onClicked: panel.pickVideo("VideoMorning", "") }
                            }
                            Row2 {
                                visible: panel.cfg.VideoMode === "hora"
                                label: "Tarde (12h às 18h)"
                                desc: panel.fileName(panel.cfg.VideoAfternoon)
                                Pill { visible: !!panel.cfg.VideoAfternoon; text: "Limpar"; onClicked: panel.set("VideoAfternoon", "") }
                                Pill { text: "Escolher…"; onClicked: panel.pickVideo("VideoAfternoon", "") }
                            }
                            Row2 {
                                visible: panel.cfg.VideoMode === "hora"
                                label: "Noite (18h às 5h)"
                                desc: panel.fileName(panel.cfg.VideoNight)
                                Pill { visible: !!panel.cfg.VideoNight; text: "Limpar"; onClicked: panel.set("VideoNight", "") }
                                Pill { text: "Escolher…"; onClicked: panel.pickVideo("VideoNight", "") }
                            }
                            Repeater {
                                model: panel.cfg.VideoMode === "playlist" ? panel.host.playlistNames : []
                                delegate: Row2 {
                                    required property string modelData
                                    readonly property string assigned: panel.playlistVideoMap[modelData] || ""
                                    label: "Playlist · " + modelData
                                    desc: panel.fileName(assigned)
                                    Pill { visible: assigned !== ""; text: "Limpar"; onClicked: panel.host.setPlaylistVideo(modelData, "") }
                                    Pill { text: "Escolher…"; onClicked: panel.pickVideo("", modelData) }
                                }
                            }
                        }
                        Group {
                            title: "Ajustes de imagem"
                            SliderRow { label: "Brilho"; key: "Brightness"; from: -0.6; to: 0.3; step: 0.02; fmt: v => (v > 0 ? "+" : "") + Math.round(v * 100) }
                            SliderRow { label: "Saturação"; key: "Saturation"; from: -1; to: 0.6; step: 0.05; fmt: v => (v > 0 ? "+" : "") + Math.round(v * 100) }
                            SliderRow { label: "Desfoque"; key: "Blur"; from: 0; to: 1; step: 0.05; fmt: v => v > 0 ? Math.round(v * 100) + "%" : "Desligado" }
                            Row2 {
                                label: "Valores originais"
                                desc: "Restaura brilho, saturação, desfoque e velocidade"
                                Pill { text: "Restaurar"; onClicked: { panel.set("Brightness", 0); panel.set("Saturation", 0); panel.set("Blur", 0); panel.set("PlaybackRate", 1); } }
                            }
                        }
                    }

                    // ===== 2. Atmosfera =====
                    ColumnLayout {
                        spacing: 0
                        Group {
                            title: "Luz ambiente"
                            ToggleRow { label: "Vinheta nas bordas"; desc: "Escurece suavemente os cantos da tela"; key: "Vignette" }
                            SliderRow { label: "Força da vinheta"; key: "VignetteStrength"; from: 0.1; to: 1; step: 0.05; fmt: v => Math.round(v * 100) + "%"; enabledIf: panel.cfg.Vignette }
                            ToggleRow { label: "Tom conforme a hora do dia"; desc: "Matiz quente ao entardecer e frio à noite"; key: "TimeTint" }
                            SliderRow { label: "Intensidade do tom"; key: "TintStrength"; from: 0.2; to: 2; step: 0.1; fmt: v => Math.round(v * 100) + "%"; enabledIf: panel.cfg.TimeTint }
                            ToggleRow { label: "Luz reagindo à música"; desc: "Teclado e ambiente pulsam suavemente no ritmo dos graves"; key: "MusicReactive" }
                            SliderRow { label: "Intensidade do pulso"; key: "MusicReactiveStrength"; from: 0.1; to: 1; step: 0.05; fmt: v => Math.round(v * 100) + "%"; enabledIf: !!panel.cfg.MusicReactive }
                            Row2 {
                                label: "Área iluminada"
                                desc: "Onde o brilho da música aparece"
                                enabledIf: !!panel.cfg.MusicReactive
                                Segmented {
                                    options: [{ v: "teclado", t: "Teclado" }, { v: "ambiente", t: "Ambiente" }, { v: "ambos", t: "Ambos" }]
                                    value: panel.cfg.MusicReactiveMode || "teclado"
                                    onPicked: v => panel.set("MusicReactiveMode", v)
                                }
                            }
                        }
                        Group {
                            title: "Clima visual"
                            ToggleRow { label: "Chuva na tela"; desc: "Gotas finas caindo em camada transparente"; key: "Rain" }
                            SliderRow { label: "Volume da chuva"; key: "RainAmount"; from: 15; to: 200; step: 5; integer: true; fmt: v => Math.round(v / 2) + "%"; enabledIf: panel.cfg.Rain }
                            ToggleRow { label: "Grão de filme"; desc: "Textura sutil de cinema sobre o vídeo"; key: "Grain" }
                            SliderRow { label: "Intensidade do grão"; key: "GrainStrength"; from: 0.02; to: 0.2; step: 0.01; fmt: v => Math.round(v * 500) + "%"; enabledIf: panel.cfg.Grain }
                        }
                    }

                    // ===== 2. Pomodoro e Foco =====
                    ColumnLayout {
                        spacing: 0
                        Group {
                            title: "Ritmo e tempos"
                            ToggleRow { label: "Timer integrado no player"; desc: "Mostra o ícone do Pomodoro no topo do cartão de música"; key: "ShowPomodoro" }
                            Row2 {
                                label: "Ritmo pronto"
                                desc: panel.host.pomoPresetKey === "25/5"
                                    ? "Clássico · 25m foco / 5m pausa (15m longa)"
                                    : (panel.host.pomoPresetKey === "50/5"
                                    ? "Seu ritmo · 50m foco / 5m pausa (10m longa)"
                                    : panel.host.pomoPresetKey === "50/10"
                                        ? "Deep Work · 50m foco / 10m pausa (20m longa)"
                                        : (panel.host.pomoPresetKey === "52/17"
                                            ? "Ritmo 52/17 · 52m foco / 17m pausa (20m longa)"
                                            : "Personalizado · ajuste livre nos tempos abaixo"))
                                enabledIf: !!panel.cfg.ShowPomodoro
                                Segmented {
                                    options: [{ v: "25/5", t: "25 / 5" }, { v: "50/5", t: "50 / 5" }, { v: "50/10", t: "50 / 10" }, { v: "52/17", t: "52 / 17" }]
                                    value: panel.host.pomoPresetKey
                                    onPicked: v => {
                                        if (v === "25/5") panel.host.pomoApplyPreset(25, 5, 15);
                                        else if (v === "50/5") panel.host.pomoApplyPreset(50, 5, 10);
                                        else if (v === "50/10") panel.host.pomoApplyPreset(50, 10, 20);
                                        else if (v === "52/17") panel.host.pomoApplyPreset(52, 17, 20);
                                    }
                                }
                            }
                            Row2 {
                                label: "Duração do foco"
                                enabledIf: !!panel.cfg.ShowPomodoro
                                Segmented {
                                    options: [{ v: 15, t: "15m" }, { v: 25, t: "25m" }, { v: 45, t: "45m" }, { v: 50, t: "50m" }, { v: 52, t: "52m" }]
                                    value: panel.cfg.PomodoroFocusMin
                                    onPicked: v => panel.set("PomodoroFocusMin", v)
                                }
                            }
                            Row2 {
                                label: "Pausa curta"
                                enabledIf: !!panel.cfg.ShowPomodoro
                                Segmented {
                                    options: [{ v: 5, t: "5m" }, { v: 10, t: "10m" }, { v: 15, t: "15m" }, { v: 17, t: "17m" }]
                                    value: panel.cfg.PomodoroShortMin
                                    onPicked: v => panel.set("PomodoroShortMin", v)
                                }
                            }
                            Row2 {
                                label: "Pausa longa"
                                desc: "Depois de vários focos seguidos"
                                enabledIf: !!panel.cfg.ShowPomodoro
                                Segmented {
                                    options: [{ v: 10, t: "10 min" }, { v: 15, t: "15 min" }, { v: 20, t: "20 min" }, { v: 30, t: "30 min" }]
                                    value: panel.cfg.PomodoroLongMin
                                    onPicked: v => panel.set("PomodoroLongMin", v)
                                }
                            }
                            Row2 {
                                label: "Pausa longa a cada"
                                desc: `Depois de ${panel.host.pomoLongEvery} focos concluídos`
                                enabledIf: !!panel.cfg.ShowPomodoro
                                Segmented {
                                    options: [{ v: 2, t: "2" }, { v: 3, t: "3" }, { v: 4, t: "4" }, { v: 5, t: "5" }, { v: 6, t: "6" }, { v: 8, t: "8" }]
                                    value: panel.host.pomoLongEvery
                                    onPicked: v => panel.set("PomodoroLongEvery", v)
                                }
                            }
                        }
                        Group {
                            title: "Alertas sonoros"
                            ToggleRow { label: "Som ao iniciar ciclo"; desc: "Toque curto e suave ao pressionar Iniciar"; key: "PomodoroSoundStart" }
                            ToggleRow { label: "Som ao terminar o timer"; desc: "Sino harmônico ao concluir foco ou pausa"; key: "PomodoroSoundEnd" }
                            Row2 {
                                label: "Timbre do alerta"
                                desc: "Escolha a sonoridade dos avisos de início e fim"
                                enabledIf: !!panel.cfg.PomodoroSoundStart || !!panel.cfg.PomodoroSoundEnd
                                Segmented {
                                    options: [{ v: "sino", t: "Sino" }, { v: "cristal", t: "Cristal" }, { v: "marimba", t: "Marimba" }, { v: "digital", t: "Digital" }, { v: "madeira", t: "Madeira" }, { v: "passaro", t: "Pássaro" }]
                                    value: panel.cfg.PomodoroSoundStyle || "sino"
                                    onPicked: v => panel.set("PomodoroSoundStyle", v)
                                }
                            }
                            SliderRow {
                                label: "Volume dos alertas"
                                key: "PomodoroSoundVolume"
                                from: 5; to: 100; step: 5; integer: true
                                fmt: v => Math.round(v) + "%"
                                enabledIf: !!panel.cfg.PomodoroSoundStart || !!panel.cfg.PomodoroSoundEnd
                            }
                            Row2 {
                                label: "Repetir o alarme de fim"
                                desc: "Toca de novo se você não estiver por perto; Iniciar, Pausar ou Pular interrompe"
                                enabledIf: !!panel.cfg.PomodoroSoundEnd
                                Segmented {
                                    options: [{ v: 1, t: "1×" }, { v: 2, t: "2×" }, { v: 3, t: "3×" }]
                                    value: Math.max(1, Math.min(3, Number(panel.cfg.PomodoroSoundRepeat) || 1))
                                    onPicked: v => panel.set("PomodoroSoundRepeat", v)
                                }
                            }
                            Row2 {
                                label: "Testar sons"
                                desc: "Ouça os toques de início e fim sem iniciar o timer"
                                Pill { text: "Início"; onClicked: panel.host.testPomoSound("start") }
                                Pill { text: "Fim"; accent: true; onClicked: panel.host.testPomoSound("end_focus") }
                            }
                        }
                        Group {
                            title: "Som de fundo"
                            ToggleRow { label: "Som de fundo durante o foco"; desc: "Som contínuo e suave para concentração; para nas pausas"; key: "PomodoroWhiteNoise" }
                            Row2 {
                                label: "Tipo de som"
                                enabledIf: !!panel.cfg.PomodoroWhiteNoise
                                Segmented {
                                    options: [{ v: "ruido", t: "Ruído" }, { v: "grave", t: "Grave" }, { v: "tique-lento", t: "Tique lento" }, { v: "tique-rapido", t: "Tique rápido" }]
                                    value: panel.cfg.PomodoroNoiseType || "ruido"
                                    onPicked: v => panel.set("PomodoroNoiseType", v)
                                }
                            }
                            SliderRow {
                                label: "Volume do ruído"
                                key: "PomodoroNoiseVolume"
                                from: 5; to: 100; step: 5; integer: true
                                fmt: v => Math.round(v) + "%"
                                enabledIf: !!panel.cfg.PomodoroWhiteNoise
                            }
                        }
                        Group {
                            title: "Aparência e avisos"
                            Row2 {
                                label: "Cores das etapas"
                                desc: "Foco, pausa curta e pausa longa mudam de cor"
                                Segmented {
                                    options: [{ v: "padrao", t: "Padrão" }, { v: "suave", t: "Suave" }, { v: "neon", t: "Vivo" }]
                                    value: (panel.cfg.PomodoroColorFocus || "#E53935").toUpperCase() === "#E8678A" ? "suave"
                                         : ((panel.cfg.PomodoroColorFocus || "").toUpperCase() === "#FF3D57" ? "neon" : "padrao")
                                    onPicked: v => {
                                        const m = { padrao: ["#E53935", "#2A9D8F", "#E07B2E"], suave: ["#E8678A", "#5B9BD5", "#9B7EDE"], neon: ["#FF3D57", "#00C2A8", "#FF9F1C"] }[v];
                                        panel.set("PomodoroColorFocus", m[0]);
                                        panel.set("PomodoroColorShort", m[1]);
                                        panel.set("PomodoroColorLong", m[2]);
                                    }
                                }
                            }
                            ToggleRow { label: "Mostrar horário de término"; desc: "“Termina às 14:50” enquanto o timer roda"; key: "PomodoroShowEnd" }
                            ToggleRow { label: "Notificação ao fim de cada etapa"; desc: "Aviso do Plasma com botões Iniciar e Pular"; key: "PomodoroNotify" }
                            Row2 {
                                label: "Lembrete durante o foco"
                                desc: "Aviso discreto, sem botões"
                                Segmented {
                                    options: [{ v: "off", t: "Desligado" }, { v: "every", t: "A cada N min" }, { v: "last", t: "Últimos N min" }]
                                    value: panel.cfg.PomodoroReminderMode || "off"
                                    onPicked: v => panel.set("PomodoroReminderMode", v)
                                }
                            }
                            Row2 {
                                label: "Minutos do lembrete"
                                enabledIf: (panel.cfg.PomodoroReminderMode || "off") !== "off"
                                Segmented {
                                    options: [{ v: 1, t: "1" }, { v: 3, t: "3" }, { v: 5, t: "5" }, { v: 10, t: "10" }, { v: 15, t: "15" }]
                                    value: Number(panel.cfg.PomodoroReminderMin) || 5
                                    onPicked: v => panel.set("PomodoroReminderMin", v)
                                }
                            }
                        }
                        Group {
                            title: "Automação e ciclos"
                            ToggleRow { label: "Iniciar pausa automaticamente"; desc: "Começa a contagem da pausa assim que o foco termina"; key: "PomodoroAutoBreak" }
                            ToggleRow { label: "Iniciar próximo foco automaticamente"; desc: "Retoma o próximo ciclo ao fim da pausa"; key: "PomodoroAutoFocus" }
                            Row2 {
                                label: "Progresso da sessão"
                                desc: `${panel.host.pomoCompleted} ${panel.host.pomoCompleted === 1 ? "foco concluído" : "focos concluídos"} hoje`
                                Pill {
                                    text: "Zerar ciclos"
                                    enabled: panel.host.pomoCompleted > 0
                                    opacity: enabled ? 1 : 0.45
                                    onClicked: panel.host.pomoResetCycles()
                                }
                            }
                        }
                        Group {
                            id: taskGroup
                            title: "Tarefas"
                            property string editId: ""
                            function clearForm() { editId = ""; tName.text = ""; tProject.text = ""; tNote.text = ""; tEst.v = 1; }
                            function submit() {
                                const name = tName.text.trim();
                                if (name === "") return;
                                const base = { name: name, est: tEst.v, project: tProject.text.trim(), note: tNote.text.trim() };
                                panel.host.pomoTasksAct(editId !== "" ? Object.assign({ action: "edit", id: editId }, base) : Object.assign({ action: "add" }, base));
                                clearForm();
                            }
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: formCol.implicitHeight + 24
                                ColumnLayout {
                                    id: formCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 14
                                    spacing: 8
                                    Text {
                                        text: taskGroup.editId !== "" ? "Editando tarefa" : "Nova tarefa"
                                        color: panel.t.ink
                                        font.family: panel.t.font
                                        font.pixelSize: panel.fsLabel
                                        font.weight: Font.Medium
                                    }
                                    Field { id: tName; Layout.fillWidth: true; placeholderText: "O que você vai fazer?"; onAccepted: taskGroup.submit() }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Field { id: tProject; Layout.fillWidth: true; placeholderText: "Projeto (opcional)"; onAccepted: taskGroup.submit() }
                                        Field { id: tNote; Layout.fillWidth: true; placeholderText: "Nota (opcional)"; onAccepted: taskGroup.submit() }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text { text: "Pomodoros estimados"; color: panel.t.inkDim; font.family: panel.t.font; font.pixelSize: panel.fsDesc }
                                        Segmented {
                                            id: tEst
                                            property int v: 1
                                            options: [{ v: 1, t: "1" }, { v: 2, t: "2" }, { v: 3, t: "3" }, { v: 4, t: "4" }, { v: 6, t: "6" }, { v: 8, t: "8" }]
                                            value: v
                                            onPicked: x => tEst.v = x
                                        }
                                        Item { Layout.fillWidth: true }
                                        Pill { visible: taskGroup.editId !== ""; text: "Cancelar"; onClicked: taskGroup.clearForm() }
                                        Pill { text: taskGroup.editId !== "" ? "Salvar" : "Adicionar"; accent: true; onClicked: taskGroup.submit() }
                                    }
                                }
                            }
                            Repeater {
                                model: panel.host.pomoTasks
                                Row2 {
                                    id: taskRow
                                    required property var modelData
                                    label: modelData.name
                                    desc: [`${modelData.done_count}/${modelData.est} pomodoros`, modelData.project, modelData.finished ? "concluída" : ""].filter(x => x).join(" · ")
                                    Pill {
                                        text: "Editar"
                                        onClicked: {
                                            taskGroup.editId = taskRow.modelData.id;
                                            tName.text = taskRow.modelData.name;
                                            tProject.text = taskRow.modelData.project;
                                            tNote.text = taskRow.modelData.note;
                                            tEst.v = taskRow.modelData.est;
                                            tName.forceActiveFocus();
                                        }
                                    }
                                    Pill { text: "Apagar"; onClicked: panel.host.pomoTasksAct({ action: "delete", id: taskRow.modelData.id }) }
                                }
                            }
                            ToggleRow { label: "Concluir ao atingir a estimativa"; desc: "Marca a tarefa como feita quando os pomodoros chegam ao previsto"; key: "PomodoroTaskAutoCheck" }
                            ToggleRow { label: "Concluídas vão para o fim da lista"; desc: "Mantém as abertas no topo"; key: "PomodoroTaskCheckBottom" }
                            ToggleRow { label: "Passar para a próxima tarefa"; desc: "Ao concluir, a próxima aberta vira a atual"; key: "PomodoroTaskAutoNext" }
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: tplCol.implicitHeight + 24
                                Divider { target: parent }
                                ColumnLayout {
                                    id: tplCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 14
                                    spacing: 8
                                    Text {
                                        text: "Modelos de lista"
                                        color: panel.t.ink
                                        font.family: panel.t.font
                                        font.pixelSize: panel.fsLabel
                                        font.weight: Font.Medium
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Field { id: tplName; Layout.fillWidth: true; placeholderText: "Nome do modelo"; onAccepted: tplSave.clicked() }
                                        Pill {
                                            id: tplSave
                                            text: "Salvar lista atual"
                                            enabled: panel.host.pomoTasks.length > 0 && tplName.text.trim() !== ""
                                            opacity: enabled ? 1 : 0.45
                                            onClicked: if (enabled) { panel.host.pomoTasksAct({ action: "save_template", name: tplName.text.trim() }); tplName.text = ""; }
                                        }
                                    }
                                    Repeater {
                                        model: panel.host.pomoTemplates
                                        RowLayout {
                                            id: tplRow
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Text {
                                                Layout.fillWidth: true
                                                text: `${tplRow.modelData.name} · ${tplRow.modelData.tasks.length} ${tplRow.modelData.tasks.length === 1 ? "tarefa" : "tarefas"}`
                                                color: panel.t.inkDim
                                                font.family: panel.t.font
                                                font.pixelSize: panel.fsDesc
                                                elide: Text.ElideRight
                                            }
                                            Pill { text: "Adicionar"; onClicked: panel.host.pomoTasksAct({ action: "load_template", name: tplRow.modelData.name }) }
                                            Pill { text: "Substituir"; onClicked: panel.host.pomoTasksAct({ action: "load_template", name: tplRow.modelData.name, replace: true }) }
                                            Pill { text: "Apagar"; onClicked: panel.host.pomoTasksAct({ action: "delete_template", name: tplRow.modelData.name }) }
                                        }
                                    }
                                }
                            }
                        }
                        Group {
                            title: "Histórico e estatísticas"
                            Row2 {
                                label: "A semana começa na"
                                Segmented {
                                    options: [{ v: "seg", t: "Segunda" }, { v: "dom", t: "Domingo" }]
                                    value: panel.cfg.PomodoroWeekStart || "seg"
                                    onPicked: v => panel.set("PomodoroWeekStart", v)
                                }
                            }
                            ToggleRow { label: "Contar focos interrompidos"; desc: "Focos pulados ou zerados com 5 min ou mais entram nas somas"; key: "PomodoroPartialCounts" }
                            Row2 {
                                label: "Exportar histórico"
                                desc: panel.host.pomoExportMsg !== "" ? panel.host.pomoExportMsg : "CSV com data, horário, minutos, tarefa e projeto"
                                Pill { text: "Exportar CSV"; accent: true; onClicked: panel.host.pomoHistoryExport() }
                            }
                            Row2 {
                                label: "Importar do Pomofocus"
                                desc: panel.host.pomoImportMsg !== "" ? panel.host.pomoImportMsg : "CSV ou JSON; rodar de novo não duplica"
                                Pill { text: "Escolher arquivo"; onClicked: pomoImportDialog.open() }
                            }
                            Row2 {
                                label: "Pasta dos dados"
                                desc: "Estado, histórico e tarefas ficam só neste computador"
                                Pill { text: "Abrir pasta"; onClicked: Qt.openUrlExternally(StandardPaths.writableLocation(StandardPaths.GenericDataLocation) + "/cambrith-wallpaper/pomodoro") }
                            }
                        }
                        Group {
                            title: "Modo foco na área de trabalho"
                            ToggleRow { label: "Ativar Modo Foco ao iniciar"; desc: "Escurece a tela e reduz distrações automaticamente durante o foco"; key: "PomodoroAutoFocusMode" }
                            ToggleRow { label: "Silenciar notificações (Não Perturbe)"; desc: "Ativa o Não Perturbe nativo do KDE Plasma via D-Bus"; key: "FocusDoNotDisturb" }
                            ToggleRow { label: "Ocultar cartões durante o foco"; desc: "Mantém apenas o relógio e o timer Pomodoro visíveis"; key: "FocusHidePlayer" }
                            SliderRow { label: "Escurecimento da tela"; key: "FocusDim"; from: 0.15; to: 0.75; step: 0.05; fmt: v => Math.round(v * 100) + "%" }
                        }
                    }

                    // ===== 3. Player =====
                    ColumnLayout {
                        spacing: 0
                        Group {
                            title: "Aparência do cartão"
                            ToggleRow { label: "Mostrar player"; desc: "A música continua tocando mesmo se o cartão estiver oculto"; key: "ShowPlayer" }
                            Row2 {
                                label: "Tamanho do cartão"
                                Segmented {
                                    options: [{ v: "completo", t: "Completo" }, { v: "compacto", t: "Compacto" }]
                                    value: panel.cfg.PlayerStyle
                                    onPicked: v => panel.set("PlayerStyle", v)
                                }
                            }
                            ToggleRow { label: "Visualizador de áudio"; desc: "Barras ao vivo que acompanham a música"; key: "ShowVisualizer" }
                            ToggleRow { label: "Cores da capa"; desc: "Botões e linha do tempo assumem a cor do álbum"; key: "CoverColors" }
                            ToggleRow { label: "Ocultar quando parado"; desc: "Mostra o player apenas enquanto há música tocando"; key: "PlayerHideWhenIdle" }
                        }
                        Group {
                            title: "Reprodução e integração"
                            SliderRow { label: "Volume"; key: "MusicVolume"; from: 0; to: 100; step: 1; integer: true; fmt: v => Math.round(v) + "%" }
                            ToggleRow { label: "Volume uniforme (-14 LUFS)"; desc: "Iguala o volume entre faixas diferentes"; key: "Normalize" }
                            Row2 {
                                label: "Transição entre faixas"
                                desc: "Mistura o fim de uma música com o início da próxima"
                                Segmented {
                                    options: [{ v: 0, t: "Sem pausa" }, { v: 3, t: "3 s" }, { v: 6, t: "6 s" }, { v: 10, t: "10 s" }]
                                    value: panel.cfg.Crossfade
                                    onPicked: v => panel.set("Crossfade", v)
                                }
                            }
                            ToggleRow { label: "Pausa e pulo suaves"; desc: "Fade curto para evitar cortes secos"; key: "SmoothPause" }
                            ToggleRow { label: "Continuar de onde parou"; desc: "Ao reiniciar, prepara a última faixa na mesma posição"; key: "ResumePlayback" }
                            ToggleRow { label: "Ordem aleatória"; key: "Shuffle" }
                            Row2 {
                                label: "Repetir faixa atual"
                                Segmented {
                                    options: [{ v: 0, t: "Não" }, { v: 1, t: "1×" }, { v: 2, t: "2×" }, { v: 3, t: "3×" }, { v: 5, t: "5×" }, { v: -1, t: "∞" }]
                                    value: panel.cfg.RepeatCount
                                    onPicked: v => panel.set("RepeatCount", v)
                                }
                            }
                            ToggleRow { label: "Tocar ao iniciar a sessão"; key: "AutoplayMusic" }
                            ToggleRow { label: "Teclas de mídia e Plasma (MPRIS)"; desc: "Controla pelo teclado, barra do Plasma, bloqueio e KDE Connect"; key: "MprisEnabled" }
                        }
                        Group {
                            title: "Letras sincronizadas"
                            ToggleRow { label: "Botão de letras no player"; desc: "Mostra o ícone de letra no cartão para abrir a tela dedicada"; key: "ShowLyrics" }
                            ToggleRow { label: "Preenchimento palavra por palavra"; desc: "Ilumina cada palavra inteira conforme a voz avança"; key: "LyricsKaraoke"; enabledIf: !!panel.cfg.ShowLyrics }
                            ToggleRow { label: "Mostrar versos vizinhos"; desc: "Exibe discretamente a frase anterior e a próxima na tela de letras"; key: "LyricsShowNext"; enabledIf: !!panel.cfg.ShowLyrics }
                            Row2 {
                                label: panel.host.music.url !== "" ? ("Sincronia · " + panel.fmtOffset(panel.host.currentLyricOffset)) : "Sincronia · nenhuma faixa"
                                desc: panel.host.music.url !== ""
                                    ? (panel.host.music.info.title || "Faixa atual") + " · positivo adianta, negativo atrasa"
                                    : "Toque ou selecione uma música para ajustar o tempo"
                                enabledIf: panel.host.music.url !== ""
                                Pill { text: "−0,5s"; onClicked: panel.host.adjustLyricOffset(-0.5) }
                                Pill { text: "−0,1s"; onClicked: panel.host.adjustLyricOffset(-0.1) }
                                Pill { text: "Zerar"; onClicked: panel.host.resetLyricOffset() }
                                Pill { text: "+0,1s"; onClicked: panel.host.adjustLyricOffset(0.1) }
                                Pill { text: "+0,5s"; onClicked: panel.host.adjustLyricOffset(0.5) }
                            }
                            Row2 {
                                label: "Letra oficial da faixa"
                                desc: panel.host.lyricsStatus !== ""
                                    ? panel.host.lyricsStatus
                                    : (panel.host.music.url === ""
                                        ? "Toque uma música para buscar a letra oficial no LRCLIB"
                                        : (panel.host.music.lyrics.length > 0
                                            ? `${panel.host.music.lyrics.length} linhas carregadas · rebuscar substitui o .lrc atual`
                                            : "Sem letra sincronizada · buscar correspondência exata no LRCLIB"))
                                enabledIf: panel.host.music.url !== "" && !panel.host.lyricsBusy
                                Pill { text: panel.host.lyricsBusy ? "Buscando…" : "Buscar oficial"; accent: true; onClicked: panel.host.fetchTrackLyrics() }
                            }
                        }
                        Group {
                            title: "Equalizador de 5 bandas"
                            ToggleRow { label: "Ativar equalizador"; desc: "Graves, médios e agudos com proteção contra distorção"; key: "EqEnabled" }
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: eqPresetFlow.implicitHeight + 24
                                Divider { target: parent }
                                Flow {
                                    id: eqPresetFlow
                                    x: 16; y: 12
                                    width: parent.width - 32
                                    spacing: 8
                                    Repeater {
                                        model: panel.eqPresets
                                        delegate: Pill {
                                            required property var modelData
                                            text: modelData.name
                                            accent: panel.cfg.EqPreset === modelData.id
                                            onClicked: panel.applyEqPreset(modelData)
                                        }
                                    }
                                    Pill {
                                        text: "Zerar"
                                        onClicked: panel.applyEqPreset(panel.eqPresets[0])
                                    }
                                }
                            }
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: 154
                                opacity: panel.cfg.EqEnabled ? 1 : 0.42
                                enabled: !!panel.cfg.EqEnabled
                                Behavior on opacity { NumberAnimation { duration: 150 } }
                                Divider { target: parent }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 20
                                    anchors.rightMargin: 20
                                    anchors.topMargin: 14
                                    anchors.bottomMargin: 14
                                    spacing: 12
                                    Repeater {
                                        model: 5
                                        delegate: ColumnLayout {
                                            id: bandCol
                                            required property int index
                                            readonly property int val: panel.eqBands[index]
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            spacing: 6
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: (bandCol.val > 0 ? "+" : "") + bandCol.val + " dB"
                                                color: bandCol.val !== 0 ? panel.t.accent : panel.t.inkDim
                                                font.family: panel.t.font
                                                font.pixelSize: 11
                                                font.weight: Font.Medium
                                                font.features: { "tnum": 1 }
                                            }
                                            Item {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                Rectangle {
                                                    id: eqTrack
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    width: 4
                                                    height: parent.height
                                                    radius: 2
                                                    color: Qt.rgba(1, 1, 1, 0.12)
                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 10; height: 1
                                                        y: parent.height / 2
                                                        color: Qt.rgba(1, 1, 1, 0.22)
                                                    }
                                                    Rectangle {
                                                        readonly property real mid: parent.height / 2
                                                        readonly property real knobY: parent.height * (1 - (bandCol.val + 12) / 24)
                                                        width: parent.width
                                                        y: Math.min(mid, knobY)
                                                        height: Math.abs(knobY - mid)
                                                        radius: 2
                                                        color: panel.t.accent
                                                    }
                                                }
                                                Rectangle {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    y: Math.max(0, Math.min(parent.height - height, parent.height * (1 - (bandCol.val + 12) / 24) - height / 2))
                                                    width: 16; height: 16; radius: 8
                                                    color: "#ffffff"
                                                    border.width: 3
                                                    border.color: panel.t.accent
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    anchors.margins: -4
                                                    preventStealing: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    function setY(py) {
                                                        const frac = Math.max(0, Math.min(1, 1 - (py - 4) / eqTrack.height));
                                                        panel.setEqBand(bandCol.index, -12 + frac * 24);
                                                    }
                                                    onPressed: mouse => setY(mouse.y)
                                                    onPositionChanged: mouse => { if (pressed) setY(mouse.y); }
                                                }
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: panel.eqLabels[bandCol.index]
                                                color: panel.t.inkFaint
                                                font.family: panel.t.font
                                                font.pixelSize: 11
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ===== 4. Biblioteca =====
                    ColumnLayout {
                        spacing: 0
                        Group {
                            title: "Pasta e espaço em disco"
                            Row2 {
                                label: panel.pathLabel(panel.cfg.MusicFolder)
                                desc: `${panel.host.tracksAll.length} ${panel.host.tracksAll.length === 1 ? "música" : "músicas"} · ${panel.fmtMb(panel.host.libraryBytes)} · ${panel.host.playlistInfo.length} ${panel.host.playlistInfo.length === 1 ? "playlist" : "playlists"}`
                                Pill { text: "Abrir"; onClicked: Qt.openUrlExternally(panel.cfg.MusicFolder) }
                                Pill { text: "Alterar…"; onClicked: folderDialog.open() }
                            }
                            Row2 {
                                label: "Otimizar espaço (Opus)"
                                desc: panel.host.heavyTrackCount > 0
                                    ? `${panel.host.heavyTrackCount} ${panel.host.heavyTrackCount === 1 ? "faixa pesada" : "faixas pesadas"} (FLAC/WAV) · reduz ~85% mantendo qualidade`
                                    : "Todas as faixas já estão em formato leve"
                                enabledIf: !panel.host.libraryBusy && panel.host.heavyTrackCount > 0
                                Segmented {
                                    options: [{ v: 128, t: "128k" }, { v: 160, t: "160k" }]
                                    value: panel.opusBitrate
                                    onPicked: v => panel.opusBitrate = v
                                }
                                Pill {
                                    accent: true
                                    text: panel.host.libraryBusy ? "Convertendo…" : "Otimizar"
                                    onClicked: panel.host.optimizeLibrary(panel.opusBitrate, false)
                                }
                            }
                            Row2 {
                                visible: panel.host.originalsBytes > 0
                                label: "Cópias originais (.originais)"
                                desc: `${panel.fmtMb(panel.host.originalsBytes)} guardados de backup após otimizar/editar`
                                enabledIf: !panel.host.libraryBusy
                                Pill { text: "Limpar cópias"; onClicked: panel.host.cleanOriginals() }
                            }
                        }
                        Group {
                            title: "Playlists"
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: plFlow.implicitHeight + 28
                                Flow {
                                    id: plFlow
                                    x: 16
                                    y: 14
                                    width: parent.width - 32
                                    spacing: 8
                                    Pill {
                                        text: "Todas · " + panel.host.tracksAll.length
                                        accent: panel.host.activeList === ""
                                        onClicked: panel.wp.setConfig("MusicPlaylist", "")
                                    }
                                    Pill {
                                        visible: panel.host.favoriteCount > 0
                                        text: "Favoritas · " + panel.host.favoriteCount
                                        accent: panel.host.activeList === "__favoritas__"
                                        onClicked: panel.wp.setConfig("MusicPlaylist", "__favoritas__")
                                    }
                                    Repeater {
                                        model: panel.host.playlistInfo
                                        delegate: Pill {
                                            required property var modelData
                                            text: modelData.name + " · " + modelData.count
                                            accent: panel.host.activeList === modelData.name
                                            onClicked: panel.wp.setConfig("MusicPlaylist", modelData.name)
                                        }
                                    }
                                }
                            }
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: 64
                                Divider { target: parent }
                                Field {
                                    id: newPlaylist
                                    x: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 32 - createBtn.width - 10
                                    placeholderText: "Nome da nova playlist"
                                    maximumLength: 60
                                    onAccepted: panel.createPlaylist()
                                }
                                Pill {
                                    id: createBtn
                                    anchors.right: parent.right
                                    anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Criar"
                                    accent: true
                                    enabled: newPlaylist.text.trim() !== ""
                                    opacity: enabled ? 1 : 0.45
                                    onClicked: panel.createPlaylist()
                                }
                            }
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: plHint.implicitHeight + 28
                                Divider { target: parent }
                                Text {
                                    id: plHint
                                    x: 16
                                    y: 14
                                    width: parent.width - 32
                                    wrapMode: Text.WordWrap
                                    lineHeight: 1.3
                                    text: panel.playlistMsg !== "" ? panel.playlistMsg
                                        : "Cada subpasta da pasta de músicas é uma playlist. Você também pode criar pastas direto no gerenciador de arquivos."
                                    color: panel.playlistMsg !== "" && !panel.playlistMsgOk ? "#ff9a8a" : panel.t.inkDim
                                    font.family: panel.t.font
                                    font.pixelSize: panel.fsDesc
                                }
                            }
                        }
                        Group {
                            title: "Organização em lote"
                            Row2 {
                                label: "Capas, álbuns e artistas"
                                desc: panel.host.organizeStatus !== "" ? panel.host.organizeStatus
                                    : (panel.pendingCount > 0 ? `${panel.pendingCount} ${panel.pendingCount === 1 ? "faixa incompleta" : "faixas incompletas"} · busca oficial no MusicBrainz`
                                                              : "Todas as faixas estão completas")
                                Pill {
                                    accent: true
                                    text: panel.host.organizing ? "Buscando…" : "Buscar dados"
                                    enabled: !panel.host.organizing && panel.host.tracksAll.length > 0
                                    opacity: enabled ? 1 : 0.5
                                    onClicked: panel.host.organize()
                                }
                            }
                            Row2 {
                                label: "Agrupar faixas soltas em pastas"
                                desc: "Move arquivos da raiz para subpastas pelas tags das músicas"
                                enabledIf: !panel.host.libraryBusy && panel.host.tracksAll.length > 0
                                Pill { text: "Por artista"; onClicked: panel.host.groupLibrary("artista") }
                                Pill { text: "Por álbum"; onClicked: panel.host.groupLibrary("album") }
                            }
                            Item {
                                visible: panel.host.libraryActionMsg !== ""
                                Layout.fillWidth: true
                                implicitHeight: libActTxt.implicitHeight + 22
                                Divider { target: parent }
                                Text {
                                    id: libActTxt
                                    x: 16; y: 11
                                    width: parent.width - 32
                                    wrapMode: Text.WordWrap
                                    text: panel.host.libraryActionMsg
                                    color: panel.t.accent
                                    font.family: panel.t.font
                                    font.pixelSize: panel.fsDesc
                                }
                            }
                        }
                        Group {
                            title: "Letras oficiais"
                            ToggleRow {
                                label: "Buscar letras automaticamente"
                                desc: "Consulta LRCLIB por artista, título e duração para novas músicas"
                                key: "LyricsOnline"
                            }
                            Row2 {
                                label: "Buscar para toda a biblioteca"
                                desc: panel.host.lyricsStatus !== ""
                                    ? panel.host.lyricsStatus
                                    : "Baixa .lrc oficiais em .letras/ ou coloque seu .lrc ao lado da faixa"
                                enabledIf: !panel.host.lyricsBusy && panel.host.tracksAll.length > 0
                                Pill { text: panel.host.lyricsBusy ? "Buscando…" : "Buscar agora"; accent: true; onClicked: panel.host.fetchLyricsNow(false) }
                            }
                        }
                        Group {
                            title: "Fila · Tocar a seguir"
                            visible: panel.host.music.queue.length > 0
                            Row2 {
                                label: `${panel.host.music.queue.length} ${panel.host.music.queue.length === 1 ? "faixa na fila" : "faixas na fila"}`
                                desc: "Tocam antes de continuar a playlist atual"
                                Pill { text: "Limpar"; onClicked: panel.host.clearQueue() }
                            }
                            Repeater {
                                model: panel.host.music.queue
                                delegate: Item {
                                    id: sq
                                    required property int index
                                    required property string modelData
                                    readonly property var trk: panel.host.tracksByUrl[modelData] || {}
                                    readonly property string qTitle: trk.title || panel.host.trackInfo(trk.name || "").title || "Faixa"
                                    readonly property string qArtist: trk.artist || panel.host.trackInfo(trk.name || "").artist || ""
                                    Layout.fillWidth: true
                                    implicitHeight: 50
                                    Divider { target: sq }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: panel.host.playQueueIndex(sq.index)
                                    }
                                    Text {
                                        x: 16
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: sq.index + 1
                                        color: panel.t.inkFaint
                                        font.family: panel.t.font
                                        font.pixelSize: panel.fsDesc
                                        font.features: { "tnum": 1 }
                                    }
                                    Column {
                                        anchors.left: parent.left
                                        anchors.leftMargin: 44
                                        anchors.right: sqBtns.left
                                        anchors.rightMargin: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1
                                        Text {
                                            width: parent.width
                                            text: sq.qTitle
                                            elide: Text.ElideRight
                                            color: panel.t.ink
                                            font.family: panel.t.font
                                            font.pixelSize: panel.fsLabel
                                            font.weight: Font.Medium
                                        }
                                        Text {
                                            width: parent.width
                                            visible: sq.qArtist !== ""
                                            text: sq.qArtist
                                            elide: Text.ElideRight
                                            color: panel.t.inkDim
                                            font.family: panel.t.font
                                            font.pixelSize: panel.fsSmall
                                        }
                                    }
                                    Row {
                                        id: sqBtns
                                        anchors.right: parent.right
                                        anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 2
                                        RoundIcon { icon: "go-up-symbolic"; visible: sq.index > 0; onClicked: panel.host.moveQueue(sq.index, sq.index - 1) }
                                        RoundIcon { icon: "go-down-symbolic"; visible: sq.index < panel.host.music.queue.length - 1; onClicked: panel.host.moveQueue(sq.index, sq.index + 1) }
                                        RoundIcon { icon: "window-close-symbolic"; onClicked: panel.host.removeQueue(sq.index) }
                                    }
                                }
                            }
                        }
                        Group {
                            title: panel.host.activeList === "__favoritas__" ? "Faixas · Favoritas"
                                 : (panel.host.activeList ? "Faixas · " + panel.host.activeList : "Faixas")
                            Item {
                                visible: panel.host.playlist.count > 0
                                Layout.fillWidth: true
                                implicitHeight: 60
                                Field {
                                    id: trackSearch
                                    x: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 32
                                    leftPadding: 38
                                    rightPadding: 38
                                    placeholderText: "Buscar por título, artista ou álbum…"
                                    Kirigami.Icon {
                                        x: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 15; height: 15
                                        source: "edit-find-symbolic"
                                        color: panel.t.inkFaint
                                        isMask: true
                                    }
                                    RoundIcon {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 4
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: trackSearch.text !== ""
                                        icon: "edit-clear-symbolic"
                                        onClicked: trackSearch.text = ""
                                    }
                                }
                            }
                            Item {
                                visible: panel.host.playlist.count > 0
                                Layout.fillWidth: true
                                implicitHeight: 50
                                Divider { target: parent }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16
                                    spacing: 8
                                    Pill {
                                        text: "Todas"
                                        accent: panel.trackFilter === "todas"
                                        onClicked: panel.trackFilter = "todas"
                                    }
                                    Pill {
                                        visible: panel.host.favoriteCount > 0
                                        text: "Favoritas"
                                        accent: panel.trackFilter === "favoritas"
                                        onClicked: panel.trackFilter = "favoritas"
                                    }
                                    Pill {
                                        visible: panel.pendingCount > 0
                                        text: "Incompletas"
                                        accent: panel.trackFilter === "incompletas"
                                        onClicked: panel.trackFilter = "incompletas"
                                    }
                                    Item { Layout.fillWidth: true }
                                    Segmented {
                                        options: [{ v: "nome", t: "Nome" }, { v: "artista", t: "Artista" }, { v: "album", t: "Álbum" }, { v: "ano", t: "Ano" }]
                                        value: panel.trackSort
                                        onPicked: v => panel.trackSort = v
                                    }
                                }
                            }
                            Item {
                                visible: panel.filteredTracks.length === 0
                                Layout.fillWidth: true
                                implicitHeight: 64
                                Divider { target: parent }
                                Text {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    verticalAlignment: Text.AlignVCenter
                                    wrapMode: Text.WordWrap
                                    lineHeight: 1.3
                                    text: panel.host.playlist.count > 0
                                        ? "Nenhuma faixa corresponde à busca ou ao filtro."
                                        : (panel.host.tracksAll.length ? "Esta playlist ainda não tem faixas. Use o lápis em uma faixa para movê-la para cá."
                                                                      : "Nenhuma música ainda. Salve arquivos MP3, FLAC, OGG, OPUS, M4A ou WAV na pasta e eles aparecem aqui.")
                                    color: panel.t.inkDim
                                    font.family: panel.t.font
                                    font.pixelSize: panel.fsDesc
                                }
                            }
                            Repeater {
                                model: panel.filteredTracks
                                delegate: Item {
                                    id: tr
                                    required property int index
                                    required property var modelData
                                    readonly property int playlistIndex: modelData.playlistIndex
                                    readonly property bool cur: panel.host.music.url === modelData.fileUrl
                                    Layout.fillWidth: true
                                    implicitHeight: 60

                                    Divider { target: tr }
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 4
                                        radius: 10
                                        color: tr.cur ? Qt.rgba(1, 1, 1, 0.06) : (trackArea.containsMouse ? Qt.rgba(1, 1, 1, 0.035) : "transparent")
                                    }
                                    Item {
                                        id: trNum
                                        x: 16
                                        width: 20
                                        height: parent.height
                                        Text {
                                            anchors.centerIn: parent
                                            visible: !tr.cur
                                            text: tr.index + 1
                                            color: panel.t.inkFaint
                                            font.family: panel.t.font
                                            font.pixelSize: panel.fsDesc
                                            font.features: { "tnum": 1 }
                                        }
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            visible: tr.cur
                                            width: 14
                                            height: 14
                                            source: panel.host.music.playing ? "media-playback-start" : "media-playback-pause"
                                            color: panel.t.accent
                                            isMask: true
                                        }
                                    }
                                    MouseArea {
                                        id: trackArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: tr.cur ? panel.host.music.command("toggle") : panel.host.music.command("playIndex", tr.playlistIndex)
                                    }
                                    Column {
                                        anchors.left: trNum.right
                                        anchors.leftMargin: 14
                                        anchors.right: badge.visible ? badge.left : favBtn.left
                                        anchors.rightMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 2
                                        Text {
                                            width: parent.width
                                            text: tr.modelData.showTitle
                                            elide: Text.ElideRight
                                            color: tr.cur ? panel.t.accent : panel.t.ink
                                            font.family: panel.t.font
                                            font.pixelSize: panel.fsLabel
                                            font.weight: Font.Medium
                                        }
                                        Text {
                                            width: parent.width
                                            text: [tr.modelData.showArtist || "Artista desconhecido", tr.modelData.album, tr.modelData.year].filter(Boolean).join("  ·  ")
                                            elide: Text.ElideRight
                                            color: panel.t.inkDim
                                            font.family: panel.t.font
                                            font.pixelSize: panel.fsSmall
                                        }
                                    }
                                    Rectangle {
                                        id: badge
                                        anchors.right: favBtn.left
                                        anchors.rightMargin: 6
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !tr.modelData.complete
                                        width: visible ? badgeText.implicitWidth + 18 : 0
                                        height: 22
                                        radius: 11
                                        color: Qt.rgba(1, 0.70, 0.48, 0.14)
                                        Text {
                                            id: badgeText
                                            anchors.centerIn: parent
                                            text: "Incompleta"
                                            color: "#ffb37a"
                                            font.family: panel.t.font
                                            font.pixelSize: 10
                                            font.weight: Font.Medium
                                        }
                                    }
                                    RoundIcon {
                                        id: favBtn
                                        anchors.right: queueBtn.left
                                        anchors.rightMargin: 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        icon: tr.modelData.favorite
                                            ? Qt.resolvedUrl("../assets/icons/heart-filled.svg")
                                            : Qt.resolvedUrl("../assets/icons/heart-outline.svg")
                                        iconColor: tr.modelData.favorite ? "#F43F5E" : panel.t.inkDim
                                        onClicked: panel.host.toggleFavorite(tr.modelData.fileUrl)
                                    }
                                    RoundIcon {
                                        id: queueBtn
                                        anchors.right: editBtn.left
                                        anchors.rightMargin: 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        icon: "media-playlist-append-symbolic"
                                        onClicked: panel.host.enqueueEnd(tr.modelData.fileUrl)
                                    }
                                    RoundIcon {
                                        id: editBtn
                                        anchors.right: parent.right
                                        anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        icon: "document-edit-symbolic"
                                        onClicked: editor.openFor({ path: tr.modelData.filePath, title: tr.modelData.showTitle, artist: tr.modelData.showArtist, album: tr.modelData.album, list: tr.modelData.list, name: tr.modelData.fileBaseName })
                                    }
                                }
                            }
                        }
                    }

                    // ===== 5. Relógio e Clima =====
                    ColumnLayout {
                        spacing: 0
                        Group {
                            title: "Hora"
                            ToggleRow { label: "Mostrar relógio"; key: "ShowClock" }
                            ToggleRow { label: "Mostrar segundos"; key: "ClockSeconds"; enabledIf: panel.cfg.ShowClock }
                            ToggleRow { label: "Formato 12 horas"; desc: "Exibe indicador AM / PM"; key: "Clock12h"; enabledIf: panel.cfg.ShowClock }
                            ToggleRow { label: "Saudação acima da hora"; desc: "Mostra Bom dia, Boa tarde ou Boa noite"; key: "ClockGreeting"; enabledIf: panel.cfg.ShowClock }
                        }
                        Group {
                            title: "Data"
                            ToggleRow { label: "Mostrar data"; key: "ClockShowDate"; enabledIf: panel.cfg.ShowClock }
                            Row2 {
                                label: "Formato da data"
                                desc: "Escolha quanto detalhe aparece na data"
                                enabledIf: panel.cfg.ShowClock && panel.cfg.ClockShowDate
                                Segmented {
                                    options: [{ v: "completa", t: "Completa" }, { v: "curta", t: "Abreviada" }, { v: "ano", t: "Com ano" }]
                                    value: panel.cfg.ClockDateFormat
                                    onPicked: v => panel.set("ClockDateFormat", v)
                                }
                            }
                            Row2 {
                                label: "Maiúsculas e minúsculas"
                                desc: "Controla a capitalização do texto da data"
                                enabledIf: panel.cfg.ShowClock && panel.cfg.ClockShowDate
                                Segmented {
                                    options: [{ v: "inicial", t: "Só inicial" }, { v: "minusculas", t: "Minúsculas" }, { v: "maiusculas", t: "MAIÚSCULAS" }]
                                    value: panel.cfg.ClockDateCase
                                    onPicked: v => panel.set("ClockDateCase", v)
                                }
                            }
                        }
                        Group {
                            title: "Informações extras abaixo da data"
                            ToggleRow { label: "Clima atual"; desc: "Consulta Open-Meteo sem conta; envia apenas o nome da cidade"; key: "ClockShowWeather"; enabledIf: panel.cfg.ShowClock }
                            Item {
                                visible: !!panel.cfg.ClockShowWeather && !!panel.cfg.ShowClock
                                Layout.fillWidth: true
                                implicitHeight: 64
                                Divider { target: parent }
                                Field {
                                    id: cityField
                                    x: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 32 - weatherBtn.width - 10
                                    placeholderText: "Nome da cidade (ex.: São Paulo)"
                                    text: panel.cfg.WeatherCity || ""
                                    onTextEdited: panel.set("WeatherCity", text)
                                    onAccepted: panel.host.refreshWeather(true)
                                }
                                Pill {
                                    id: weatherBtn
                                    anchors.right: parent.right
                                    anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Atualizar"
                                    accent: true
                                    enabled: cityField.text.trim() !== ""
                                    opacity: enabled ? 1 : 0.45
                                    onClicked: panel.host.refreshWeather(true)
                                }
                            }
                            Item {
                                visible: !!panel.cfg.ClockShowWeather && !!panel.cfg.ShowClock && panel.host.weatherStatus !== ""
                                Layout.fillWidth: true
                                implicitHeight: wStatusTxt.implicitHeight + 24
                                Divider { target: parent }
                                Text {
                                    id: wStatusTxt
                                    x: 16; y: 12
                                    width: parent.width - 32
                                    wrapMode: Text.WordWrap
                                    text: panel.host.weatherStatus
                                    color: panel.t.inkDim
                                    font.family: panel.t.font
                                    font.pixelSize: panel.fsDesc
                                }
                            }
                            ToggleRow { label: "Resumo de CPU e RAM abaixo da data"; desc: "Linha discreta extra, opcional além do cartão de Desempenho"; key: "ClockShowSystem"; enabledIf: panel.cfg.ShowClock }
                        }
                        Group {
                            title: "Estilo e alinhamento"
                            SliderRow { label: "Tamanho da fonte"; key: "ClockSize"; from: 48; to: 180; step: 4; integer: true; fmt: v => Math.round(v) + " px" }
                            Row2 {
                                label: "Espessura dos números"
                                Segmented {
                                    options: [{ v: 200, t: "Fina" }, { v: 400, t: "Regular" }, { v: 700, t: "Negrito" }]
                                    value: panel.cfg.ClockWeight
                                    onPicked: v => panel.set("ClockWeight", v)
                                }
                            }
                            Row2 {
                                label: "Cor dos números"
                                Segmented {
                                    options: [{ v: "branco", t: "Branco" }, { v: "destaque", t: "Cor de destaque" }]
                                    value: panel.cfg.ClockColor
                                    onPicked: v => panel.set("ClockColor", v)
                                }
                            }
                            Row2 {
                                label: "Alinhamento do texto"
                                desc: "Alinhamento entre a hora, a data e o texto abaixo"
                                Segmented {
                                    options: [{ v: "esquerda", t: "Esquerda" }, { v: "centro", t: "Centro" }, { v: "direita", t: "Direita" }]
                                    value: panel.cfg.ClockAlign || "centro"
                                    onPicked: v => panel.set("ClockAlign", v)
                                }
                            }
                            ToggleRow { label: "Sombra suave"; desc: "Melhora a leitura sobre partes claras do vídeo"; key: "ClockShadow" }
                            SliderRow { label: "Opacidade"; key: "ClockOpacity"; from: 0.3; to: 1; step: 0.02; fmt: v => Math.round(v * 100) + "%" }
                        }
                        Group {
                            title: "Posição na tela"
                            PositionPicker { key: "ClockPos" }
                        }
                    }

                    // ===== 6. Sistema e Agentes =====
                    ColumnLayout {
                        spacing: 0
                        Group {
                            title: "Cartão de desempenho"
                            ToggleRow { label: "Mostrar cartão de desempenho"; desc: "CPU, GPU, memória, swap e disco em tempo real"; key: "ShowStats" }
                            Row2 {
                                label: "Estilo do cartão"
                                enabledIf: !!panel.cfg.ShowStats
                                Segmented {
                                    options: [{ v: "completo", t: "Completo" }, { v: "compacto", t: "Compacto" }]
                                    value: panel.cfg.StatsStyle || "completo"
                                    onPicked: v => panel.set("StatsStyle", v)
                                }
                            }
                            Row2 {
                                label: "Frequência de leitura"
                                desc: "Intervalo de atualização dos sensores locais"
                                enabledIf: !!panel.cfg.ShowStats
                                Segmented {
                                    options: [{ v: 2, t: "2 s" }, { v: 3, t: "3 s" }, { v: 5, t: "5 s" }]
                                    value: Number(panel.cfg.StatsInterval) || 3
                                    onPicked: v => panel.set("StatsInterval", v)
                                }
                            }
                            Row2 {
                                label: "Monitor do Sistema"
                                desc: "Abre o aplicativo do KDE com processos, gráficos, rede e sensores"
                                Pill { text: "Abrir monitor"; accent: true; onClicked: panel.host.openSystemMonitor() }
                            }
                        }
                        Group {
                            title: "Estúdio de agentes de IA"
                            ToggleRow { label: "Mostrar estúdio de agentes de IA"; desc: "Mascotes em pixel art e tarefas dos agentes em tempo real"; key: "ShowAgents" }
                            Row2 {
                                label: "Estilo do cartão"
                                enabledIf: !!panel.cfg.ShowAgents
                                Segmented {
                                    options: [{ v: "completo", t: "Completo" }, { v: "compacto", t: "Compacto" }]
                                    value: panel.cfg.AgentsStyle || "completo"
                                    onPicked: v => panel.set("AgentsStyle", v)
                                }
                            }
                            ToggleRow { label: "Ocultar quando nenhum estiver ativo"; desc: "Esconde o cartão automaticamente quando tudo estiver fechado"; key: "AgentsHideWhenIdle"; enabledIf: !!panel.cfg.ShowAgents }
                        }
                    }

                    // ===== 7. Layout e Aparência =====
                    ColumnLayout {
                        spacing: 0
                        Group {
                            title: "Layout da área de trabalho"
                            Row2 {
                                label: "Organizar widgets"
                                desc: "Arraste o relógio, player, desempenho e agentes livremente na tela"
                                Pill { text: "Organizar"; accent: true; onClicked: panel.editRequested() }
                            }
                            Row2 {
                                label: "Restaurar por cartão"
                                desc: "Devolve um widget específico para a posição padrão"
                                Pill { text: "Relógio"; onClicked: { panel.set("ClockPos", "livre"); panel.set("ClockX", 0.56); panel.set("ClockY", 0.10); } }
                                Pill { text: "Player"; onClicked: { panel.set("PlayerX", 0.03); panel.set("PlayerY", 0.70); } }
                                Pill { text: "Sistema"; onClicked: { panel.set("StatsX", 0.049); panel.set("StatsY", 0.69); } }
                                Pill { text: "Agentes"; onClicked: { panel.set("AgentsX", 0.764); panel.set("AgentsY", 0.64); } }
                            }
                            Row2 {
                                label: "Posições originais"
                                desc: "Redefine todos os cartões da área de trabalho de uma vez"
                                Pill {
                                    text: "Restaurar tudo"
                                    onClicked: {
                                        panel.set("ClockPos", "livre"); panel.set("ClockX", 0.56); panel.set("ClockY", 0.10);
                                        panel.set("PlayerX", 0.03); panel.set("PlayerY", 0.70);
                                        panel.set("StatsX", 0.049); panel.set("StatsY", 0.69);
                                        panel.set("AgentsX", 0.764); panel.set("AgentsY", 0.64);
                                    }
                                }
                            }
                        }
                        Group {
                            title: "Cor de destaque"
                            Row2 {
                                label: "Cor principal"
                                desc: "Botões ativos, barras de progresso e visualizador"
                                Repeater {
                                    model: ["#7fc4ff", "#a99bff", "#ff9ecf", "#ffb37a", "#8ff0c4", "#e8e4dc"]
                                    delegate: Item {
                                        id: sw
                                        required property string modelData
                                        readonly property bool sel: String(panel.cfg.AccentColor).toLowerCase() === modelData
                                        width: 26
                                        height: 26
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 26; height: 26; radius: 13
                                            color: "transparent"
                                            border.width: 2
                                            border.color: sw.sel ? Qt.rgba(1, 1, 1, 0.9) : "transparent"
                                        }
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: sw.sel ? 16 : 20
                                            height: width
                                            radius: width / 2
                                            color: sw.modelData
                                            scale: swArea.containsMouse ? 1.1 : 1
                                            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                            Behavior on scale { NumberAnimation { duration: 120 } }
                                        }
                                        MouseArea { id: swArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.set("AccentColor", sw.modelData) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =================== componentes ===================

    component Group: ColumnLayout {
        id: grp
        property string title
        default property alias items: body.data
        Layout.fillWidth: true
        Layout.bottomMargin: 22
        spacing: 8
        Text {
            Layout.leftMargin: 4
            text: grp.title
            color: panel.t.inkDim
            font.family: panel.t.font
            font.pixelSize: panel.fsSmall
            font.weight: Font.DemiBold
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.1
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: body.implicitHeight
            radius: 14
            color: Qt.rgba(1, 1, 1, 0.035)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.06)
            ColumnLayout {
                id: body
                width: parent.width
                spacing: 0
            }
        }
    }

    component Divider: Rectangle {
        required property Item target
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        height: 1
        color: Qt.rgba(1, 1, 1, 0.06)
        visible: {
            if (!target.parent)
                return false;
            const c = target.parent.children;
            for (let i = 0; i < c.length; i++)
                if (c[i].visible)
                    return c[i] !== target;
            return false;
        }
    }

    component Row2: Item {
        id: r2
        property string label
        property string desc: ""
        property bool enabledIf: true
        default property alias controls: right.data
        Layout.fillWidth: true
        implicitHeight: desc !== "" ? 62 : 52
        opacity: enabledIf ? 1 : 0.38
        enabled: enabledIf
        Behavior on opacity { NumberAnimation { duration: 150 } }

        Divider { target: r2 }
        Column {
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.right: right.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Text {
                width: parent.width
                text: r2.label
                elide: Text.ElideMiddle
                color: panel.t.ink
                font.family: panel.t.font
                font.pixelSize: panel.fsLabel
                font.weight: Font.Medium
            }
            Text {
                width: parent.width
                visible: r2.desc !== ""
                text: r2.desc
                elide: Text.ElideRight
                color: panel.t.inkDim
                font.family: panel.t.font
                font.pixelSize: panel.fsDesc
            }
        }
        Row {
            id: right
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
        }
    }

    component ToggleRow: Row2 {
        id: tgr
        property string key
        Toggle {
            checked: !!panel.cfg[tgr.key]
            onToggled: v => panel.set(tgr.key, v)
        }
    }

    component SliderRow: Item {
        id: sr
        property string label
        property string key
        property real from: 0
        property real to: 1
        property real step: 0.05
        property bool integer: false
        property var fmt: v => String(v)
        property bool enabledIf: true
        Layout.fillWidth: true
        implicitHeight: 70
        opacity: enabledIf ? 1 : 0.38
        enabled: enabledIf
        Behavior on opacity { NumberAnimation { duration: 150 } }

        Divider { target: sr }
        Text {
            id: srLabel
            x: 16
            y: 15
            text: sr.label
            color: panel.t.ink
            font.family: panel.t.font
            font.pixelSize: panel.fsLabel
            font.weight: Font.Medium
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.baseline: srLabel.baseline
            text: sr.fmt(sl.value)
            color: panel.t.inkDim
            font.family: panel.t.font
            font.pixelSize: panel.fsDesc
            font.features: { "tnum": 1 }
        }
        B.Slider {
            id: sl
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            height: 28
            from: sr.from
            to: sr.to
            stepSize: sr.step
            value: Number(panel.cfg[sr.key])
            onMoved: panel.set(sr.key, sr.integer ? Math.round(value) : value)
            background: Rectangle {
                x: sl.leftPadding
                y: sl.topPadding + sl.availableHeight / 2 - height / 2
                width: sl.availableWidth
                height: 4
                radius: 2
                color: Qt.rgba(1, 1, 1, 0.10)
                Rectangle {
                    width: sl.visualPosition * parent.width
                    height: parent.height
                    radius: 2
                    color: panel.activeAccent
                }
            }
            handle: Rectangle {
                x: sl.leftPadding + sl.visualPosition * (sl.availableWidth - width)
                y: sl.topPadding + sl.availableHeight / 2 - height / 2
                width: 18
                height: 18
                radius: 9
                color: "#ffffff"
                border.width: 4
                border.color: panel.activeAccent
                scale: sl.pressed ? 1.15 : (sl.hovered ? 1.06 : 1)
                Behavior on scale { NumberAnimation { duration: 120 } }
            }
        }
    }

    component Toggle: Rectangle {
        id: tg
        property bool checked: false
        signal toggled(bool value)
        width: 38
        height: 22
        radius: 11
        color: checked ? panel.activeAccent : Qt.rgba(1, 1, 1, 0.14)
        Behavior on color { ColorAnimation { duration: 160 } }
        Rectangle {
            width: 16
            height: 16
            radius: 8
            y: 3
            x: tg.checked ? tg.width - width - 3 : 3
            color: tg.checked ? panel.activeOnAccent : "#ffffff"
            Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tg.toggled(!tg.checked) }
    }

    component Pill: Rectangle {
        id: pl
        property string text
        property bool accent: false
        signal clicked
        width: pillText.implicitWidth + 28
        height: 30
        radius: 15
        color: accent ? (pa.containsMouse ? Qt.lighter(panel.activeAccent, 1.1) : panel.activeAccent)
                      : (pa.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.08))
        Behavior on color { ColorAnimation { duration: 120 } }
        scale: pa.pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 100 } }
        Text {
            id: pillText
            anchors.centerIn: parent
            text: pl.text
            color: pl.accent ? panel.activeOnAccent : panel.t.ink
            font.family: panel.t.font
            font.pixelSize: panel.fsDesc
            font.weight: Font.Medium
        }
        MouseArea { id: pa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pl.clicked() }
    }

    component Segmented: Rectangle {
        id: sg
        property var options: []
        property var value
        signal picked(var v)
        width: segRow.implicitWidth + 6
        height: 32
        radius: 16
        color: Qt.rgba(1, 1, 1, 0.07)
        Row {
            id: segRow
            anchors.centerIn: parent
            Repeater {
                model: sg.options
                delegate: Rectangle {
                    id: seg
                    required property var modelData
                    readonly property bool sel: sg.value === modelData.v
                    width: segText.implicitWidth + 24
                    height: 26
                    radius: 13
                    color: sel ? panel.activeAccent : (segArea.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : "transparent")
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Text {
                        id: segText
                        anchors.centerIn: parent
                        text: seg.modelData.t
                        color: seg.sel ? panel.activeOnAccent : panel.t.ink
                        font.family: panel.t.font
                        font.pixelSize: panel.fsDesc
                        font.weight: seg.sel ? Font.DemiBold : Font.Normal
                    }
                    MouseArea { id: segArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sg.picked(seg.modelData.v) }
                }
            }
        }
    }

    component Field: B.TextField {
        id: fld
        implicitHeight: 38
        leftPadding: 14
        rightPadding: 14
        color: panel.t.ink
        placeholderTextColor: panel.t.inkFaint
        selectionColor: Qt.rgba(panel.t.accent.r, panel.t.accent.g, panel.t.accent.b, 0.45)
        selectedTextColor: panel.t.ink
        selectByMouse: true
        activeFocusOnTab: true
        font.family: panel.t.font
        font.pixelSize: panel.fsLabel
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            propagateComposedEvents: true
            onPressed: mouse => { fld.forceActiveFocus(); mouse.accepted = false; }
        }
        background: Rectangle {
            radius: 10
            color: Qt.rgba(1, 1, 1, 0.06)
            border.width: 1
            border.color: fld.activeFocus ? panel.t.accent : Qt.rgba(1, 1, 1, 0.08)
            Behavior on border.color { ColorAnimation { duration: 120 } }
        }
    }

    component RoundIcon: Rectangle {
        id: ri
        property string icon
        property color iconColor: panel.t.inkDim
        signal clicked
        width: 34
        height: 34
        radius: 17
        color: riArea.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
        Behavior on color { ColorAnimation { duration: 120 } }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: 16
            height: 16
            source: ri.icon
            color: ri.iconColor
            isMask: true
        }
        MouseArea { id: riArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ri.clicked() }
    }

    component PositionPicker: Item {
        id: pp
        property string key
        readonly property string value: panel.cfg[key] || "livre"
        Layout.fillWidth: true
        implicitHeight: 132

        Rectangle {
            id: screenMini
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 176
            height: 100
            radius: 10
            color: Qt.rgba(0, 0, 0, 0.28)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.08)
            Grid {
                anchors.fill: parent
                anchors.margins: 6
                columns: 3
                Repeater {
                    model: ["topo-esquerda", "topo-centro", "topo-direita", "meio-esquerda", "centro", "meio-direita", "baixo-esquerda", "baixo-centro", "baixo-direita"]
                    delegate: Item {
                        id: cell
                        required property string modelData
                        readonly property bool sel: pp.value === modelData
                        width: (176 - 12) / 3
                        height: (100 - 12) / 3
                        Rectangle {
                            anchors.centerIn: parent
                            width: cell.sel ? 30 : 22
                            height: cell.sel ? 10 : 6
                            radius: height / 2
                            color: cell.sel ? panel.t.accent : (cellArea.containsMouse ? Qt.rgba(1, 1, 1, 0.5) : Qt.rgba(1, 1, 1, 0.2))
                            Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }
                        MouseArea { id: cellArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: panel.set(pp.key, cell.modelData) }
                    }
                }
            }
        }
        Column {
            anchors.left: screenMini.right
            anchors.leftMargin: 20
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12
            Text {
                width: parent.width
                text: pp.value === "livre" ? "Posição livre" : "Posição fixa"
                color: panel.t.ink
                font.family: panel.t.font
                font.pixelSize: panel.fsLabel
                font.weight: Font.Medium
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                lineHeight: 1.25
                text: pp.value === "livre" ? "Fica onde você soltar ao arrastar." : "Clique num ponto da grade ou escolha livre."
                color: panel.t.inkDim
                font.family: panel.t.font
                font.pixelSize: panel.fsDesc
            }
            Row {
                spacing: 8
                Pill { text: "Livre"; accent: pp.value === "livre"; onClicked: panel.set(pp.key, "livre") }
                Pill { text: "Organizar"; onClicked: { panel.set(pp.key, "livre"); panel.editRequested(); } }
            }
        }
    }

    // ---------- editor de faixa ----------
    Item {
        id: editor
        anchors.fill: parent
        z: 50
        visible: opacity > 0
        opacity: open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }

        property bool open: false
        property bool busy: false
        property bool search: true
        property string path: ""
        property string fileName: ""
        property string list: ""
        property string msg: ""

        function openFor(t) {
            path = t.path;
            fileName = t.name;
            list = t.list;
            msg = "";
            busy = false;
            search = true;
            fTitle.text = t.title;
            fArtist.text = t.artist;
            fAlbum.text = t.album;
            open = true;
            fTitle.forceActiveFocus();
        }
        function save() {
            if (busy || fTitle.text.trim() === "" || fArtist.text.trim() === "")
                return;
            busy = true;
            msg = search ? "Salvando e buscando a capa oficial…" : "Salvando…";
            panel.host.editTrack(path, { title: fTitle.text, artist: fArtist.text, album: fAlbum.text, list: list, search: search }, r => {
                busy = false;
                if (r.ok) {
                    open = false;
                    panel.host.organizeStatus = r.mensagem || "";
                } else {
                    msg = r.erro || "Não foi possível salvar";
                }
            });
        }

        Rectangle {
            anchors.fill: parent
            radius: panel.radius
            color: Qt.rgba(0.01, 0.015, 0.03, 0.72)
            MouseArea { anchors.fill: parent; onClicked: if (!editor.busy) editor.open = false }
        }
        Rectangle {
            id: card
            anchors.centerIn: parent
            width: 460
            height: cardCol.implicitHeight + 40
            radius: 18
            color: Qt.rgba(0.06, 0.08, 0.13, 0.98)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)
            MouseArea { anchors.fill: parent }
            Keys.onEscapePressed: if (!editor.busy) editor.open = false

            ColumnLayout {
                id: cardCol
                x: 24
                y: 20
                width: parent.width - 48
                spacing: 14

                Column {
                    Layout.fillWidth: true
                    spacing: 3
                    Text { text: "Editar faixa"; color: panel.t.ink; font.family: panel.t.font; font.pixelSize: 17; font.weight: Font.DemiBold }
                    Text {
                        width: parent.width
                        text: editor.fileName
                        elide: Text.ElideMiddle
                        color: panel.t.inkFaint
                        font.family: panel.t.font
                        font.pixelSize: panel.fsSmall
                    }
                }
                Column {
                    Layout.fillWidth: true
                    spacing: 6
                    Text { text: "Título"; color: panel.t.inkDim; font.family: panel.t.font; font.pixelSize: panel.fsSmall; font.weight: Font.Medium }
                    Field { id: fTitle; width: parent.width; KeyNavigation.tab: fArtist; onAccepted: fArtist.forceActiveFocus() }
                }
                Column {
                    Layout.fillWidth: true
                    spacing: 6
                    Text { text: "Artista ou banda"; color: panel.t.inkDim; font.family: panel.t.font; font.pixelSize: panel.fsSmall; font.weight: Font.Medium }
                    Field { id: fArtist; width: parent.width; KeyNavigation.tab: fAlbum; onAccepted: fAlbum.forceActiveFocus() }
                }
                Column {
                    Layout.fillWidth: true
                    spacing: 6
                    Text { text: "Álbum (opcional)"; color: panel.t.inkDim; font.family: panel.t.font; font.pixelSize: panel.fsSmall; font.weight: Font.Medium }
                    Field { id: fAlbum; width: parent.width; placeholderText: "Deixe vazio para descobrir automaticamente"; onAccepted: editor.save() }
                }
                Column {
                    Layout.fillWidth: true
                    spacing: 8
                    Text { text: "Playlist"; color: panel.t.inkDim; font.family: panel.t.font; font.pixelSize: panel.fsSmall; font.weight: Font.Medium }
                    Flow {
                        width: parent.width
                        spacing: 8
                        Pill { text: "Nenhuma"; accent: editor.list === ""; onClicked: editor.list = "" }
                        Repeater {
                            model: panel.host.playlistInfo
                            delegate: Pill {
                                required property var modelData
                                text: modelData.name
                                accent: editor.list === modelData.name
                                onClicked: editor.list = modelData.name
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    Text {
                        Layout.fillWidth: true
                        text: "Buscar a capa oficial ao salvar"
                        color: panel.t.ink
                        font.family: panel.t.font
                        font.pixelSize: panel.fsLabel
                        elide: Text.ElideRight
                    }
                    Toggle { checked: editor.search; onToggled: v => editor.search = v }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text {
                        Layout.fillWidth: true
                        text: editor.msg
                        elide: Text.ElideRight
                        color: editor.busy ? panel.t.inkDim : "#ff9a8a"
                        font.family: panel.t.font
                        font.pixelSize: panel.fsSmall
                    }
                    Pill { text: "Cancelar"; enabled: !editor.busy; onClicked: editor.open = false }
                    Pill {
                        text: editor.busy ? "Salvando…" : "Salvar"
                        accent: true
                        enabled: !editor.busy && fTitle.text.trim() !== "" && fArtist.text.trim() !== ""
                        opacity: enabled ? 1 : 0.45
                        onClicked: editor.save()
                    }
                }
            }
        }
    }

    // ---------- diálogos ----------
    FolderDialog {
        id: folderDialog
        title: "Escolha a pasta de músicas"
        currentFolder: panel.cfg.MusicFolder
        onAccepted: panel.set("MusicFolder", selectedFolder.toString())
    }
    FileDialog {
        id: pomoImportDialog
        title: "Escolha o arquivo do Pomofocus (CSV ou JSON)"
        nameFilters: ["Histórico (*.csv *.json)", "Todos os arquivos (*)"]
        onAccepted: panel.host.pomoImportFile(decodeURIComponent(selectedFile.toString().replace("file://", "")))
    }
    FileDialog {
        id: videoDialog
        property string targetKey: "VideoUrl"
        property string targetPlaylist: ""
        title: "Escolha o vídeo de fundo"
        nameFilters: ["Vídeos (*.mp4 *.webm *.mkv *.mov)", "Todos os arquivos (*)"]
        onAccepted: {
            if (targetPlaylist !== "")
                panel.host.setPlaylistVideo(targetPlaylist, selectedFile.toString());
            else
                panel.set(targetKey, selectedFile.toString());
        }
    }
}
