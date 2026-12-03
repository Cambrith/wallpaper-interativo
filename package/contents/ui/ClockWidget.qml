// Relógio grande com data, posicionável.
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

    // alinhamento do texto acompanha o lado da tela
    readonly property int align: preset.endsWith("direita") ? Text.AlignRight : (preset.endsWith("centro") || preset === "centro" ? Text.AlignHCenter : Text.AlignLeft)

    width: Math.max(timeText.implicitWidth, dateText.implicitWidth, greetText.implicitWidth)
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
            text: timeText.text
            color: "black"
            font: timeText.font
        }
        Text {
            width: parent.width
            visible: dateText.visible
            horizontalAlignment: clock.align
            text: dateText.text
            color: "black"
            font: dateText.font
        }
    }

    Column {
        id: col
        width: parent.width
        spacing: 4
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
            text: clock.dateString
            font.letterSpacing: clock.cfg.ClockDateCase === "maiusculas" ? 1.6 : 0.4
            color: clock.host.theme.inkDim
            font.family: clock.host.theme.font
            font.pixelSize: Math.max(13, Math.round(clock.cfg.ClockSize * (clock.cfg.ClockDateCase === "maiusculas" ? 0.15 : 0.18)))
        }
    }
}
