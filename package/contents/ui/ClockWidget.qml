// Relógio grande com data e linha discreta de clima/sistema, posicionável.
import QtQuick

Movable {
    id: clock

    keyX: "ClockX"
    keyY: "ClockY"
    keyPreset: "ClockPos"
    label: "Relógio"
    liftShadow: false

    readonly property var cfg: host.cfg
    visible: cfg.ShowClock

    // alinhamento do texto (padrão centralizado para equilibrar hora e dia da semana)
    readonly property string alignMode: cfg.ClockAlign || "centro"
    readonly property int align: alignMode === "direita" ? Text.AlignRight
        : (alignMode === "esquerda" ? Text.AlignLeft
        : (alignMode === "centro" ? Text.AlignHCenter
        : (preset.endsWith("direita") ? Text.AlignRight
        : (preset.endsWith("centro") || preset === "centro" ? Text.AlignHCenter : Text.AlignLeft))))

    width: Math.max(timeText.implicitWidth,
                    dateText.visible ? dateText.implicitWidth : 0,
                    greetText.visible ? greetText.implicitWidth : 0,
                    metaText.visible ? metaText.implicitWidth : 0)
    height: col.implicitHeight

    property date now: new Date()

    // textos (o mesmo texto alimenta a sombra)
    readonly property color inkColor: cfg.ClockColor === "destaque" ? host.theme.accent : host.theme.ink
    readonly property string timeString: Qt.formatTime(now, cfg.Clock12h ? (cfg.ClockSeconds ? "h:mm:ss AP" : "h:mm AP")
                                                                          : (cfg.ClockSeconds ? "HH:mm:ss" : "HH:mm"))
    readonly property string greetingString: {
        const h = now.getHours();
        return h >= 5 && h < 12 ? "Bom dia" : (h >= 12 && h < 18 ? "Boa tarde" : "Boa noite");
    }
    readonly property string dateString: {
        const fmt = cfg.ClockDateFormat === "curta" ? "ddd, d 'de' MMM"
                  : cfg.ClockDateFormat === "ano" ? "dddd, d 'de' MMMM 'de' yyyy"
                  : "dddd, d 'de' MMMM";
        const s = Qt.locale("pt_BR").toString(now, fmt).replace(/\./g, "").toLowerCase();
        if (cfg.ClockDateCase === "maiusculas")
            return s.toUpperCase();
        if (cfg.ClockDateCase === "inicial")
            return s.charAt(0).toUpperCase() + s.slice(1);   // só o dia da semana: "Quarta-feira, 3 de dezembro"
        return s;
    }
    readonly property bool pomoInClock: host.focusMode && host.pomoRunning
    readonly property string metaString: {
        if (pomoInClock) {
            const label = host.pomoPhase === "focus" ? "Foco" : "Pausa";
            return `${label} · ${host.pomoFmt(host.pomoSecondsLeft)}`;
        }
        const parts = [];
        if (cfg.ClockShowWeather && host.weatherLine !== "")
            parts.push(host.weatherLine);
        if (cfg.ClockShowSystem && host.systemLine !== "")
            parts.push(host.systemLine);
        return parts.join("   ·   ");
    }

    Timer {
        // com segundos: 1x por segundo; sem: acorda só na virada do minuto
        interval: clock.cfg.ClockSeconds ? 1000 : (60000 - (Date.now() % 60000) + 50)
        running: clock.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            clock.now = new Date();
            if (!clock.cfg.ClockSeconds)
                interval = 60000 - (Date.now() % 60000) + 50;
        }
    }

    // sombra: cópia escura do texto, levemente deslocada (barato e legível sobre o vídeo)
    Column {
        x: 0
        y: 2
        width: parent.width
        spacing: col.spacing
        visible: clock.cfg.ClockShadow
        opacity: clock.cfg.ClockOpacity * 0.55
        Text {
            width: parent.width
            visible: greetText.visible
            horizontalAlignment: clock.align
            text: greetText.text
            color: "black"
            font: greetText.font
        }
        Text {
            width: parent.width
            horizontalAlignment: clock.align
            lineHeight: timeText.lineHeight
            lineHeightMode: timeText.lineHeightMode
            text: timeText.text
            color: "black"
            font: timeText.font
        }
        Text {
            width: parent.width
            visible: dateText.visible
            horizontalAlignment: clock.align
            topPadding: dateText.topPadding
            text: dateText.text
            color: "black"
            font: dateText.font
        }
        Text {
            width: parent.width
            visible: metaText.visible
            horizontalAlignment: clock.align
            topPadding: metaText.topPadding
            text: metaText.text
            color: "black"
            font: metaText.font
        }
    }

    Column {
        id: col
        width: parent.width
        spacing: 2
        opacity: clock.cfg.ClockOpacity

        Text {
            id: greetText
            width: parent.width
            visible: clock.cfg.ClockGreeting
            horizontalAlignment: clock.align
            text: clock.greetingString
            color: clock.host.theme.inkDim
            font.family: clock.host.theme.font
            font.pixelSize: Math.max(13, Math.round(clock.cfg.ClockSize * 0.2))
            font.weight: Font.Light
            font.letterSpacing: 0.4
        }
        Text {
            id: timeText
            width: parent.width
            horizontalAlignment: clock.align
            lineHeight: 0.90
            lineHeightMode: Text.ProportionalHeight
            text: clock.timeString
            color: clock.inkColor
            font.family: clock.host.theme.font
            font.pixelSize: clock.cfg.ClockSize
            font.weight: clock.cfg.ClockWeight
            font.letterSpacing: -clock.cfg.ClockSize * 0.025
            font.features: { "tnum": 1 }
        }
        Text {
            id: dateText
            width: parent.width
            visible: clock.cfg.ClockShowDate
            horizontalAlignment: clock.align
            topPadding: 4
            font.letterSpacing: clock.cfg.ClockDateCase === "maiusculas" ? 1.8 : 0.35
            text: clock.dateString
            color: Qt.rgba(0.93, 0.95, 0.98, 0.80)
            font.family: clock.host.theme.font
            font.pixelSize: Math.max(14, Math.round(clock.cfg.ClockSize * (clock.cfg.ClockDateCase === "maiusculas" ? 0.145 : 0.175)))
        }
        Text {
            id: metaText
            width: parent.width
            visible: clock.metaString !== ""
            horizontalAlignment: clock.align
            topPadding: 2
            text: clock.metaString
            color: clock.pomoInClock ? clock.host.theme.accent : Qt.rgba(0.93, 0.95, 0.98, 0.62)
            font.family: clock.host.theme.font
            font.pixelSize: Math.max(12, Math.round(clock.cfg.ClockSize * 0.145))
            font.weight: clock.pomoInClock ? Font.Medium : Font.Normal
            font.letterSpacing: 0.3
            font.features: { "tnum": 1 }
        }
    }
}
