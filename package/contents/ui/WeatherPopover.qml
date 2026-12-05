// Cartão flutuante de previsão do tempo com alerta de chuva, métricas limpas, por hora e próximos dias.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Rectangle {
    id: pop

    required property var host
    required property Item anchorItem
    property Item avoidItem: null

    readonly property var t: host.theme
    readonly property var w: host.weather
    readonly property color minColor: "#7fc4ff"
    readonly property color maxColor: "#ff8a7a"

    width: 390
    height: col.implicitHeight + 28

    function overlapsAvoid(tx, ty) {
        if (!avoidItem || !avoidItem.visible)
            return false;
        const pad = 24;
        const hOverlap = (tx < avoidItem.x + avoidItem.width + 12) && (tx + width + 12 > avoidItem.x);
        const vOverlap = (ty < avoidItem.y + avoidItem.height + pad) && (ty + height + pad > avoidItem.y);
        return hOverlap && vOverlap;
    }

    x: {
        const minX = host.safeSide;
        const maxX = Math.max(minX, host.width - width - host.safeSide);
        const cx = Math.max(minX, Math.min(maxX, anchorItem.x + (anchorItem.width - width) / 2));
        const below = anchorItem.y + anchorItem.height + 12;
        if (below + height <= host.height - host.safeBottom && !overlapsAvoid(cx, below))
            return Math.round(cx);
        const above = anchorItem.y - height - 12;
        if (above >= host.safeTop && !overlapsAvoid(cx, above))
            return Math.round(cx);
        const rightX = anchorItem.x + anchorItem.width + 18;
        if (rightX <= maxX)
            return Math.round(rightX);
        return Math.round(cx);
    }
    y: {
        const minX = host.safeSide;
        const maxX = Math.max(minX, host.width - width - host.safeSide);
        const cx = Math.max(minX, Math.min(maxX, anchorItem.x + (anchorItem.width - width) / 2));
        const below = anchorItem.y + anchorItem.height + 12;
        if (below + height <= host.height - host.safeBottom && !overlapsAvoid(cx, below))
            return Math.round(below);
        const above = anchorItem.y - height - 12;
        if (above >= host.safeTop && !overlapsAvoid(cx, above))
            return Math.round(above);
        const sideY = Math.max(host.safeTop, Math.min(host.height - height - host.safeBottom, anchorItem.y));
        return Math.round(sideY);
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
        anchors.margins: 14
        spacing: 8

        // cabeçalho: único ícone do estado atual, temperatura + mín/máx coloridos, ações e condição + cidade + sol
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
                spacing: 3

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

                    Row {
                        visible: pop.w.ready
                        spacing: 9

                        Text {
                            text: `↓ ${pop.w.todayMin}°`
                            color: pop.minColor
                            font.family: pop.t.font
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                        }

                        Text {
                            text: `↑ ${pop.w.todayMax}°`
                            color: pop.maxColor
                            font.family: pop.t.font
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                        }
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

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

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

                    Text {
                        visible: pop.w.ready && pop.w.sunTime !== "--" && pop.w.sunTime !== ""
                        text: `${pop.w.sunLabel === "Pôr do sol" ? "Pôr" : "Nascer"} ${pop.w.sunTime}`
                        color: pop.t.inkFaint
                        font.family: pop.t.font
                        font.pixelSize: 11
                        font.features: { "tnum": 1 }
                    }
                }
            }
        }

        // faixa de previsão de chuva limpa, sem repetir ícone nem repetir título no texto
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(44, rainCol.implicitHeight + 16)
            radius: 12
            color: pop.w.rainLikely
                ? Qt.rgba(pop.t.accent.r, pop.t.accent.g, pop.t.accent.b, 0.11)
                : Qt.rgba(1, 1, 1, 0.04)
            border.width: 1
            border.color: pop.w.rainLikely
                ? Qt.rgba(pop.t.accent.r, pop.t.accent.g, pop.t.accent.b, 0.28)
                : Qt.rgba(1, 1, 1, 0.07)

            RowLayout {
                anchors.fill: parent
                anchors.margins: 9
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 3
                    Layout.fillHeight: true
                    radius: 2
                    color: pop.w.rainLikely ? pop.t.accent : pop.t.inkFaint
                }

                ColumnLayout {
                    id: rainCol
                    Layout.fillWidth: true
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.preferredWidth: 6
                            Layout.preferredHeight: 6
                            radius: 3
                            color: pop.w.rainLikely ? pop.t.accent : pop.t.inkFaint
                        }

                        Text {
                            Layout.fillWidth: true
                            text: pop.w.rainingNow
                                ? (pop.w.rainShort === "Tempestade" ? "TEMPESTADE AGORA" : "CHOVENDO AGORA")
                                : (pop.w.rainLikely ? "ALERTA DE CHUVA" : "TEMPO FIRME")
                            color: pop.w.rainLikely ? pop.t.accent : pop.t.inkDim
                            font.family: pop.t.font
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.8
                        }

                        Rectangle {
                            visible: pop.w.ready
                            Layout.preferredWidth: todayMmTxt.implicitWidth + 12
                            Layout.preferredHeight: 18
                            radius: 6
                            color: Qt.rgba(1, 1, 1, 0.06)

                            Text {
                                id: todayMmTxt
                                anchors.centerIn: parent
                                text: `Hoje: ${pop.w.precipToday || "0 mm"}`
                                color: pop.t.inkDim
                                font.family: pop.t.font
                                font.pixelSize: 10
                                font.features: { "tnum": 1 }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: {
                            const raw = String(pop.w.rainDetail || pop.w.rainShort || pop.host.weatherStatus || "Sem previsão disponível");
                            return raw.replace(/^(?:Chovendo agora|Tempestade agora|Chuva forte agora)\s*·\s*/i, "");
                        }
                        color: pop.t.ink
                        font.family: pop.t.font
                        font.pixelSize: 12
                    }
                }
            }
        }

        // faixa única de 4 métricas rápidas
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            visible: pop.w.ready

            Repeater {
                model: [
                    { label: "Sensação", value: `${pop.w.feelsLike}°C` },
                    { label: "Umidade", value: `${pop.w.humidity}%` },
                    { label: "Vento", value: `${pop.w.windKmh} km/h` },
                    { label: "Índice UV", value: pop.w.uvText || "0 · Baixo" }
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
                        spacing: 2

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

        // próximas horas (5 faixas bem espaçadas e com respiro no topo)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5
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
                spacing: 8

                Repeater {
                    model: (pop.w.hourly || []).slice(0, 5)
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 84
                        radius: 10
                        color: Qt.rgba(1, 1, 1, 0.035)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.06)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.topMargin: 8
                            anchors.bottomMargin: 8
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            spacing: 3

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.hora || ""
                                color: pop.t.inkDim
                                font.family: pop.t.font
                                font.pixelSize: 11
                                font.features: { "tnum": 1 }
                            }

                            Kirigami.Icon {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 18
                                Layout.preferredHeight: 18
                                source: modelData.icon || "weather-few-clouds-symbolic"
                                isMask: true
                                color: (modelData.prob || 0) >= 50 ? pop.t.accent : pop.t.ink
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: `${modelData.temp}°`
                                color: pop.t.ink
                                font.family: pop.t.font
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                font.features: { "tnum": 1 }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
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

        // próximos 3 dias organizados com mín azul e máx vermelha
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 5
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
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    radius: 9
                    color: Qt.rgba(1, 1, 1, 0.035)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.05)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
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
                            Layout.preferredWidth: 36
                            horizontalAlignment: Text.AlignRight
                            text: `↓${modelData.min}°`
                            color: pop.minColor
                            font.family: pop.t.font
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                        }

                        Text {
                            Layout.preferredWidth: 36
                            horizontalAlignment: Text.AlignRight
                            text: `↑${modelData.max}°`
                            color: pop.maxColor
                            font.family: pop.t.font
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                        }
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
