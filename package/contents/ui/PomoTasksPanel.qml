import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Cartão "Tarefas" do Pomodoro: escolher a tarefa atual, concluir, reordenar e apagar.
// Criar e editar tarefas (texto) fica nos Ajustes, porque o papel de parede não recebe teclado.
ColumnLayout {
    id: panel
    required property var pw
    readonly property var host: pw.host
    readonly property bool isActive: pw.cardMode === "tasks" && !pw.compact
    property string confirmAll: ""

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

    Timer { id: confirmTimer; interval: 3500; onTriggered: panel.confirmAll = "" }

    readonly property int openCount: {
        let n = 0;
        for (const t of host.pomoTasks)
            if (!t.finished) n++;
        return n;
    }
    readonly property int finishedCount: host.pomoTasks.length - openCount

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Rectangle {
            width: 28; height: 28; radius: 14
            color: backArea.containsMouse ? Qt.rgba(0, 0, 0, 0.30) : "transparent"
            Kirigami.Icon {
                anchors.centerIn: parent
                width: 16; height: 16
                source: "go-previous-symbolic"
                color: "#FFFFFF"
                isMask: true
            }
            MouseArea { id: backArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pw.setCardMode("pomodoro") }
        }
        ColumnLayout {
            spacing: 0
            Text {
                text: "Tarefas"
                color: "#FFFFFF"
                font.family: pw.t.font
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }
            Text {
                text: panel.openCount > 0
                    ? `${panel.openCount} ${panel.openCount === 1 ? "aberta" : "abertas"} · ${host.pomoTasksRemaining} ${host.pomoTasksRemaining === 1 ? "pomodoro" : "pomodoros"}`
                    : (host.pomoTasks.length > 0 ? "Tudo concluído" : "Nenhuma tarefa")
                color: host.pomoSoft
                font.family: pw.t.font
                font.pixelSize: 11
            }
        }
        Item { Layout.fillWidth: true }
        PomoButton {
            text: "Adicionar / editar"
            strong: true
            fill: host.pomoColorDeep
            onClicked: host.openPomodoroSettings()
        }
    }

    // previsão de término somando o que falta nas tarefas abertas
    Text {
        Layout.fillWidth: true
        visible: panel.openCount > 0
        text: {
            const end = host.pomoTasksFinishMs();
            if (end <= 0) return "";
            const mins = Math.max(0, Math.round((end - Date.now()) / 60000));
            return `Termina às ${Qt.formatTime(new Date(end), pw.cfg.Clock12h ? "h:mm AP" : "HH:mm")} · ${host.pomoFmtHours(mins)} de trabalho`;
        }
        color: Qt.rgba(1, 0.92, 0.92, 0.85)
        font.family: pw.t.font
        font.pixelSize: 12
        elide: Text.ElideRight
    }

    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: host.pomoTasks.length === 0 ? 72 : Math.min(list.contentHeight, 5 * 42)
        Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        Text {
            anchors.centerIn: parent
            visible: host.pomoTasks.length === 0
            width: parent.width - 20
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "Anote o que vai fazer e quantos pomodoros estima. O foco passa a contar para a tarefa escolhida."
            color: host.pomoSoft
            font.family: pw.t.font
            font.pixelSize: 12
        }

        ListView {
            id: list
            anchors.fill: parent
            clip: true
            spacing: 4
            model: host.pomoTasks
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property bool current: modelData.id === host.pomoCurrentTaskId && !modelData.finished
                property bool askDelete: false
                width: list.width
                height: 38
                radius: 10
                color: current ? Qt.rgba(0, 0, 0, 0.34) : (rowArea.containsMouse ? Qt.rgba(0, 0, 0, 0.20) : Qt.rgba(0, 0, 0, 0.12))
                border.width: current ? 1 : 0
                border.color: host.pomoColorLight
                Behavior on color { ColorAnimation { duration: 120 } }
                Timer { id: askTimer; interval: 3000; onTriggered: row.askDelete = false }

                MouseArea {
                    id: rowArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: row.modelData.finished ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: host.pomoTasksAct({ action: "select", id: row.modelData.id })
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 6
                    spacing: 6
                    Rectangle {
                        Layout.preferredWidth: 22; Layout.preferredHeight: 22
                        radius: 11
                        color: row.modelData.finished ? host.pomoColorLight : "transparent"
                        border.width: 2
                        border.color: row.modelData.finished ? host.pomoColorLight : host.pomoSoft
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: 13; height: 13
                            visible: row.modelData.finished
                            source: "dialog-ok-symbolic"
                            color: "#FFFFFF"
                            isMask: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: host.pomoTasksAct({ action: "toggle", id: row.modelData.id, bottom: pw.cfg.PomodoroTaskCheckBottom !== false })
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: row.modelData.name
                            color: row.modelData.finished ? Qt.rgba(1, 1, 1, 0.5) : "#FFFFFF"
                            font.family: pw.t.font
                            font.pixelSize: 13
                            font.strikeout: row.modelData.finished
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: [row.modelData.project, row.modelData.note].filter(x => x).join(" · ")
                            color: host.pomoSoft
                            font.family: pw.t.font
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }
                    Text {
                        text: `${row.modelData.done_count}/${row.modelData.est}`
                        color: row.modelData.done_count >= row.modelData.est ? "#FFFFFF" : host.pomoSoft
                        font.family: pw.t.font
                        font.pixelSize: 12
                        font.features: { "tnum": 1 }
                    }
                    Column {
                        spacing: 0
                        Repeater {
                            model: [{ g: "▲", d: -1 }, { g: "▼", d: 1 }]
                            Text {
                                required property var modelData
                                text: modelData.g
                                font.pixelSize: 9
                                color: arrowArea.containsMouse ? "#FFFFFF" : host.pomoSoft
                                opacity: (modelData.d < 0 ? row.index > 0 : row.index < host.pomoTasks.length - 1) ? 1 : 0.25
                                MouseArea {
                                    id: arrowArea
                                    anchors.fill: parent
                                    anchors.margins: -3
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: host.pomoTasksAct({ action: "move", id: row.modelData.id, to: row.index + modelData.d })
                                }
                            }
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: row.askDelete ? 50 : 22
                        Layout.preferredHeight: 22
                        radius: 11
                        color: row.askDelete ? Qt.rgba(1, 0.3, 0.3, 0.5) : (delArea.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent")
                        Behavior on Layout.preferredWidth { NumberAnimation { duration: 120 } }
                        Text {
                            anchors.centerIn: parent
                            text: row.askDelete ? "Apagar?" : "×"
                            color: "#FFFFFF"
                            font.pixelSize: row.askDelete ? 10 : 15
                        }
                        MouseArea {
                            id: delArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (row.askDelete) {
                                    host.pomoTasksAct({ action: "delete", id: row.modelData.id });
                                } else {
                                    row.askDelete = true;
                                    askTimer.restart();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6
        PomoButton {
            text: "Limpar concluídas"
            enabled: panel.finishedCount > 0
            onClicked: host.pomoTasksAct({ action: "clear_done" })
        }
        PomoButton {
            text: "Zerar contagens"
            enabled: host.pomoTasks.length > 0
            onClicked: host.pomoTasksAct({ action: "zero_counts" })
        }
        PomoButton {
            text: panel.confirmAll === "all" ? "Confirmar: apagar tudo" : "Limpar tudo"
            danger: panel.confirmAll === "all"
            enabled: host.pomoTasks.length > 0
            onClicked: {
                if (panel.confirmAll === "all") {
                    panel.confirmAll = "";
                    host.pomoTasksAct({ action: "clear_all" });
                } else {
                    panel.confirmAll = "all";
                    confirmTimer.restart();
                }
            }
        }
    }
}
