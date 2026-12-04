/*
 * Cartão arquitetural de desempenho (380 px, simétrico ao player):
 * - Cabeçalho com ícone em destaque, tempo ligado, bateria e atalho para o Monitor do Sistema
 * - 3 blocos principais lado a lado: CPU, GPU e Memória
 * - Bloco agrupado: Swap/ZRAM e Disco
 */
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Movable {
    id: sw

    keyX: "StatsX"
    keyY: "StatsY"
    label: "Desempenho"

    readonly property var cfg: host.cfg
    readonly property var t: host.theme
    readonly property var s: host.stats
    readonly property bool compact: cfg.StatsStyle === "compacto"

    readonly property bool hiddenByFocus: host.focusMode && !!cfg.FocusHidePlayer && !host.editMode
    opacity: hiddenByFocus ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    visible: !!cfg.ShowStats && opacity > 0.005

    width: compact ? 290 : 380
    height: card.height

    function barColor(pct, temp) {
        if (pct >= 93 || temp >= 92) return "#ff7a7a";
        if (pct >= 85 || temp >= 82) return "#ffb37a";
        return t.accent;
    }

    // dica flutuante ao passar o mouse no atalho do Monitor do Sistema
    Rectangle {
        id: monTip
        readonly property bool active: (titleArea.containsMouse || monArea.containsMouse) && !sw.host.editMode
        property bool armed: false
        onActiveChanged: { if (active) tipDelay.restart(); else { tipDelay.stop(); armed = false; } }
        Timer { id: tipDelay; interval: 280; onTriggered: monTip.armed = true }

        z: 1000
        x: titleArea.containsMouse ? 0 : Math.max(0, sw.width - width)
        y: -height - 8 + (armed ? 0 : 4)
        Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        opacity: armed ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 130 } }
        width: tipCol.implicitWidth + 22
        height: tipCol.implicitHeight + 14
        radius: 10
        color: Qt.rgba(0.03, 0.045, 0.08, 0.96)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.10)

        Column {
            id: tipCol
            anchors.centerIn: parent
            spacing: 2
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Abrir Monitor do Sistema"
                color: sw.t.ink
                font.family: sw.t.font
                font.pixelSize: 12
                font.weight: Font.Medium
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Processos, rede e sensores"
                color: sw.t.inkDim
                font.family: sw.t.font
                font.pixelSize: 11
            }
        }
    }

    Rectangle {
        id: card
        width: parent.width
        height: col.implicitHeight + (sw.compact ? 28 : 34)
        radius: sw.t.radius
        color: sw.t.glass
        border.width: 1
        border.color: sw.t.edge

        // reflexo sutil na borda superior para acabamento de vidro
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 1
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.11) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: sw.compact ? 14 : 17
            spacing: sw.compact ? 10 : 12

            // ----- cabeçalho -----
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    id: titleTrigger
                    Layout.preferredWidth: titleRow.implicitWidth + 6
                    Layout.preferredHeight: 28
                    radius: 8
                    color: titleArea.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Row {
                        id: titleRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 28
                            height: 28
                            radius: 8
                            color: Qt.rgba(sw.t.accent.r, sw.t.accent.g, sw.t.accent.b, 0.14)
                            border.width: 1
                            border.color: Qt.rgba(sw.t.accent.r, sw.t.accent.g, sw.t.accent.b, 0.25)
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 18
                                height: 18
                                source: "speedometer-symbolic"
                                color: sw.t.accent
                                isMask: true
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Desempenho"
                            color: sw.t.ink
                            font.family: sw.t.font
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: titleArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !sw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sw.host.openSystemMonitor()
                    }
                }

                Item { Layout.fillWidth: true }

                Text {
                    visible: sw.s.uptimeText !== ""
                    text: sw.s.uptimeText
                    color: sw.t.inkDim
                    font.family: sw.t.font
                    font.pixelSize: 11
                    font.features: { "tnum": 1 }
                }

                Rectangle {
                    id: batPill
                    visible: sw.s.bat !== null && sw.s.bat >= 0
                    Layout.preferredWidth: batRow.implicitWidth + 14
                    Layout.preferredHeight: 20
                    radius: 10
                    color: Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.08)
                    readonly property bool low: sw.s.batStatus === "Discharging" && sw.s.bat <= 20
                    Row {
                        id: batRow
                        anchors.centerIn: parent
                        spacing: 4
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12; height: 12
                            source: sw.s.batStatus === "Charging" ? "battery-good-charging-symbolic" : "battery-good-symbolic"
                            color: batPill.low ? "#ffb37a" : sw.t.inkDim
                            isMask: true
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: (sw.s.bat ?? 0) + "%"
                            color: batPill.low ? "#ffb37a" : sw.t.ink
                            font.family: sw.t.font
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                        }
                    }
                }

                Rectangle {
                    id: monBtn
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: 13
                    color: monArea.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        source: "external-link-symbolic"
                        color: monArea.containsMouse ? sw.t.accent : sw.t.inkDim
                        isMask: true
                    }
                    MouseArea {
                        id: monArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !sw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sw.host.openSystemMonitor()
                    }
                }
            }

            // ----- blocos principais: CPU, GPU e Memória lado a lado -----
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                HeroTile {
                    title: "CPU"
                    pct: sw.s.cpu
                    badge: sw.s.cpuTemp !== null ? (sw.s.cpuTemp + "°C") : ""
                    badgeWarm: (sw.s.cpuTemp ?? 0) >= 82
                    subtitle: sw.s.cpuGhz !== null ? (sw.host.fmtGb(sw.s.cpuGhz) + " GHz") : "Processador"
                    fillColor: sw.barColor(sw.s.cpu, sw.s.cpuTemp ?? 0)
                }

                HeroTile {
                    visible: sw.s.gpu !== null
                    title: "GPU"
                    pct: sw.s.gpu ?? 0
                    badge: ""
                    badgeWarm: false
                    subtitle: sw.s.gpuMhz !== null ? (sw.s.gpuMhz + " MHz") : "Gráficos"
                    fillColor: sw.barColor(sw.s.gpu ?? 0, 0)
                }

                HeroTile {
                    title: "MEMÓRIA"
                    pct: sw.s.ram
                    badge: ""
                    badgeWarm: false
                    subtitle: sw.s.ramTotalGb > 0
                        ? (`${sw.host.fmtGb(sw.s.ramUsedGb)}/${sw.host.fmtGb(sw.s.ramTotalGb)} GB`)
                        : "RAM"
                    fillColor: sw.barColor(sw.s.ram, 0)
                }
            }

            // ----- bloco agrupado: Swap/ZRAM e Disco -----
            Rectangle {
                visible: !sw.compact
                Layout.fillWidth: true
                Layout.preferredHeight: secCol.implicitHeight + 20
                radius: 13
                color: Qt.rgba(1, 1, 1, 0.026)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.055)

                ColumnLayout {
                    id: secCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 11
                    spacing: 8

                    SecondaryRow {
                        visible: sw.s.swapTotalGb > 0
                        title: "Swap"
                        tag: sw.s.swapZram ? "ZRAM" : ""
                        detail: `${sw.host.fmtGb(sw.s.swapUsedGb)} / ${sw.host.fmtGb(sw.s.swapTotalGb)} GB`
                        pct: sw.s.swap
                        fillColor: sw.barColor(sw.s.swap, 0)
                    }

                    Rectangle {
                        visible: sw.s.swapTotalGb > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Qt.rgba(1, 1, 1, 0.055)
                    }

                    SecondaryRow {
                        title: "Disco"
                        tag: ""
                        detail: sw.s.diskFreeGb > 0
                            ? (`${sw.s.diskFreeGb} GB livres` + (sw.s.diskTemp !== null ? ` · ${sw.s.diskTemp}°C` : ""))
                            : ""
                        pct: sw.s.disk
                        fillColor: sw.barColor(sw.s.disk, sw.s.diskTemp ?? 0)
                    }
                }
            }
        }
    }

    component HeroTile: Rectangle {
        id: ht
        property string title
        property int pct: 0
        property string badge: ""
        property bool badgeWarm: false
        property string subtitle: ""
        property color fillColor: sw.t.accent

        Layout.fillWidth: true
        Layout.preferredHeight: htCol.implicitHeight + 20
        radius: 13
        color: Qt.rgba(1, 1, 1, 0.036)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.06)

        ColumnLayout {
            id: htCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 3

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    text: ht.title
                    color: sw.t.inkDim
                    font.family: sw.t.font
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.7
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: ht.badge !== ""
                    text: ht.badge
                    color: ht.badgeWarm ? "#ffb37a" : sw.t.inkDim
                    font.family: sw.t.font
                    font.pixelSize: 10
                    font.weight: ht.badgeWarm ? Font.Medium : Font.Normal
                    font.features: { "tnum": 1 }
                }
            }

            Text {
                text: ht.pct + "%"
                color: sw.t.ink
                font.family: sw.t.font
                font.pixelSize: 22
                font.weight: Font.DemiBold
                font.letterSpacing: -0.5
                font.features: { "tnum": 1 }
            }

            Text {
                Layout.fillWidth: true
                text: ht.subtitle
                elide: Text.ElideRight
                color: sw.t.inkDim
                font.family: sw.t.font
                font.pixelSize: 11
                font.features: { "tnum": 1 }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 4
                Layout.preferredHeight: 4
                radius: 2
                color: Qt.rgba(1, 1, 1, 0.10)
                Rectangle {
                    readonly property real clamped: Math.max(0, Math.min(1, ht.pct / 100))
                    width: ht.pct > 0 ? Math.max(height, parent.width * clamped) : 0
                    Behavior on width { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                    height: parent.height
                    radius: parent.radius
                    color: ht.fillColor
                    Behavior on color { ColorAnimation { duration: 300 } }
                }
            }
        }
    }

    component SecondaryRow: ColumnLayout {
        id: sr
        property string title
        property string tag: ""
        property string detail: ""
        property int pct: 0
        property color fillColor: sw.t.accent

        Layout.fillWidth: true
        spacing: 5

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Text {
                text: sr.title
                color: Qt.rgba(0.93, 0.95, 0.98, 0.86)
                font.family: sw.t.font
                font.pixelSize: 12
                font.weight: Font.Medium
            }
            Rectangle {
                visible: sr.tag !== ""
                Layout.preferredWidth: tagTxt.implicitWidth + 10
                Layout.preferredHeight: 16
                radius: 4
                color: Qt.rgba(1, 1, 1, 0.07)
                Text {
                    id: tagTxt
                    anchors.centerIn: parent
                    text: sr.tag
                    color: sw.t.inkDim
                    font.family: sw.t.font
                    font.pixelSize: 9
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.4
                }
            }
            Item { Layout.fillWidth: true }
            Text {
                visible: sr.detail !== ""
                text: sr.detail
                color: sw.t.inkDim
                font.family: sw.t.font
                font.pixelSize: 11
                font.features: { "tnum": 1 }
            }
            Text {
                Layout.minimumWidth: 32
                horizontalAlignment: Text.AlignRight
                text: sr.pct + "%"
                color: sw.t.ink
                font.family: sw.t.font
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 4
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.10)
            Rectangle {
                readonly property real clamped: Math.max(0, Math.min(1, sr.pct / 100))
                width: sr.pct > 0 ? Math.max(height, parent.width * clamped) : 0
                Behavior on width { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                height: parent.height
                radius: parent.radius
                color: sr.fillColor
                Behavior on color { ColorAnimation { duration: 300 } }
            }
        }
    }
}
