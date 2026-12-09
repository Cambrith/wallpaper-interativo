import QtQuick

// Botão em pílula do cartão Pomodoro (tarefas e estatísticas): texto, destaque opcional e clique.
Rectangle {
    id: btn
    property string text: ""
    property bool strong: false       // preenchido com a cor da etapa
    property bool danger: false       // pedindo confirmação
    property color tint: "#FFFFFF"
    property color fill: "#E53935"
    property int fontSize: 11
    signal clicked

    implicitWidth: label.implicitWidth + 18
    implicitHeight: 24
    radius: height / 2
    opacity: enabled ? 1 : 0.4
    color: strong ? (area.containsMouse ? Qt.lighter(fill, 1.15) : fill)
         : (danger ? Qt.rgba(1, 0.3, 0.3, area.containsMouse ? 0.55 : 0.42)
         : Qt.rgba(0, 0, 0, area.containsMouse ? 0.34 : 0.22))
    scale: area.pressed ? 0.95 : 1
    Behavior on color { ColorAnimation { duration: 120 } }
    Behavior on scale { NumberAnimation { duration: 90 } }

    Text {
        id: label
        anchors.centerIn: parent
        text: btn.text
        color: btn.tint
        font.pixelSize: btn.fontSize
        font.weight: btn.strong ? Font.DemiBold : Font.Medium
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.clicked()
    }
}
