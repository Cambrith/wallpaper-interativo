// Cartão flutuante de previsão do tempo com alerta de chuva, métricas completas, por hora e próximos dias.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Rectangle {
    id: pop

    required property var host
    required property Item anchorItem

    readonly property var t: host.theme
    readonly property var w: host.weather

    width: 364
    height: col.implicitHeight + 30

    x: {
        const cx = anchorItem.x + (anchorItem.width - width) / 2;
        const maxX = Math.max(host.safeSide, host.width - width - host.safeSide);
        return Math.round(Math.max(host.safeSide, Math.min(maxX, cx)));
    }
    y: {
        const below = anchorItem.y + anchorItem.height + 12;
        const fitsBelow = (below + height) <= (host.height - host.safeBottom);
        if (fitsBelow)
            return Math.round(below);
        return Math.round(Math.max(host.safeTop, anchorItem.y - height - 12));
    }

    opacity: host.weatherOpen ? 1 : 0
    visible: opacity > 0.005
    Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

    radius: t.radius
    color: t.glassStrong
    border.width: 1
    border.color: t.edge

    // absorve cliques dentro do cartão para não fechar pelo fundo
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onClicked: {}
    }

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: 15
        spacing: 8

        // cabeçalho: ícone, temperatura + extremos de hoje, botões e condição + cidade
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Kirigami.Icon {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 2
                source: pop.w.icon || "weather-few-clouds-symbolic"
                isMask: true
                color: pop.w.rainLikely ? pop.t.accent : pop.t.ink
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: pop.w.ready ? `${pop.w.temp}°C` : "—"
                        color: pop.t.ink
                        font.family: pop.t.font
                        font.pixelSize: 26
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                    }

                    Text {
                        visible: pop.w.ready
                        text: `Hoje ${pop.w.todayMin}° / ${pop.w.todayMax}°`
                        color: pop.t.inkDim
                        font.family: pop.t.font
                        font.pixelSize: 12
                        font.features: { "tnum": 1 }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    Row {
                        spacing: 6

                        Rectangle {
                            width: 28
                            height: 28
                            radius: 14
                            color: refArea.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.04)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.08)
                            opacity: pop.w.loading ? 0.5 : 1

                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                source: "view-refresh-symbolic"
                                isMask: true
                                color: pop.t.inkDim
                            }

                            MouseArea {
                                id: refArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pop.host.refreshWeather(true)
                            }
                        }

                        Rectangle {
                            width: 28
                            height: 28
                            radius: 14
                            color: closeArea.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.04)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.08)

                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                source: "window-close-symbolic"
                                isMask: true
                                color: pop.t.inkDim
                            }

                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pop.host.weatherOpen = false
                            }
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: {
                        const cond = pop.w.ready ? pop.w.desc : (pop.w.loading ? "Atualizando…" : "Indisponível");
                        const city = pop.w.cidade || pop.host.cfg.WeatherCity || "";
                        const stale = pop.w.stale ? " (cache)" : "";
                        return city ? `${cond} · ${city}${stale}` : cond;
                    }
                    color: pop.t.inkDim
                    font.family: pop.t.font
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
        }

        // faixa de previsão de chuva
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: rainRow.implicitHeight + 14
            radius: 12
            color: pop.w.rainLikely
                ? Qt.rgba(pop.t.accent.r, pop.t.accent.g, pop.t.accent.b, 0.14)
                : Qt.rgba(1, 1, 1, 0.04)
            border.width: 1
            border.color: pop.w.rainLikely
                ? Qt.rgba(pop.t.accent.r, pop.t.accent.g, pop.t.accent.b, 0.34)
                : Qt.rgba(1, 1, 1, 0.07)

            RowLayout {
                id: rainRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                Kirigami.Icon {
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16
                    source: pop.w.rainLikely ? "weather-showers-symbolic" : "weather-clear-symbolic"
                    isMask: true
                    color: pop.w.rainLikely ? pop.t.accent : pop.t.inkDim
                }

                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: pop.w.rainDetail || pop.w.rainShort || (pop.host.weatherStatus || "Sem previsão disponível")
                    color: pop.t.ink
                    font.family: pop.t.font
                    font.pixelSize: 12
                }
            }
        }

        // grade 2x3 de métricas úteis do dia
        GridLayout {
            Layout.fillWidth: true
            columns: 3
            rowSpacing: 6
            columnSpacing: 6
            visible: pop.w.ready

            Repeater {
                model: [
                    { label: "Sensação", value: `${pop.w.feelsLike}°C` },
                    { label: "Umidade", value: `${pop.w.humidity}%` },
                    { label: "Vento", value: `${pop.w.windKmh} km/h` },
                    { label: "Índice UV", value: pop.w.uvText || "0 · Baixo" },
                    { label: "Chuva hoje", value: pop.w.precipToday || "0 mm" },
                    { label: pop.w.sunLabel || "Pôr do sol", value: pop.w.sunTime || "--" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 10
                    color: Qt.rgba(1, 1, 1, 0.04)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.06)

                    Column {
                        anchors.centerIn: parent
                        spacing: 1

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.label
                            color: pop.t.inkDim
                            font.family: pop.t.font
                            font.pixelSize: 10
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.value
                            color: pop.t.ink
                            font.family: pop.t.font
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                        }
                    }
                }
            }
        }

        // próximas horas (6 faixas)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            visible: (pop.w.hourly || []).length > 0

            Text {
                text: "PRÓXIMAS HORAS"
                color: pop.t.inkFaint
                font.family: pop.t.font
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: 0.9
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 5

                Repeater {
                    model: pop.w.hourly || []
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 66
                        radius: 10
                        color: Qt.rgba(1, 1, 1, 0.035)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        Column {
                            anchors.centerIn: parent
                            spacing: 3

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.hora || ""
                                color: pop.t.inkDim
                                font.family: pop.t.font
                                font.pixelSize: 10
                                font.features: { "tnum": 1 }
                            }

                            Kirigami.Icon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 17
                                height: 17
                                source: modelData.icon || "weather-few-clouds-symbolic"
                                isMask: true
                                color: (modelData.prob || 0) >= 50 ? pop.t.accent : pop.t.ink
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: `${modelData.temp}°`
                                color: pop.t.ink
                                font.family: pop.t.font
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                font.features: { "tnum": 1 }
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: `${modelData.prob || 0}%`
                                color: (modelData.prob || 0) >= 50 ? pop.t.accent : pop.t.inkFaint
                                font.family: pop.t.font
                                font.pixelSize: 10
                                font.features: { "tnum": 1 }
                            }
                        }
                    }
                }
            }
        }

        // próximos 3 dias
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            visible: (pop.w.daily || []).length > 0

            Text {
                text: "PRÓXIMOS DIAS"
                color: pop.t.inkFaint
                font.family: pop.t.font
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: 0.9
            }

            Repeater {
                model: pop.w.daily || []
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 20
                    spacing: 8

                    Text {
                        Layout.preferredWidth: 34
                        text: modelData.dia || ""
                        color: pop.t.ink
                        font.family: pop.t.font
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }

                    Kirigami.Icon {
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 16
                        source: modelData.icon || "weather-few-clouds-symbolic"
                        isMask: true
                        color: (modelData.prob || 0) >= 50 ? pop.t.accent : pop.t.inkDim
                    }

                    Text {
                        Layout.fillWidth: true
                        text: modelData.desc || ""
                        color: pop.t.inkDim
                        font.family: pop.t.font
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.preferredWidth: 32
                        horizontalAlignment: Text.AlignRight
                        text: (modelData.prob || 0) > 0 ? `${modelData.prob}%` : ""
                        color: (modelData.prob || 0) >= 50 ? pop.t.accent : pop.t.inkFaint
                        font.family: pop.t.font
                        font.pixelSize: 11
                        font.features: { "tnum": 1 }
                    }

                    Text {
                        Layout.preferredWidth: 58
                        horizontalAlignment: Text.AlignRight
                        text: `${modelData.min}° / ${modelData.max}°`
                        color: pop.t.ink
                        font.family: pop.t.font
                        font.pixelSize: 12
                        font.features: { "tnum": 1 }
                    }
                }
            }
        }

        // rodapé: fonte + hora da atualização e atalho para trocar cidade
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2

            Text {
                Layout.fillWidth: true
                text: "Open-Meteo (ECMWF)" + (pop.w.updatedAt ? ` · ${pop.w.updatedAt}` : "")
                color: pop.t.inkFaint
                font.family: pop.t.font
                font.pixelSize: 11
                font.features: { "tnum": 1 }
            }

            Text {
                text: "Trocar cidade"
                color: pop.t.accent
                font.family: pop.t.font
                font.pixelSize: 11
                font.weight: Font.Medium
                font.underline: swapArea.containsMouse

                MouseArea {
                    id: swapArea
                    anchors.fill: parent
                    anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        pop.host.weatherOpen = false;
                        pop.host.openClockSettings();
                    }
                }
            }
        }
    }
}
