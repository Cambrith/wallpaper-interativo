/*
 * Canto inferior direito: ao passar o mouse, sobem 3 botões (animação, música, ajustes).
 * Também mostra a faixa do modo de edição e o painel de ajustes.
 */
import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: root

    required property var host
    readonly property var t: host.theme
    readonly property var wp: host.wallpaper

    anchors.fill: parent

    property bool open: false
    property bool panelOpen: false

    function openPanel() {
        host.editMode = false;
        open = true;
        panelOpen = true;
    }

    function openPanelAt(sec) {
        if (sec)
            panel.section = sec;
        panel.scrollToTop();
        openPanel();
    }

    // fecha tudo se as janelas voltarem a cobrir a área de trabalho
    Connections {
        target: root.wp
        function onDesktopVisibleChanged() {
            if (!root.wp.desktopVisible) {
                root.open = false;
                root.panelOpen = false;
            }
        }
    }

    readonly property bool anyHovered: hotZone.hovered || dockHover.hovered
    onAnyHoveredChanged: {
        if (anyHovered) {
            closeTimer.stop();
            open = true;
        } else if (!panelOpen) {
            closeTimer.restart();
        }
    }
    onPanelOpenChanged: if (!panelOpen && !anyHovered) closeTimer.restart()

    Timer {
        id: closeTimer
        interval: 900
        onTriggered: if (!root.anyHovered && !root.panelOpen) root.open = false
    }

    // ---------- fecha ajustes ao clicar fora do painel ----------
    MouseArea {
        anchors.fill: parent
        enabled: root.panelOpen
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.panelOpen = false
    }

    // ---------- área sensível do canto (não bloqueia cliques nos ícones) ----------
    Item {
        width: 110
        height: 150
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        HoverHandler { id: hotZone }

        // dica discreta: um quarto de círculo no canto
        Rectangle {
            width: 56
            height: 56
            radius: 28
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: -28
            anchors.bottomMargin: -28
            color: Qt.rgba(1, 1, 1, 0.04)
            border.width: 1
            border.color: root.t.edge
            opacity: root.open ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
    }

    // ---------- botões ----------
    Column {
        id: dock
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 22
        anchors.bottomMargin: 22
        spacing: 12
        visible: opacity > 0
        opacity: root.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }

        HoverHandler { id: dockHover }

        DockButton {
            order: 3
            iconName: Qt.resolvedUrl("../assets/icons/focus-target.svg")
            label: root.host.focusMode ? "Sair do foco" : "Modo foco"
            active: root.host.focusMode
            activeColor: "#E53935"
            badge: root.host.focusMode ? "notifications-disabled-symbolic" : ""
            badgeOn: root.host.focusMode
            onClicked: root.host.toggleFocus()
        }
        DockButton {
            order: 2
            iconName: "configure-symbolic"
            label: root.panelOpen ? "Fechar ajustes" : "Abrir ajustes"
            active: root.panelOpen
            onClicked: root.panelOpen ? (root.panelOpen = false) : root.openPanel()
        }
        DockButton {
            order: 1
            iconName: "emblem-music-symbolic"
            label: root.host.music.playing ? "Pausar música" : (root.host.music.name ? "Continuar música" : "Tocar música")
            active: root.host.music.playing
            badge: root.host.music.playing ? "media-playback-start" : "media-playback-pause"
            badgeOn: root.host.music.playing
            onClicked: root.host.music.command("toggle")
        }
        DockButton {
            order: 0
            iconName: "camera-video-symbolic"
            label: root.wp.userPausedVideo ? "Retomar animação" : "Pausar animação"
            badge: root.wp.userPausedVideo ? "media-playback-pause" : "media-playback-start"
            badgeOn: !root.wp.userPausedVideo
            onClicked: root.wp.userPausedVideo = !root.wp.userPausedVideo
        }
    }

    component DockButton: Item {
        id: btn
        property int order: 0
        property var iconName: ""
        property string label
        property bool active: false
        property color activeColor: root.t.accent
        property string badge: ""
        property bool badgeOn: false
        signal clicked

        width: 50
        height: 50
        activeFocusOnTab: true
        Keys.onReturnPressed: btn.clicked()
        Keys.onSpacePressed: btn.clicked()

        transform: Translate {
            y: root.open ? 0 : 16 + btn.order * 8
            Behavior on y { NumberAnimation { duration: 220 + btn.order * 60; easing.type: Easing.OutCubic } }
        }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: mouse.pressed ? Qt.rgba(0.16, 0.21, 0.30, 0.96) : (mouse.containsMouse ? root.t.glassHover : root.t.glassStrong)
            border.width: btn.activeFocus ? 1.5 : 1
            border.color: btn.activeFocus ? "#FFFFFF" : (btn.active ? btn.activeColor : root.t.edge)
            scale: mouse.pressed ? 0.92 : (mouse.containsMouse ? 1.07 : 1)
            Behavior on scale { NumberAnimation { duration: 120 } }
            Behavior on color { ColorAnimation { duration: 120 } }
            Kirigami.Icon {
                anchors.centerIn: parent
                width: 22
                height: 22
                source: btn.iconName
                color: btn.active ? btn.activeColor : root.t.ink
                isMask: true
            }
            // selo de estado (tocando / pausado / não perturbe)
            Rectangle {
                visible: btn.badge !== ""
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: -2
                width: 20; height: 20; radius: 10
                color: btn.badgeOn ? btn.activeColor : Qt.rgba(0.25, 0.28, 0.34, 1)
                border.width: 2
                border.color: Qt.rgba(0.04, 0.06, 0.10, 1)
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: 10; height: 10
                    source: btn.badge
                    color: btn.badgeOn ? (btn.activeColor === root.t.accent ? "#0b1220" : "#FFFFFF") : root.t.ink
                    isMask: true
                }
            }
        }

        // rótulo à esquerda
        Rectangle {
            anchors.right: parent.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            width: tip.implicitWidth + 22
            height: 30
            radius: 15
            color: root.t.glassStrong
            border.width: 1
            border.color: root.t.edge
            opacity: mouse.containsMouse && !root.panelOpen ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 120 } }
            Text {
                id: tip
                anchors.centerIn: parent
                text: btn.label
                color: root.t.ink
                font.family: root.t.font
                font.pixelSize: 13
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

    // ---------- painel de ajustes ----------
    SettingsPanel {
        id: panel
        host: root.host
        anchors.right: dock.left
        anchors.bottom: parent.bottom
        anchors.rightMargin: 16
        anchors.bottomMargin: 22
        shown: root.panelOpen
        onCloseRequested: root.panelOpen = false
        onEditRequested: {
            root.panelOpen = false;
            root.open = false;
            root.host.editMode = true;
        }
    }

    // ---------- faixa do modo de edição ----------
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.host.safeTop + 8
        width: editRow.implicitWidth + 28
        height: 44
        radius: 22
        color: root.t.glassStrong
        border.width: 1
        border.color: root.t.accent
        visible: opacity > 0
        opacity: root.host.editMode ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }

        Row {
            id: editRow
            anchors.centerIn: parent
            spacing: 14
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Organizando widgets  ·  arraste para reposicionar"
                color: root.t.ink
                font.family: root.t.font
                font.pixelSize: 13
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: doneText.implicitWidth + 24
                height: 30
                radius: 15
                color: doneArea.containsMouse ? Qt.lighter(root.t.accent, 1.15) : root.t.accent
                Text {
                    id: doneText
                    anchors.centerIn: parent
                    text: "Concluir"
                    color: "#0b1220"
                    font.family: root.t.font
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    id: doneArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.host.editMode = false
                }
            }
        }
    }
}
