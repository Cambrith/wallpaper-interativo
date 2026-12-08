/*
 * Papel de parede interativo
 *
 * Duas partes:
 *  1. Fundo (este arquivo + Effects.qml): vídeo tocado pelo Qt com decodificação por hardware,
 *     ajustes de imagem em GPU e efeitos leves (vinheta, cor por hora, chuva, grão).
 *  2. Widgets (DesktopLayer.qml): relógio, player e o canto com o painel de ajustes.
 *     O Plasma não entrega o mouse ao papel de parede, então essa camada é criada dentro da
 *     janela da área de trabalho, acima dos ícones, onde recebe cliques e arrastos.
 */
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import QtMultimedia
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.kwindowsystem

WallpaperItem {
    id: main

    readonly property var cfg: main.configuration
    readonly property bool isPreview: false

    readonly property bool effectsActive: cfg.Blur > 0 || cfg.Brightness !== 0 || cfg.Saturation !== 0
    // a área de trabalho está à vista? ("Mostrar área de trabalho" esconde as janelas sem minimizá-las)
    readonly property bool desktopVisible: KWindowSystem.showingDesktop || !windows.coveredExists
    // pausa manual pelo botão do canto (vale até retomar)
    property bool userPausedVideo: false
    readonly property bool videoShouldPlay: !userPausedVideo && (!cfg.PauseWhenMaximized || desktopVisible)

    property int currentHour: new Date().getHours()
    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: main.currentHour = new Date().getHours()
    }
    readonly property string effectiveVideoUrl: {
        const mode = cfg.VideoMode || "unico";
        if (mode === "hora") {
            const h = main.currentHour;
            const pick = (h >= 5 && h < 12) ? cfg.VideoMorning
                       : (h >= 12 && h < 18) ? cfg.VideoAfternoon
                       : cfg.VideoNight;
            if (pick && String(pick).trim() !== "")
                return pick;
        } else if (mode === "playlist") {
            const list = main.widgets ? main.widgets.activeList : "";
            if (list && list !== "__favoritas__") {
                try {
                    const map = JSON.parse(cfg.PlaylistVideos || "{}");
                    if (map[list])
                        return map[list];
                } catch (e) {}
            }
        }
        return cfg.VideoUrl;
    }

    // ---------- vídeo ----------
    // fundo preto só até o primeiro quadro do vídeo (depois seria desenho a mais em tela cheia)
    Rectangle {
        anchors.fill: parent
        color: "black"
        visible: !main.firstFrameShown
    }

    VideoOutput {
        id: videoOutput
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        opacity: main.firstFrameShown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.InOutQuad } }
        // sem ajustes ligados, o vídeo é desenhado direto (sem custo extra)
        layer.enabled: main.effectsActive
        layer.effect: MultiEffect {
            brightness: main.cfg.Brightness
            saturation: main.cfg.Saturation
            blurEnabled: main.cfg.Blur > 0
            blur: main.cfg.Blur
            blurMax: 32
        }
    }

    MediaPlayer {
        id: player
        source: main.effectiveVideoUrl
        videoOutput: videoOutput
        audioOutput: null // o vídeo é sempre mudo
        loops: MediaPlayer.Infinite
        playbackRate: Math.max(main.cfg.PlaybackRate, 0.1)
        // toca até aparecer o primeiro quadro, mesmo que deva ficar pausado (senão a tela fica preta)
        onPositionChanged: if (!main.firstFrameShown && player.position > 0) {
            main.firstFrameShown = true;
            main.updateVideo();
        }
        onSourceChanged: {
            main.firstFrameShown = false;
            play();
        }
        onErrorOccurred: (error, errorString) => console.warn("wallpaper interativo: erro no vídeo:", errorString)
        Component.onCompleted: play()
    }

    property bool firstFrameShown: false

    function updateVideo() {
        if (!firstFrameShown || videoShouldPlay)
            player.play();
        else
            player.pause();
    }
    onVideoShouldPlayChanged: updateVideo()

    // ---------- efeitos ----------
    Effects {
        anchors.fill: parent
        cfg: main.cfg
        animate: main.desktopVisible && !main.userPausedVideo
        bassLevel: main.widgets?.music.bass ?? 0
        accentColor: main.widgets?.playerAccent ?? "#7fc4ff"
        focusMode: main.widgets?.focusMode ?? false
    }

    WindowWatcher {
        id: windows
        screenGeometry: main.parent?.screenGeometry ?? null
    }

    function activateAgentWindow(agentId) {
        return windows.activateAgentWindow(agentId);
    }

    // ---------- ajustes ----------
    // grava um ajuste (vale na hora; o arquivo é gravado logo depois de parar de mexer)
    function setConfig(key, value) {
        if (main.configuration[key] === value)
            return;
        main.configuration[key] = value;
        saveTimer.restart();
    }
    Timer {
        id: saveTimer
        interval: 800
        onTriggered: if (main.configuration.writeConfig) main.configuration.writeConfig()
    }

    // ---------- camada de widgets na janela da área de trabalho ----------
    property var widgets: null
    Component {
        id: layerComponent
        DesktopLayer {
            wallpaper: main
        }
    }
    function createLayer() {
        if (widgets || !main.Window.window)
            return;
        widgets = layerComponent.createObject(main.Window.window.contentItem, {
            z: 100000
        });
        if (!widgets)
            console.warn("wallpaper interativo: não consegui criar a camada de widgets");
    }
    Window.onWindowChanged: Qt.callLater(createLayer)
    Component.onCompleted: Qt.callLater(createLayer)
    Component.onDestruction: if (widgets) widgets.destroy()

    // ---------- menu do botão direito na área de trabalho ----------
    contextualActions: [
        PlasmaCore.Action {
            text: main.widgets?.music.playing ? "Pausar música" : "Tocar música"
            icon.name: main.widgets?.music.playing ? "media-playback-pause" : "media-playback-start"
            onTriggered: main.widgets?.music.command("toggle")
        },
        PlasmaCore.Action {
            text: "Próxima música"
            icon.name: "media-skip-forward"
            onTriggered: main.widgets?.music.command("next")
        },
        PlasmaCore.Action {
            text: main.userPausedVideo ? "Retomar animação" : "Pausar animação"
            icon.name: main.userPausedVideo ? "media-playback-start" : "media-playback-pause"
            onTriggered: main.userPausedVideo = !main.userPausedVideo
        },
        PlasmaCore.Action {
            text: main.widgets?.focusMode ? "Sair do modo foco" : "Modo foco"
            icon.name: main.widgets?.focusMode ? "notifications-disabled-symbolic" : "crosshairs-symbolic"
            onTriggered: if (main.widgets) main.widgets.toggleFocus()
        },
        PlasmaCore.Action {
            text: "Ajustes do papel de parede"
            icon.name: "configure"
            onTriggered: if (main.widgets) main.widgets.openSettings()
        }
    ]
}
