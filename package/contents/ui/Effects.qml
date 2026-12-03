// Efeitos sobre o vídeo, todos leves: imagens pequenas esticadas/repetidas e partículas na GPU.
import QtQuick
import QtQuick.Particles

Item {
    id: root
    required property var cfg
    // falso quando a área de trabalho está coberta: as animações param
    property bool animate: true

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

    // ---------- chuva (só existe quando ligada) ----------
    Loader {
        anchors.fill: parent
        active: root.cfg.Rain
        sourceComponent: Item {
            ParticleSystem {
                id: rainSystem
                paused: !root.animate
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
        opacity: root.cfg.VignetteStrength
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
                running: root.animate
                repeat: true
                onTriggered: {
                    grain.x = -Math.floor(Math.random() * 256);
                    grain.y = -Math.floor(Math.random() * 256);
                }
            }
        }
    }
}
