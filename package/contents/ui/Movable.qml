/*
 * Base dos widgets posicionáveis (relógio, player).
 *
 * Mover: segure o widget por um instante e arraste (no modo "Organizar", basta arrastar).
 * Ao segurar ele afunda um pouco (sinal de que vai soltar do lugar), depois "levanta" com
 * sombra, segue o mouse com uma mola, inclina de leve na direção do movimento, é puxado
 * para o centro e para as margens da tela (com linhas-guia) e assenta com um quique suave.
 * A posição fica salva em fração da tela (0..1), então sobrevive a troca de resolução.
 */
import QtQuick

Item {
    id: m

    required property var host
    property string keyX
    property string keyY
    property string keyPreset: ""   // vazio = só posição livre
    property string label: ""
    property bool liftShadow: true   // sombra ao levantar (desligada em widgets sem fundo, como o relógio)

    readonly property string preset: keyPreset ? (host.cfg[keyPreset] || "livre") : "livre"

    // área permitida (fora dos painéis do Plasma)
    readonly property real minX: host.safeSide
    readonly property real minY: host.safeTop
    readonly property real maxX: Math.max(minX, host.width - width - host.safeSide)
    readonly property real maxY: Math.max(minY, host.height - height - host.safeBottom)
    function clampX(v) { return Math.min(maxX, Math.max(minX, v)); }
    function clampY(v) { return Math.min(maxY, Math.max(minY, v)); }

    function presetX() {
        switch (preset) {
        case "topo-esquerda": case "meio-esquerda": case "baixo-esquerda": return minX + 24;
        case "topo-centro": case "centro": case "baixo-centro": return (host.width - width) / 2;
        case "topo-direita": case "meio-direita": case "baixo-direita": return maxX - 24;
        default: return clampX(Number(host.cfg[keyX]) * host.width);
        }
    }
    function presetY() {
        switch (preset) {
        case "topo-esquerda": case "topo-centro": case "topo-direita": return minY + 24;
        case "meio-esquerda": case "centro": case "meio-direita": return (host.height - height) / 2;
        case "baixo-esquerda": case "baixo-centro": case "baixo-direita": return maxY - 24;
        default: return clampY(Number(host.cfg[keyY]) * host.height);
        }
    }

    // posição-alvo; o widget a persegue com uma mola (movimento macio)
    property real tx: 0
    property real ty: 0
    function bindTarget() {
        tx = Qt.binding(() => presetX());
        ty = Qt.binding(() => presetY());
    }
    Component.onCompleted: {
        bindTarget();
        x = tx;
        y = ty;
        ready = true;
    }
    property bool ready: false
    x: tx
    y: ty
    // mola: firme o bastante para acompanhar o mouse, macia o bastante para não parecer colada
    Behavior on x { enabled: m.ready; SpringAnimation { spring: 4.2; damping: 0.42; mass: 0.9; epsilon: 0.25 } }
    Behavior on y { enabled: m.ready; SpringAnimation { spring: 4.2; damping: 0.42; mass: 0.9; epsilon: 0.25 } }

    // ---------- levantar / arrastar / soltar ----------
    property bool lifted: false
    property real grabX: 0
    property real grabY: 0
    readonly property int snap: 16

    // segurando (antes de levantar): afunda; levantado: cresce; ao soltar: volta com um quique
    property bool pressing: false
    scale: lifted ? 1.045 : (pressing ? 0.975 : 1)
    Behavior on scale { SpringAnimation { spring: 5.5; damping: 0.30; epsilon: 0.0005 } }
    z: lifted ? 10 : 0

    // inclinação conforme a velocidade horizontal (volta ao reto quando o mouse para)
    property real tilt: 0
    rotation: tilt
    Behavior on tilt { SpringAnimation { spring: 3.5; damping: 0.28; epsilon: 0.01 } }
    property real lastTx: 0
    Timer { id: settleTilt; interval: 70; onTriggered: m.tilt = 0 }

    // sombra que aparece quando o widget é levantado
    BorderImage {
        z: -2
        anchors.fill: parent
        anchors.margins: -32
        source: "../images/sombra.png"
        border { left: 48; top: 48; right: 48; bottom: 48 }
        anchors.topMargin: m.lifted ? -14 : -26
        anchors.bottomMargin: m.lifted ? -52 : -40
        Behavior on anchors.topMargin { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        opacity: m.lifted && m.liftShadow ? 0.7 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    }

    function lift(mx, my) {
        grabX = mx;
        grabY = my;
        pressing = false;
        lastTx = tx;
        lifted = true;
    }
    function moveTo(px, py) {
        let nx = clampX(px - grabX);
        let ny = clampY(py - grabY);
        // ímã: centro da tela e margens, com linha-guia
        let gv = -1, gh = -1;
        const cx = host.width / 2, cy = host.height / 2;
        if (Math.abs(nx + width / 2 - cx) < snap) { nx = cx - width / 2; gv = cx; }
        else if (Math.abs(nx - minX) < snap) { nx = minX; gv = minX; }
        else if (Math.abs(nx - maxX) < snap) { nx = maxX; gv = maxX + width; }
        if (Math.abs(ny + height / 2 - cy) < snap) { ny = cy - height / 2; gh = cy; }
        else if (Math.abs(ny - minY) < snap) { ny = minY; gh = minY; }
        else if (Math.abs(ny - maxY) < snap) { ny = maxY; gh = maxY + height; }
        host.guideV = gv;
        host.guideH = gh;
        tilt = Math.max(-3.5, Math.min(3.5, (nx - lastTx) * 0.28));
        lastTx = nx;
        settleTilt.restart();
        tx = nx;
        ty = ny;
    }
    function drop() {
        if (!lifted)
            return;
        lifted = false;
        tilt = 0;
        host.guideV = -1;
        host.guideH = -1;
        host.wallpaper.setConfig(keyX, tx / host.width);
        host.wallpaper.setConfig(keyY, ty / host.height);
        if (keyPreset)
            host.wallpaper.setConfig(keyPreset, "livre");
        bindTarget();
    }

    // fica por baixo do conteúdo: botões do widget continuam recebendo cliques
    MouseArea {
        id: grab
        z: -1
        anchors.fill: parent
        anchors.margins: -8
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        pressAndHoldInterval: 170
        cursorShape: m.lifted ? Qt.ClosedHandCursor : (m.host.editMode ? Qt.OpenHandCursor : Qt.ArrowCursor)
        onPressed: mouse => {
            if (m.host.editMode)
                m.lift(mouse.x - anchors.margins, mouse.y - anchors.margins);
            else
                m.pressing = true;
        }
        onPressAndHold: mouse => {
            if (!m.lifted)
                m.lift(mouse.x - anchors.margins, mouse.y - anchors.margins);
        }
        onPositionChanged: mouse => {
            if (!m.lifted)
                return;
            const p = mapToItem(m.host, mouse.x, mouse.y);
            m.moveTo(p.x, p.y);
        }
        onReleased: { m.pressing = false; m.drop(); }
        onCanceled: { m.pressing = false; m.drop(); }
    }

    // contorno suave no modo "Organizar"
    Rectangle {
        z: 100
        anchors.fill: parent
        anchors.margins: -12
        radius: 16
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, m.lifted ? 0.0 : 0.35)
        opacity: m.host.editMode && m.visible ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            anchors.bottomMargin: 8
            width: editLabel.implicitWidth + 20
            height: 24
            radius: 12
            color: Qt.rgba(0.04, 0.06, 0.10, 0.85)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)
            opacity: m.lifted ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 150 } }
            Text {
                id: editLabel
                anchors.centerIn: parent
                text: m.label
                color: m.host.theme.ink
                font.family: m.host.theme.font
                font.pixelSize: 11
                font.weight: Font.Medium
            }
        }
    }
}
