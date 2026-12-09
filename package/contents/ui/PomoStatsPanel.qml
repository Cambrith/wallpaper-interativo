import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Cartão "Estatísticas" do Pomodoro: resumo, barras semana/mês, projetos e histórico editável.
ColumnLayout {
    id: panel
    required property var pw
    readonly property var host: pw.host
    readonly property bool isActive: pw.cardMode === "stats" && !pw.compact
    readonly property var st: host.pomoStats
    property bool monthView: false
    property int addMinutes: 25
    property int addDaysAgo: 0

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
    spacing: 9

    readonly property var bars: st ? (monthView ? st.last30 : st.week.days) : []
    readonly property real barMax: {
        let m = 1;
        for (const b of bars) m = Math.max(m, b.minutes);
        return m;
    }
    readonly property string todayIso: Qt.formatDate(new Date(), "yyyy-MM-dd")
    readonly property var dayNames: ["D", "S", "T", "Q", "Q", "S", "S"]
    function dayLetter(iso) { return dayNames[new Date(iso + "T12:00:00").getDay()]; }
    function when(ms) { return Qt.formatDateTime(new Date(ms), "ddd dd/MM · HH:mm"); }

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
        Text {
            text: "Estatísticas"
            color: "#FFFFFF"
            font.family: pw.t.font
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }
        Item { Layout.fillWidth: true }
        PomoButton { text: "Semana"; strong: !panel.monthView; fill: host.pomoColorDeep; onClicked: panel.monthView = false }
        PomoButton { text: "30 dias"; strong: panel.monthView; fill: host.pomoColorDeep; onClicked: panel.monthView = true }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: panel.st ? [
                { v: host.pomoFmtHours(panel.st.today.minutes), l: "Hoje" },
                { v: host.pomoFmtHours(panel.st.week.minutes), l: "Semana" },
                { v: panel.st.streak + (panel.st.streak === 1 ? " dia" : " dias"), l: "Sequência" },
                { v: host.pomoFmtHours(panel.st.total_minutes), l: "Total" }
            ] : []
            Rectangle {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: 10
                color: Qt.rgba(0, 0, 0, 0.22)
                Column {
                    anchors.centerIn: parent
                    spacing: 1
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.v
                        color: "#FFFFFF"
                        font.family: pw.t.font
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        font.features: { "tnum": 1 }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.l
                        color: host.pomoSoft
                        font.family: pw.t.font
                        font.pixelSize: 10
                    }
                }
            }
        }
    }

    // barras: 7 dias da semana ou 30 dias corridos; hoje em destaque
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 74
        Row {
            anchors.fill: parent
            spacing: panel.monthView ? 2 : 6
            Repeater {
                model: panel.bars
                Item {
                    id: bar
                    required property var modelData
                    readonly property bool today: modelData.date === panel.todayIso
                    width: (parent.width - parent.spacing * (panel.bars.length - 1)) / Math.max(1, panel.bars.length)
                    height: parent.height
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: panel.monthView ? 0 : 14
                        width: parent.width
                        height: bar.modelData.minutes > 0 ? Math.max(3, (bar.height - (panel.monthView ? 0 : 14)) * bar.modelData.minutes / panel.barMax) : 2
                        radius: Math.min(3, width / 2)
                        color: bar.today ? "#FFFFFF" : (bar.modelData.minutes > 0 ? host.pomoBar : Qt.rgba(1, 1, 1, 0.18))
                        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    }
                    Text {
                        visible: !panel.monthView
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: panel.dayLetter(bar.modelData.date)
                        color: bar.today ? "#FFFFFF" : host.pomoSoft
                        font.pixelSize: 10
                    }
                    MouseArea { id: barArea; anchors.fill: parent; hoverEnabled: true }
                    Rectangle {
                        visible: barArea.containsMouse
                        z: 5
                        anchors.bottom: parent.top
                        anchors.bottomMargin: 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: barTip.implicitWidth + 10; height: 18; radius: 5
                        color: Qt.rgba(0, 0, 0, 0.8)
                        Text { id: barTip; anchors.centerIn: parent; text: `${Qt.formatDate(new Date(bar.modelData.date + "T12:00:00"), "dd/MM")} · ${host.pomoFmtHours(bar.modelData.minutes)}`; color: "#FFFFFF"; font.pixelSize: 10 }
                    }
                }
            }
        }
    }

    Text {
        Layout.fillWidth: true
        visible: panel.st && panel.st.projects.length > 0
        text: panel.st ? "Projetos: " + panel.st.projects.slice(0, 3).map(p => `${p.name} ${host.pomoFmtHours(p.minutes)}`).join(" · ") : ""
        color: host.pomoSoft
        font.family: pw.t.font
        font.pixelSize: 11
        elide: Text.ElideRight
    }

    // histórico em blocos (focos seguidos), com ajuste de minutos e exclusão
    Flickable {
        id: histView
        Layout.fillWidth: true
        Layout.preferredHeight: 150
        clip: true
        contentWidth: width
        contentHeight: histCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: histCol
            width: histView.width
            spacing: 6
            Text {
                visible: host.pomoHistory.blocos.length === 0
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                topPadding: 40
                text: "Nenhum foco registrado ainda"
                color: host.pomoSoft
                font.pixelSize: 12
            }
            Repeater {
                model: host.pomoHistory.blocos
                Column {
                    id: block
                    required property var modelData
                    width: histCol.width
                    spacing: 2
                    Text {
                        width: parent.width
                        text: `${panel.when(block.modelData.start)} · ${block.modelData.count} ${block.modelData.count === 1 ? "foco" : "focos"} · ${host.pomoFmtHours(block.modelData.minutes)}`
                        color: "#FFFFFF"
                        font.family: pw.t.font
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Repeater {
                        model: block.modelData.sessions
                        Rectangle {
                            id: sess
                            required property var modelData
                            property bool askDelete: false
                            width: block.width
                            height: 24
                            radius: 8
                            color: Qt.rgba(0, 0, 0, 0.16)
                            Timer { id: sessTimer; interval: 3000; onTriggered: sess.askDelete = false }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 4
                                spacing: 6
                                Text {
                                    Layout.fillWidth: true
                                    text: `${Qt.formatTime(new Date(sess.modelData.start), "HH:mm")}${sess.modelData.tarefa ? "  " + sess.modelData.tarefa : ""}${sess.modelData.kind === "parcial" ? "  (parcial)" : (sess.modelData.kind === "manual" ? "  (manual)" : "")}`
                                    color: host.pomoSoft
                                    font.family: pw.t.font
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                                Text { text: "−"; color: "#FFFFFF"; font.pixelSize: 15; MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: host.pomoHistoryEdit({ id: sess.modelData.id, minutes: Math.max(1, sess.modelData.minutes - 5) }) } }
                                Text { text: host.pomoFmtHours(sess.modelData.minutes); color: "#FFFFFF"; font.pixelSize: 11; font.features: { "tnum": 1 }; Layout.preferredWidth: 38; horizontalAlignment: Text.AlignHCenter }
                                Text { text: "+"; color: "#FFFFFF"; font.pixelSize: 15; MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: host.pomoHistoryEdit({ id: sess.modelData.id, minutes: sess.modelData.minutes + 5 }) } }
                                Rectangle {
                                    Layout.preferredWidth: sess.askDelete ? 50 : 20
                                    Layout.preferredHeight: 20
                                    radius: 10
                                    color: sess.askDelete ? Qt.rgba(1, 0.3, 0.3, 0.5) : "transparent"
                                    Text { anchors.centerIn: parent; text: sess.askDelete ? "Apagar?" : "×"; color: "#FFFFFF"; font.pixelSize: sess.askDelete ? 10 : 14 }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (sess.askDelete) host.pomoHistoryDelete(sess.modelData.id);
                                            else { sess.askDelete = true; sessTimer.restart(); }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        PomoButton { text: "‹"; enabled: host.pomoHistory.pagina > 1; onClicked: host.pomoHistoryRefresh(host.pomoHistory.pagina - 1) }
        Text { text: `${host.pomoHistory.pagina}/${host.pomoHistory.paginas}`; color: host.pomoSoft; font.pixelSize: 11; font.features: { "tnum": 1 } }
        PomoButton { text: "›"; enabled: host.pomoHistory.pagina < host.pomoHistory.paginas; onClicked: host.pomoHistoryRefresh(host.pomoHistory.pagina + 1) }
        Item { Layout.fillWidth: true }
        Text {
            text: host.pomoExportMsg
            visible: text !== ""
            color: "#FFFFFF"
            font.pixelSize: 10
            elide: Text.ElideMiddle
            Layout.maximumWidth: 150
        }
        PomoButton { text: "Exportar CSV"; onClicked: host.pomoHistoryExport() }
    }

    // lançamento manual (para o foco que rolou fora do widget)
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Text { text: "Lançar"; color: host.pomoSoft; font.pixelSize: 11 }
        PomoButton { text: "−"; onClicked: panel.addMinutes = Math.max(5, panel.addMinutes - 5) }
        Text { text: panel.addMinutes + " min"; color: "#FFFFFF"; font.pixelSize: 11; font.features: { "tnum": 1 } }
        PomoButton { text: "+"; onClicked: panel.addMinutes = Math.min(240, panel.addMinutes + 5) }
        PomoButton { text: "−"; onClicked: panel.addDaysAgo = Math.max(0, panel.addDaysAgo - 1) }
        Text { text: panel.addDaysAgo === 0 ? "agora" : `${panel.addDaysAgo} d atrás`; color: "#FFFFFF"; font.pixelSize: 11 }
        PomoButton { text: "+"; onClicked: panel.addDaysAgo = Math.min(30, panel.addDaysAgo + 1) }
        Item { Layout.fillWidth: true }
        PomoButton {
            text: "Adicionar"
            strong: true
            fill: host.pomoColorDeep
            onClicked: {
                const end = Date.now() - panel.addDaysAgo * 86400000;
                const task = host.pomoCurrentTask;
                host.pomoHistoryAdd(end - panel.addMinutes * 60000, panel.addMinutes, task ? task.name : "", task ? task.project : "");
            }
        }
    }
}
