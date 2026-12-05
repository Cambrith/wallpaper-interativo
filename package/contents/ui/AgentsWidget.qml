/*
 * Estúdio Pixel-Art dos Agentes de IA (380 px, simétrico ao player e ao desempenho):
 * - Palco retrô 16-bit com mascotes animados conforme o estado real de cada agente ativo
 * - Mostra somente agentes em uso no momento, sem repetição e sem daemons dormentes
 */
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Movable {
    id: aw

    keyX: "AgentsX"
    keyY: "AgentsY"
    label: "Agentes de IA"

    readonly property var cfg: host.cfg
    readonly property var t: host.theme
    readonly property var list: Array.isArray(host.agentsList) ? host.agentsList : []
    readonly property var visibleList: list.slice(0, 4)

    readonly property bool hiddenByFocus: host.focusMode && !!cfg.FocusHidePlayer && !host.editMode
    readonly property bool hiddenByIdle: !!cfg.AgentsHideWhenIdle && list.length === 0 && !host.editMode
    opacity: (hiddenByFocus || hiddenByIdle) ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    visible: !!cfg.ShowAgents && opacity > 0.005

    width: 380
    height: card.height

    property int animTick: 0
    property string expandedKey: ""

    Timer {
        id: animTimer
        interval: 380
        repeat: true
        running: aw.visible && aw.visibleList.length > 0 && !!aw.host.wallpaper.desktopVisible && !aw.host.focusMode
        onTriggered: aw.animTick = (aw.animTick + 1) % 64
    }

    function stateColor(st) {
        if (st === "wait") return "#fbbf24";
        if (st === "edit") return "#4ade80";
        if (st === "read") return "#60a5fa";
        if (st === "run") return aw.t.accent;
        if (st === "think") return "#c084fc";
        return aw.t.inkDim;
    }

    function mascotSource(mascot, st, tick) {
        const known = ["claude", "antigravity", "nod", "minerva_dev", "minerva", "codex", "gemini", "generic"];
        const name = known.indexOf(mascot) >= 0 ? mascot : "generic";
        let pose = "idle";
        if (st === "edit" || st === "read" || st === "run" || st === "think") {
            pose = (tick % 2 === 0) ? "work1" : "work2";
        } else if (st === "idle") {
            pose = (tick % 2 === 0) ? "walk1" : "walk2";
        }
        return `../assets/agents/${name}_${pose}.png`;
    }

    Rectangle {
        id: card
        width: parent.width
        height: col.implicitHeight + 28
        radius: aw.t.radius
        color: aw.t.glass
        border.width: 1
        border.color: aw.t.edge

        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 10

            // cabeçalho
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Kirigami.Icon {
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16
                    source: "code-context"
                    isMask: true
                    color: aw.host.agentsWaiting > 0 ? "#fbbf24" : aw.t.accent
                }

                Text {
                    Layout.fillWidth: true
                    text: "Agentes de IA"
                    color: aw.t.ink
                    font.family: aw.t.font
                    font.pixelSize: 13
                    font.weight: Font.Medium
                }

                Rectangle {
                    Layout.preferredWidth: badgeTxt.implicitWidth + 14
                    Layout.preferredHeight: 20
                    radius: 10
                    color: aw.host.agentsWaiting > 0
                        ? Qt.rgba(0.98, 0.75, 0.14, 0.16)
                        : Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    border.color: aw.host.agentsWaiting > 0
                        ? Qt.rgba(0.98, 0.75, 0.14, 0.45)
                        : Qt.rgba(1, 1, 1, 0.08)

                    Text {
                        id: badgeTxt
                        anchors.centerIn: parent
                        text: {
                            if (aw.host.agentsWaiting > 0)
                                return `${aw.host.agentsWaiting} aguardando`;
                            if (aw.list.length === 0)
                                return "Livre";
                            return aw.list.length === 1 ? "1 ativo" : `${aw.list.length} ativos`;
                        }
                        color: aw.host.agentsWaiting > 0 ? "#fbbf24" : aw.t.inkDim
                        font.family: aw.t.font
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                    }
                }
            }

            // palco pixel-art retrô (180x68 nativo exibido com escala inteira 2x)
            Rectangle {
                id: stage
                Layout.fillWidth: true
                Layout.preferredHeight: 136
                radius: 12
                clip: true
                color: "#090e18"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.08)

                readonly property real bgScale: height / 68.0
                readonly property real bgOffX: (width - 180 * bgScale) / 2.0
                readonly property var deskCenters: [50, 82, 114, 146]

                Image {
                    anchors.fill: parent
                    source: "../assets/agents/studio_bg.png"
                    smooth: false
                    fillMode: Image.PreserveAspectCrop
                }

                // brilho colorido nos monitores das estações em uso
                Repeater {
                    model: aw.visibleList
                    delegate: Rectangle {
                        required property int index
                        required property var modelData
                        readonly property bool busy: modelData.state !== "idle"
                        readonly property real cx: stage.bgOffX + stage.deskCenters[index] * stage.bgScale
                        x: Math.round(cx - 5 * stage.bgScale)
                        y: Math.round(28 * stage.bgScale)
                        width: Math.round(10 * stage.bgScale)
                        height: Math.round(6 * stage.bgScale)
                        visible: busy
                        color: aw.stateColor(modelData.state)
                        opacity: (aw.animTick % 2 === 0) ? 0.48 : 0.72
                    }
                }

                // mascotes animados no palco
                Repeater {
                    model: aw.visibleList
                    delegate: Item {
                        id: actor
                        required property int index
                        required property var modelData

                        readonly property string st: modelData.state || "idle"
                        readonly property bool isWorking: st !== "idle"
                        readonly property real deskX: stage.bgOffX + stage.deskCenters[index] * stage.bgScale

                        // quando ocioso, caminha entre sua mesa e o cantinho do café
                        readonly property real walkSpan: Math.max(20, deskX - (stage.bgOffX + 26 * stage.bgScale))
                        readonly property real phaseRaw: ((aw.animTick + index * 7) % 16) / 16.0
                        readonly property real pingPong: phaseRaw <= 0.5 ? (phaseRaw * 2.0) : (2.0 - phaseRaw * 2.0)
                        readonly property bool walkingLeft: phaseRaw > 0.5

                        x: Math.round((isWorking ? deskX : (stage.bgOffX + 26 * stage.bgScale + walkSpan * pingPong)) - 16)
                        y: Math.round((isWorking ? 34 : 38) * stage.bgScale - (st === "wait" && aw.animTick % 2 === 1 ? 3 : 0))
                        width: 32
                        height: 32

                        Behavior on x { NumberAnimation { duration: 360; easing.type: Easing.Linear } }
                        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutQuad } }

                        Image {
                            anchors.fill: parent
                            source: aw.mascotSource(actor.modelData.mascot, actor.st, aw.animTick + actor.index)
                            smooth: false
                            mirror: !actor.isWorking && actor.walkingLeft
                        }

                        // mini ajudante para subagentes em paralelo
                        Image {
                            visible: (actor.modelData.subagents || 0) > 0
                            width: 20
                            height: 20
                            x: 24
                            y: 12 + (aw.animTick % 2 === 0 ? 0 : -2)
                            source: "../assets/agents/helper.png"
                            smooth: false
                        }

                        // balão de atenção (!) ou pensando (…)
                        Rectangle {
                            visible: actor.st === "wait" || actor.st === "think"
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: -15
                            width: bubbleTxt.implicitWidth + 10
                            height: 15
                            radius: 5
                            color: actor.st === "wait" ? "#fbbf24" : Qt.rgba(0.08, 0.12, 0.22, 0.92)
                            border.width: 1
                            border.color: actor.st === "wait" ? "#fef08a" : Qt.rgba(0.75, 0.52, 0.99, 0.55)
                            opacity: actor.st === "wait" ? (aw.animTick % 2 === 0 ? 1.0 : 0.72) : 0.95

                            Text {
                                id: bubbleTxt
                                anchors.centerIn: parent
                                text: actor.st === "wait" ? "!" : (aw.animTick % 3 === 0 ? "·" : (aw.animTick % 3 === 1 ? "··" : "···"))
                                color: actor.st === "wait" ? "#111827" : "#e9d5ff"
                                font.family: aw.t.font
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: aw.expandedKey = (aw.expandedKey === actor.modelData.key) ? "" : actor.modelData.key
                        }
                    }
                }

                // legenda sutil quando nenhum agente está aberto
                Rectangle {
                    visible: aw.visibleList.length === 0
                    anchors.centerIn: parent
                    width: emptyTxt.implicitWidth + 24
                    height: 28
                    radius: 14
                    color: Qt.rgba(0.04, 0.06, 0.10, 0.78)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.08)

                    Text {
                        id: emptyTxt
                        anchors.centerIn: parent
                        text: "Nenhum agente em uso agora"
                        color: aw.t.inkDim
                        font.family: aw.t.font
                        font.pixelSize: 11
                    }
                }
            }

            // lista enxuta dos agentes ativos no momento
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                visible: aw.visibleList.length > 0

                Repeater {
                    model: aw.visibleList
                    delegate: Rectangle {
                        id: rowCard
                        required property var modelData
                        readonly property bool expanded: aw.expandedKey === modelData.key
                        readonly property color stCol: aw.stateColor(modelData.state)

                        Layout.fillWidth: true
                        Layout.preferredHeight: expanded ? 56 : 28
                        radius: 9
                        color: rowArea.containsMouse || expanded
                            ? Qt.rgba(1, 1, 1, 0.06)
                            : Qt.rgba(1, 1, 1, 0.03)
                        border.width: 1
                        border.color: modelData.state === "wait"
                            ? Qt.rgba(0.98, 0.75, 0.14, 0.35)
                            : Qt.rgba(1, 1, 1, 0.05)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            anchors.topMargin: 5
                            anchors.bottomMargin: 5
                            spacing: 3

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 7

                                Rectangle {
                                    Layout.preferredWidth: 7
                                    Layout.preferredHeight: 7
                                    radius: 4
                                    color: rowCard.stCol
                                }

                                Text {
                                    text: rowCard.modelData.name || ""
                                    color: aw.t.ink
                                    font.family: aw.t.font
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }

                                Text {
                                    text: rowCard.modelData.project ? `· ${rowCard.modelData.project}` : ""
                                    color: aw.t.inkFaint
                                    font.family: aw.t.font
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 110
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignRight
                                    text: rowCard.modelData.task || rowCard.modelData.state_label || ""
                                    color: rowCard.modelData.state === "wait" ? "#fbbf24" : aw.t.inkDim
                                    font.family: aw.t.font
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }

                            Text {
                                visible: rowCard.expanded
                                Layout.fillWidth: true
                                text: {
                                    const subs = Number(rowCard.modelData.subagents || 0);
                                    const subStr = subs > 0 ? ` · ${subs} subagente${subs > 1 ? "s" : ""}` : "";
                                    const up = Number(rowCard.modelData.uptime_min || 0);
                                    const upStr = up > 0 ? ` · ativo há ${up} min` : "";
                                    return `${rowCard.modelData.state_label || "Ativo"}${subStr}${upStr}`;
                                }
                                color: aw.t.inkDim
                                font.family: aw.t.font
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: aw.expandedKey = rowCard.expanded ? "" : rowCard.modelData.key
                        }
                    }
                }
            }
        }
    }
}
