// Efeitos sobre o vídeo, todos leves: imagens pequenas esticadas/repetidas e partículas na GPU.
import QtQuick
import QtQuick.Particles
import QtQuick.Shapes

Item {
    id: root
    required property var cfg
    // falso quando a área de trabalho está coberta: as animações param
    property bool animate: true
    // sinal de graves (0..1) vindo do player, cor atual e modo foco
    property real bassLevel: 0
    property color accentColor: "#7fc4ff"
    property bool focusMode: false

    property real smoothBass: bassLevel
    Behavior on smoothBass { NumberAnimation { duration: 95; easing.type: Easing.OutQuad } }

    readonly property bool reactActive: !!cfg.MusicReactive && animate && !focusMode && smoothBass > 0.005
    readonly property string reactMode: cfg.MusicReactiveMode || "teclado"
    readonly property bool reactKeyboard: reactActive && (reactMode === "teclado" || reactMode === "ambos")
    readonly property bool reactAmbient: reactActive && (reactMode === "ambiente" || reactMode === "ambos")
    readonly property real reactStr: cfg.MusicReactiveStrength ?? 0.55

    // ---------- cor conforme a hora do dia ----------
    property int hour: new Date().getHours()
    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: root.hour = new Date().getHours()
    }
    function tintFor(h) {
        if (h >= 5 && h < 8) return Qt.rgba(1.0, 0.59, 0.31, 0.10);   // amanhecer
        if (h >= 8 && h < 17) return Qt.rgba(0, 0, 0, 0);             // dia
        if (h >= 17 && h < 20) return Qt.rgba(0.78, 0.35, 0.59, 0.10); // fim de tarde
        return Qt.rgba(0.12, 0.20, 0.47, 0.16);                        // noite
    }
    Rectangle {
        anchors.fill: parent
        visible: root.cfg.TimeTint
        color: root.tintFor(root.hour)
        opacity: root.cfg.TintStrength
        Behavior on color { ColorAnimation { duration: 4000 } }
    }

    // ---------- luz reagindo à música (teclado RGB e brilho do monitor) ----------
    Shape {
        x: root.width * 0.77
        y: root.height * 0.56
        width: root.width * 0.26
        height: root.height * 0.19
        rotation: -11
        visible: opacity > 0.002
        opacity: root.reactKeyboard ? Math.min(0.28, root.smoothBass * root.reactStr * 0.26) : 0
        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: root.width * 0.13
                centerY: root.height * 0.095
                centerRadius: root.width * 0.14
                focalX: root.width * 0.13
                focalY: root.height * 0.095
                GradientStop { position: 0.0; color: root.accentColor }
                GradientStop { position: 0.55; color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.35) }
                GradientStop { position: 1.0; color: "transparent" }
            }
            PathRectangle { x: 0; y: 0; width: root.width * 0.26; height: root.height * 0.19 }
        }
    }

    Shape {
        x: root.width * 0.70
        y: root.height * 0.08
        width: root.width * 0.28
        height: root.height * 0.54
        visible: opacity > 0.002
        opacity: root.reactKeyboard ? Math.min(0.16, root.smoothBass * root.reactStr * 0.14) : 0
        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: root.width * 0.22
                centerY: root.height * 0.26
                centerRadius: root.width * 0.25
                focalX: root.width * 0.22
                focalY: root.height * 0.26
                GradientStop { position: 0.0; color: root.accentColor }
                GradientStop { position: 0.6; color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.25) }
                GradientStop { position: 1.0; color: "transparent" }
            }
            PathRectangle { x: 0; y: 0; width: root.width * 0.28; height: root.height * 0.54 }
        }
    }

    // ---------- luz ambiente suave reagindo ao grave ----------
    Shape {
        anchors.fill: parent
        visible: opacity > 0.002
        opacity: root.reactAmbient ? Math.min(0.08, root.smoothBass * root.reactStr * 0.08) : 0
        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: root.width * 0.85
                centerY: root.height * 0.75
                centerRadius: root.width * 0.65
                focalX: root.width * 0.85
                focalY: root.height * 0.75
                GradientStop { position: 0.0; color: root.accentColor }
                GradientStop { position: 1.0; color: "transparent" }
            }
            PathRectangle { x: 0; y: 0; width: root.width; height: root.height }
        }
    }

    // ---------- chuva (só existe quando ligada) ----------
    Loader {
        anchors.fill: parent
        active: root.cfg.Rain
        sourceComponent: Item {
            ParticleSystem {
                id: rainSystem
                paused: !root.animate || root.focusMode
            }
            ImageParticle {
                system: rainSystem
                source: "../images/gota.png"
                alpha: 0.35
                alphaVariation: 0.25
                rotation: 8
                autoRotation: false
            }
            Emitter {
                system: rainSystem
                width: root.width * 1.2
                x: -root.width * 0.05
                y: -60
                height: 1
                emitRate: root.cfg.RainAmount
                lifeSpan: 1600
                size: 30
                sizeVariation: 14
                velocity: PointDirection {
                    x: -110
                    y: 900
                    yVariation: 200
                }
            }
        }
    }

    // ---------- vinheta ----------
    Image {
        anchors.fill: parent
        visible: root.cfg.Vignette
        source: "../images/vinheta.png"
        smooth: true
        opacity: root.cfg.VignetteStrength * (root.reactAmbient ? Math.max(0.55, 1 - root.smoothBass * 0.16 * root.reactStr) : 1)
    }

    // ---------- grão de filme (só existe quando ligado) ----------
    Loader {
        anchors.fill: parent
        active: root.cfg.Grain
        sourceComponent: Item {
            clip: true
            opacity: root.cfg.GrainStrength
            Image {
                id: grain
                x: -128
                y: -128
                width: parent.width + 256
                height: parent.height + 256
                source: "../images/grao.png"
                fillMode: Image.Tile
                smooth: false
            }
            Timer {
                interval: 100 // 10 quadros por segundo bastam para o grão
                running: root.animate && !root.focusMode
                repeat: true
                onTriggered: {
                    grain.x = -Math.floor(Math.random() * 256);
                    grain.y = -Math.floor(Math.random() * 256);
                }
            }
        }
    }

    // ---------- escurecimento e vinheta sutil do modo foco ----------
    Rectangle {
        anchors.fill: parent
        color: "#03050a"
        visible: opacity > 0.002
        opacity: root.focusMode ? (root.cfg.FocusDim ?? 0.42) : 0
        Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.InOutCubic } }
    }
    Shape {
        anchors.fill: parent
        visible: opacity > 0.002
        opacity: root.focusMode ? 0.52 : 0
        Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.InOutCubic } }
        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: root.width * 0.5
                centerY: root.height * 0.45
                centerRadius: Math.max(root.width, root.height) * 0.68
                focalX: root.width * 0.5
                focalY: root.height * 0.45
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.65; color: Qt.rgba(0.02, 0.02, 0.04, 0.25) }
                GradientStop { position: 1.0; color: Qt.rgba(0.01, 0.01, 0.02, 0.72) }
            }
            PathRectangle { x: 0; y: 0; width: root.width; height: root.height }
        }
    }
}
