/*
 * Hub de Agentes de IA na área de trabalho (380 px, simétrico ao Desempenho e Player):
 * - Palco pixel-art 16-bit desobstruído (sem avisos invasivos sobre a cena)
 * - Estado de espera limpo e útil com resumo do dia, atalhos de abertura e última sessão
 * - Cartões de agentes ativos com tarefa real, progresso de etapas, metadados e ações rápidas
 * - Aba de Histórico Recente unificada (Claude Code + Antigravity)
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
    readonly property var recentList: Array.isArray(host.agentsRecent) ? host.agentsRecent : []
    readonly property var launchers: Array.isArray(host.agentsLaunchers) ? host.agentsLaunchers : []
    readonly property var summary: host.agentsSummary || ({})
    readonly property var visibleList: list.slice(0, 4)
    readonly property bool compact: cfg.AgentsStyle === "compacto"

    readonly property int workingCount: {
        if (summary.working !== undefined)
            return Number(summary.working || 0);
        let n = 0;
        for (let i = 0; i < list.length; i++) {
            const st = list[i].state || "idle";
            if (st !== "idle" && st !== "wait") n++;
        }
        return n;
    }
    readonly property int sessionsToday: Number(summary.sessions_today || 0)

    readonly property bool hiddenByFocus: host.focusMode && !!cfg.FocusHidePlayer && !host.editMode
    readonly property bool hiddenByIdle: !!cfg.AgentsHideWhenIdle && list.length === 0 && !host.editMode
    opacity: (hiddenByFocus || hiddenByIdle) ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    visible: !!cfg.ShowAgents && opacity > 0.005

    width: 380
    height: card.height

    property int animTick: 0
    property string expandedKey: ""
    property string tab: "live"  // "live" | "history"
    property string copiedTag: ""
    property int hoveredSlot: -1  // índice da mesa (PC) sob o cursor
    readonly property var hoveredAgent: (hoveredSlot >= 0 && hoveredSlot < 4) ? deskAgents[hoveredSlot] : null

    // Cada agente fica com um único PC enquanto estiver aberto: tenta sempre a sua mesa preferida e,
    // se ela estiver ocupada, pega a próxima livre. A posição na lista não move ninguém de mesa.
    readonly property var preferredDesk: ({
        "claude": 0, "codex": 1, "chatgpt": 2, "antigravity": 3, "gemini": 2, "copilot": 3,
        "deepseek": 1, "cursor": 0, "minerva": 2, "minerva_dev": 2, "nod": 3, "opencode": 1
    })
    property var deskKeys: ["", "", "", ""]
    readonly property var deskAgents: {
        const byKey = {};
        for (let i = 0; i < visibleList.length; i++)
            byKey[visibleList[i].key] = visibleList[i];
        return deskKeys.map(k => (k && byKey[k]) ? byKey[k] : null);
    }
    function idHash(s) {
        let h = 7;
        const str = String(s || "");
        for (let i = 0; i < str.length; i++)
            h = (h * 31 + str.charCodeAt(i)) % 100003;
        return h;
    }
    function assignDesks() {
        const keys = visibleList.map(a => a.key);
        const next = deskKeys.map(k => keys.indexOf(k) >= 0 ? k : "");
        for (let i = 0; i < visibleList.length; i++) {
            const a = visibleList[i];
            if (next.indexOf(a.key) >= 0)
                continue;
            const id = String(a.id || a.key);
            const pref = preferredDesk[id] !== undefined ? preferredDesk[id] : idHash(id) % 4;
            for (let j = 0; j < 4; j++) {
                const d = (pref + j) % 4;
                if (!next[d]) {
                    next[d] = a.key;
                    break;
                }
            }
        }
        if (next.join("|") !== deskKeys.join("|"))
            deskKeys = next;
    }
    onVisibleListChanged: assignDesks()
    Component.onCompleted: assignDesks()

    // Personalidade de cada agente no estúdio: velocidade, jeito de andar, roteiro quando está ocioso
    // (lugares + ação + duração em ticks de ~0,4 s), ritmo de digitação e o símbolo que solta trabalhando.
    // Lugares: desk (o próprio PC), coffee, window, shelf, plant, neighbor (PC de outro agente), mid, left, right.
    readonly property var personas: ({
        "claude":      { speed: 2.0, tempo: 1, glyph: "✻", beats: [
            { at: "desk", act: "sit", t: 14 }, { at: "coffee", act: "sip", t: 10 }, { at: "window", act: "look", t: 8 },
            { at: "desk", act: "sit", t: 12 }, { at: "shelf", act: "read", t: 12 }] },
        "codex":       { speed: 2.5, tempo: 2, glyph: ">_", float: true, beats: [
            { at: "desk", act: "sit", t: 10 }, { at: "desk", dx: 10, act: "stretch", t: 6 }, { at: "desk", dx: -10, act: "stretch", t: 6 },
            { at: "window", act: "stargaze", t: 14 }, { at: "desk", act: "nap", t: 16 }] },
        "chatgpt":     { speed: 2.5, tempo: 1, glyph: "Aa", beats: [
            { at: "desk", act: "sit", t: 8 }, { at: "neighbor", act: "chat", t: 12 }, { at: "coffee", act: "sip", t: 8 },
            { at: "neighbor", act: "chat", t: 10 }, { at: "mid", act: "think", t: 6 }] },
        "antigravity": { speed: 3.5, tempo: 1, glyph: "↑", hop: true, beats: [
            { at: "desk", act: "sit", t: 6 }, { at: "window", act: "stargaze", t: 8 }, { at: "shelf", act: "read", t: 6 },
            { at: "plant", act: "water", t: 6 }, { at: "desk", dx: 8, act: "stretch", t: 6 }] },
        "gemini":      { speed: 1.8, tempo: 2, glyph: "✦", beats: [
            { at: "window", act: "stargaze", t: 16 }, { at: "desk", act: "sit", t: 10 }, { at: "mid", act: "dance", t: 8 }] },
        "copilot":     { speed: 4.5, tempo: 1, glyph: "{}", beats: [
            { at: "left", act: "look", t: 3 }, { at: "right", act: "look", t: 3 }, { at: "desk", act: "sit", t: 10 },
            { at: "coffee", act: "sip", t: 6 }, { at: "plant", act: "water", t: 6 }] },
        "deepseek":    { speed: 1.5, tempo: 2, glyph: "∿", float: true, beats: [
            { at: "plant", act: "water", t: 10 }, { at: "desk", act: "sit", t: 12 }, { at: "coffee", act: "sip", t: 8 },
            { at: "desk", act: "nap", t: 14 }] },
        "cursor":      { speed: 3.0, tempo: 1, glyph: "▌", beats: [
            { at: "desk", act: "sit", t: 22 }, { at: "desk", dx: 9, act: "stretch", t: 6 }, { at: "coffee", act: "sip", t: 6 }] },
        "minerva":     { speed: 2.2, tempo: 2, glyph: "≡", beats: [
            { at: "shelf", act: "read", t: 18 }, { at: "window", act: "stargaze", t: 12 }, { at: "desk", act: "sit", t: 10 }] },
        "nod":         { speed: 2.8, tempo: 1, glyph: "⇢", beats: [
            { at: "coffee", act: "sip", t: 5 }, { at: "window", act: "look", t: 5 }, { at: "shelf", act: "read", t: 5 },
            { at: "plant", act: "water", t: 5 }, { at: "desk", act: "sit", t: 10 }] }
    })
    // robôs dos demais CLIs: três estilos sorteados de forma estável pelo nome do agente
    readonly property var genericPersonas: [
        { speed: 3.0, tempo: 1, glyph: "01", beats: [
            { at: "desk", act: "sit", t: 12 }, { at: "mid", act: "dance", t: 6 }, { at: "coffee", act: "sip", t: 8 }] },
        { speed: 2.0, tempo: 2, glyph: "#", beats: [
            { at: "shelf", act: "read", t: 12 }, { at: "desk", act: "sit", t: 12 }, { at: "window", act: "look", t: 8 }] },
        { speed: 3.8, tempo: 1, glyph: "»", hop: true, beats: [
            { at: "right", act: "look", t: 4 }, { at: "desk", act: "sit", t: 10 }, { at: "plant", act: "water", t: 6 },
            { at: "left", act: "look", t: 4 }] }
    ]
    function persona(agent) {
        if (!agent)
            return genericPersonas[0];
        const id = String(agent.id || agent.mascot || "");
        if (personas[id])
            return personas[id];
        if (id.indexOf("minerva") === 0)
            return personas.minerva;
        const m = String(agent.mascot || "");
        if (personas[m])
            return personas[m];
        return genericPersonas[idHash(id) % genericPersonas.length];
    }

    onTabChanged: if (tab !== "live") hoveredSlot = -1
    Connections {
        target: aw.host
        function onEditModeChanged() {
            if (aw.host.editMode)
                aw.hoveredSlot = -1;
        }
    }

    TextEdit {
        id: clipHelper
        visible: false
    }
    Timer {
        id: copiedTimer
        interval: 1600
        onTriggered: aw.copiedTag = ""
    }
    function copyToClipboard(txt, tag) {
        if (!txt) return;
        clipHelper.text = txt;
        clipHelper.selectAll();
        clipHelper.copy();
        aw.copiedTag = tag || txt;
        copiedTimer.restart();
    }

    Timer {
        id: animTimer
        interval: aw.visibleList.length > 0 ? 380 : 550
        repeat: true
        running: aw.visible && aw.tab === "live" && !aw.compact && !!aw.host.wallpaper.desktopVisible && !aw.host.focusMode
        onTriggered: aw.animTick = (aw.animTick + 1) % 64
    }
    // relógio dos quadros das spritesheets (8 fps), separado do passo de movimento (~0,4 s)
    property int frameTick: 0
    Timer {
        interval: 125
        repeat: true
        running: animTimer.running && aw.visibleList.length > 0
        onTriggered: aw.frameTick = (aw.frameTick + 1) % 840
    }
    readonly property var sheetMascots: ["claude", "antigravity", "chatgpt", "codex", "deepseek", "copilot", "gemini", "nod",
        "minerva", "minerva_dev", "cursor", "generic", "aider", "amp", "cline", "goose", "grok", "hermes", "kiro", "mistral",
        "opencode", "perplexity", "pi", "qwen", "warp", "windsurf"]
    function sheetSource(mascot) {
        const name = sheetMascots.indexOf(mascot) >= 0 ? mascot : "generic";
        return Qt.resolvedUrl(`../assets/agents/${name}_sheet.png`);
    }

    function stateColor(st) {
        if (st === "wait") return "#fbbf24";
        if (st === "edit") return "#4ade80";
        if (st === "read") return "#60a5fa";
        if (st === "run") return aw.t.accent;
        if (st === "think") return "#c084fc";
        return aw.t.inkDim;
    }

    function stateBadge(st) {
        if (st === "wait") return "Aguardando";
        if (st === "edit") return "Editando";
        if (st === "read") return "Lendo";
        if (st === "run") return "Executando";
        if (st === "think") return "Pensando";
        return "Pronto";
    }

    function mascotSource(mascot, st, tick) {
        const known = ["claude", "antigravity", "nod", "minerva_dev", "minerva", "codex", "gemini", "generic",
                       "deepseek", "copilot", "cursor", "chatgpt", "opencode", "hermes", "goose", "windsurf", "kiro",
                       "warp", "perplexity", "mistral", "qwen", "pi", "aider", "grok", "cline", "amp"];
        const name = known.indexOf(mascot) >= 0 ? mascot : "generic";
        let pose = "idle";
        if (st === "edit" || st === "read" || st === "run" || st === "think") {
            pose = (tick % 2 === 0) ? "work1" : "work2";
        } else if (st === "idle") {
            pose = (tick % 2 === 0) ? "walk1" : "walk2";
        }
        return Qt.resolvedUrl(`../assets/agents/${name}_${pose}.png`);
    }

    // dica flutuante ao passar o mouse sobre um mascote no palco
    Rectangle {
        id: stageTip
        readonly property bool active: !!aw.hoveredAgent && aw.tab === "live" && !aw.compact && !aw.host.editMode
        property bool armed: false
        onActiveChanged: {
            if (active) {
                tipHideDelay.stop();
                if (!armed)
                    tipDelay.restart();
            } else {
                tipDelay.stop();
                tipHideDelay.restart();
            }
        }
        Timer { id: tipDelay; interval: 140; onTriggered: if (stageTip.active) stageTip.armed = true }
        Timer { id: tipHideDelay; interval: 90; onTriggered: if (!stageTip.active) stageTip.armed = false }

        z: 1000
        anchors.horizontalCenter: parent.horizontalCenter
        y: -height - 8 + (armed ? 0 : 4)
        Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        opacity: armed ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 130 } }
        width: Math.min(aw.width, tipCol.implicitWidth + 22)
        height: tipCol.implicitHeight + 14
        radius: 10
        color: Qt.rgba(0.03, 0.045, 0.08, 0.96)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.10)

        Column {
            id: tipCol
            anchors.centerIn: parent
            width: Math.min(340, Math.max(tipTitle.implicitWidth, tipSub.implicitWidth))
            spacing: 2
            Text {
                id: tipTitle
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: {
                    const a = aw.hoveredAgent;
                    if (!a) return "";
                    const parts = [a.name || ""];
                    const n = Number(a.count || 1);
                    if (n > 1) {
                        const act = Number(a.active_count || 0);
                        parts.push(act > 0 ? `${act} de ${n} sessões ativas` : `${n} sessões`);
                    } else {
                        if (a.project && String(a.project).toLowerCase() !== String(a.name || "").toLowerCase())
                            parts.push(a.project);
                        parts.push(aw.stateBadge(a.state));
                    }
                    return parts.filter(Boolean).join(" · ");
                }
                color: aw.t.ink
                font.family: aw.t.font
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            Text {
                id: tipSub
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: aw.hoveredAgent ? (aw.hoveredAgent.focus || aw.hoveredAgent.task || aw.hoveredAgent.state_label || "") : ""
                color: aw.t.inkDim
                font.family: aw.t.font
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }
    }

    Rectangle {
        id: card
        width: parent.width
        height: col.implicitHeight + 30
        radius: aw.t.radius
        color: aw.t.glass
        border.width: 1
        border.color: aw.t.edge
        Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // reflexo sutil na borda superior para acabamento de vidro (simétrico ao Desempenho)
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 1
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.11) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 15
            spacing: 10

            // ----- cabeçalho -----
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    radius: 8
                    color: aw.host.agentsWaiting > 0
                        ? Qt.rgba(0.98, 0.75, 0.14, 0.16)
                        : Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.14)
                    border.width: 1
                    border.color: aw.host.agentsWaiting > 0
                        ? Qt.rgba(0.98, 0.75, 0.14, 0.34)
                        : Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.25)
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        source: Qt.resolvedUrl("../assets/agents/ai_icon.svg")
                        isMask: true
                        color: aw.host.agentsWaiting > 0 ? "#fbbf24" : aw.t.accent
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: "Agentes de IA"
                    color: aw.t.ink
                    font.family: aw.t.font
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }

                // alterna entre Estúdio Ao Vivo e Histórico recente
                Rectangle {
                    visible: aw.recentList.length > 0
                    Layout.preferredWidth: histTxt.implicitWidth + 14
                    Layout.preferredHeight: 22
                    radius: 11
                    color: aw.tab === "history"
                        ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.22)
                        : (histMa.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05))
                    border.width: 1
                    border.color: aw.tab === "history" ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.5) : Qt.rgba(1, 1, 1, 0.08)
                    Text {
                        id: histTxt
                        anchors.centerIn: parent
                        text: aw.tab === "history" ? "Estúdio" : "Histórico"
                        color: aw.tab === "history" ? aw.t.accent : aw.t.inkDim
                        font.family: aw.t.font
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    MouseArea {
                        id: histMa
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !aw.host.editMode
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            aw.hoveredSlot = -1;
                            aw.tab = (aw.tab === "live" ? "history" : "live");
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: badgeTxt.implicitWidth + 14
                    Layout.preferredHeight: 22
                    radius: 11
                    color: aw.host.agentsWaiting > 0
                        ? Qt.rgba(0.98, 0.75, 0.14, 0.16)
                        : (aw.workingCount > 0
                            ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.14)
                            : Qt.rgba(1, 1, 1, 0.06))
                    border.width: 1
                    border.color: aw.host.agentsWaiting > 0
                        ? Qt.rgba(0.98, 0.75, 0.14, 0.45)
                        : (aw.workingCount > 0
                            ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.35)
                            : Qt.rgba(1, 1, 1, 0.08))

                    Text {
                        id: badgeTxt
                        anchors.centerIn: parent
                        text: {
                            if (aw.host.agentsWaiting > 0)
                                return `${aw.host.agentsWaiting} aguardando`;
                            if (aw.workingCount > 0)
                                return `${aw.workingCount} trabalhando`;
                            if (aw.list.length > 0)
                                return aw.list.length === 1 ? "1 pronto" : `${aw.list.length} prontos`;
                            return "Em espera";
                        }
                        color: aw.host.agentsWaiting > 0 ? "#fbbf24" : (aw.workingCount > 0 ? aw.t.accent : aw.t.inkDim)
                        font.family: aw.t.font
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                    }
                }
            }

            // ---------- ABA 1: ESTÚDIO PIXEL-ART + AGENTES AO VIVO ----------
            ColumnLayout {
                visible: aw.tab === "live"
                Layout.fillWidth: true
                spacing: 10

                // palco pixel-art retrô (180x68 nativo exibido com escala inteira 2x, sempre limpo)
                Rectangle {
                    id: stage
                    visible: !aw.compact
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
                        source: Qt.resolvedUrl("../assets/agents/studio_bg.png")
                        smooth: false
                        fillMode: Image.PreserveAspectCrop
                    }

                    // vapor suave e calmo subindo da xícara de café
                    Repeater {
                        model: 2
                        delegate: Rectangle {
                            required property int index
                            readonly property int step: (aw.animTick + index * 3) % 6
                            x: Math.round(stage.bgOffX + (20 + (index === 0 ? 0 : 1.5)) * stage.bgScale)
                            y: Math.round((29 - step * 1.3) * stage.bgScale)
                            width: Math.max(2, Math.round(stage.bgScale))
                            height: Math.max(2, Math.round(stage.bgScale))
                            color: "#cbd5e1"
                            opacity: Math.max(0, 0.55 - step * 0.09)
                        }
                    }

                    // destaque sutil no chão do PC selecionado
                    Repeater {
                        model: 4
                        delegate: Rectangle {
                            required property int index
                            readonly property var agent: aw.deskAgents[index]
                            readonly property real cx: stage.bgOffX + stage.deskCenters[index] * stage.bgScale
                            visible: !!agent && aw.expandedKey === agent.key
                            x: Math.round(cx - 12 * stage.bgScale)
                            y: Math.round(50 * stage.bgScale)
                            width: Math.round(24 * stage.bgScale)
                            height: Math.round(2 * stage.bgScale)
                            radius: 1
                            color: agent ? aw.stateColor(agent.state) : aw.t.accent
                            opacity: 0.72
                        }
                    }

                    // um ator por PC: entra pela porta, ocupa sempre o mesmo PC e, ocioso, segue o roteiro da sua personalidade
                    Repeater {
                        model: 4
                        delegate: Item {
                            id: actor
                            required property int index
                            anchors.fill: parent

                            readonly property var agent: aw.deskAgents[index]
                            readonly property string agentKey: agent ? String(agent.key) : ""
                            readonly property var pers: aw.persona(agent)
                            readonly property string st: agent ? (agent.state || "idle") : "idle"
                            readonly property bool isWorking: st !== "idle"
                            readonly property real sc: stage.bgScale
                            readonly property real deskNative: stage.deskCenters[index]

                            // estado do passeio (unidades nativas do cenário 180x68)
                            property real posX: deskNative
                            property bool moving: false
                            property bool facingLeft: false
                            property int beatIdx: 0
                            property int arrivedBeat: -1
                            property int beatLeft: 0
                            property string act: ""
                            property bool teleport: false
                            readonly property bool atDesk: !moving && Math.abs(posX - deskNative) < 0.5
                            readonly property bool seated: atDesk && (isWorking || act === "sit" || act === "nap")
                            readonly property bool isHovered: actorMa.containsMouse && !aw.host.editMode
                            readonly property int tick: aw.animTick + index * 5

                            onAgentKeyChanged: {
                                if (!agentKey)
                                    return;
                                // chega pela porta mais próxima do seu PC
                                teleport = true;
                                posX = index < 2 ? -10 : 190;
                                facingLeft = index >= 2;
                                moving = true;
                                beatIdx = aw.idHash(agentKey) % Math.max(1, pers.beats.length);
                                arrivedBeat = -1;
                                act = "";
                            }

                            function spot(b) {
                                const off = index * 2;
                                let x = deskNative;
                                if (b.at === "coffee") x = 31 + off;
                                else if (b.at === "window") x = 38 + off;
                                else if (b.at === "shelf") x = 158 - off;
                                else if (b.at === "plant") x = 154 - off;
                                else if (b.at === "mid") x = deskNative + (index < 3 ? 16 : -16);
                                else if (b.at === "left") x = 40;
                                else if (b.at === "right") x = 158;
                                else if (b.at === "neighbor") {
                                    let best = -1;
                                    for (let d = 0; d < 4; d++)
                                        if (d !== index && aw.deskAgents[d] && (best < 0 || Math.abs(d - index) < Math.abs(best - index)))
                                            best = d;
                                    x = best < 0 ? 31 + off : stage.deskCenters[best] + (best < index ? 11 : -11);
                                }
                                return x + (b.dx || 0);
                            }
                            function faceFor(b) {
                                if (b.at === "window" || b.at === "coffee" || b.at === "left") return true;
                                if (b.at === "neighbor") return spot(b) > deskNative ? false : true;
                                return false;
                            }

                            function step() {
                                if (!agent || isHovered)
                                    return;
                                teleport = false;
                                const beats = pers.beats;
                                const b = beats[beatIdx % beats.length];
                                const goal = isWorking ? deskNative : spot(b);
                                const d = goal - posX;
                                if (Math.abs(d) > 0.01) {
                                    const v = isWorking ? Math.max(pers.speed, 4.5) : pers.speed;  // chegou tarefa: volta correndo ao PC
                                    posX = Math.abs(d) <= v ? goal : posX + (d > 0 ? v : -v);
                                    facingLeft = d < 0;
                                    moving = Math.abs(goal - posX) > 0.01;
                                    act = "";
                                    if (moving)
                                        return;
                                }
                                moving = false;
                                if (isWorking) {
                                    act = "";
                                    facingLeft = false;
                                    return;
                                }
                                if (arrivedBeat !== beatIdx) {
                                    arrivedBeat = beatIdx;
                                    beatLeft = b.t;
                                    act = b.act;
                                    facingLeft = (b.act === "sit" || b.act === "nap") ? false : faceFor(b);
                                    return;
                                }
                                if (act === "dance")
                                    facingLeft = !facingLeft;
                                beatLeft -= 1;
                                if (beatLeft <= 0)
                                    beatIdx = (beatIdx + 1) % beats.length;
                            }

                            Connections {
                                target: aw
                                function onAnimTickChanged() { actor.step(); }
                            }

                            // tela do PC: cor do estado trabalhando, ligada em repouso quando o dono está sentado, apagada se ele cochila
                            Rectangle {
                                readonly property real cx: stage.bgOffX + actor.deskNative * actor.sc
                                visible: !!actor.agent && (actor.isWorking || (actor.seated && actor.act === "sit"))
                                x: Math.round(cx - 5 * actor.sc)
                                y: Math.round(28 * actor.sc)
                                width: Math.round(10 * actor.sc)
                                height: Math.round(6 * actor.sc)
                                color: actor.isWorking ? aw.stateColor(actor.st) : "#1e3a5f"
                                opacity: actor.isWorking ? ((aw.animTick % 2 === 0) ? 0.48 : 0.72) : 0.55
                            }

                            // símbolo característico do agente subindo ao lado do monitor enquanto trabalha
                            // (não aparece com o balão de "pensando"/"aguardando", para os dois não se encavalarem)
                            Text {
                                readonly property int ph: (actor.tick % 8)
                                visible: !!actor.agent && actor.isWorking && actor.atDesk && actor.st !== "wait" && actor.st !== "think" && ph < 4
                                text: actor.pers.glyph
                                x: Math.round(stage.bgOffX + (actor.deskNative + 7) * actor.sc)
                                y: Math.round((29 - ph * 2) * actor.sc)
                                color: aw.stateColor(actor.st)
                                opacity: 0.9 - ph * 0.2
                                font.family: aw.t.font
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }

                            // contador de sessões embaixo do PC do agente (nunca cobre o mascote nem os vizinhos)
                            Rectangle {
                                readonly property int n: actor.agent ? Number(actor.agent.count || 1) : 1
                                readonly property int act: actor.agent ? Number(actor.agent.active_count || 0) : 0
                                visible: n > 1
                                x: Math.round(stage.bgOffX + actor.deskNative * actor.sc - width / 2)
                                y: Math.round(56 * actor.sc)
                                width: Math.max(14, cntTxt.implicitWidth + 7)
                                height: 13
                                radius: 6.5
                                color: act > 0 ? aw.stateColor(actor.st) : Qt.rgba(0.14, 0.17, 0.25, 0.95)
                                border.width: 1
                                border.color: Qt.rgba(0.03, 0.045, 0.08, 0.9)
                                Text {
                                    id: cntTxt
                                    anchors.centerIn: parent
                                    text: parent.act > 0 && parent.act < parent.n ? `${parent.act}/${parent.n}` : `${parent.n}`
                                    color: parent.act > 0 ? "#0b1020" : "#e2e8f0"
                                    font.family: aw.t.font
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                    font.features: { "tnum": 1 }
                                }
                            }

                            Item {
                                id: body
                                visible: !!actor.agent
                                width: 32
                                height: 32
                                // flutuar (nuvem do Codex, baleia) e o saltinho de quem espera; o resto vem dos quadros
                                readonly property real bob: {
                                    if (actor.pers.float && !actor.seated)
                                        return (Math.floor(aw.frameTick / 4) + actor.index) % 4 < 2 ? -actor.sc : 0;
                                    if (actor.st === "wait" && aw.animTick % 2 === 1)
                                        return -3;
                                    return 0;
                                }
                                x: Math.round(stage.bgOffX + actor.posX * actor.sc - 16)
                                y: Math.round((actor.seated ? 34 : 38) * actor.sc + bob)

                                Behavior on x {
                                    enabled: !actor.teleport
                                    NumberAnimation { duration: animTimer.interval; easing.type: Easing.Linear }
                                }
                                Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutQuad } }

                                // spritesheet 16x18 por quadro (exibida em 2x): linha = animação, coluna = quadro
                                readonly property int sheetRow: {
                                    if (!actor.agent || actor.isHovered)
                                        return 0;
                                    if (actor.moving)
                                        return actor.pers.hop ? 4 : 1;
                                    if (actor.isWorking && actor.st !== "wait")
                                        return 2;
                                    if (actor.act === "nap")
                                        return 3;
                                    if (actor.act === "stretch" || actor.act === "dance")
                                        return 4;
                                    return 0;
                                }
                                readonly property int sheetCol: {
                                    const f = aw.frameTick + actor.index * 3;
                                    if (!actor.agent || actor.isHovered)
                                        return 0;
                                    if (sheetRow === 1)  // cadência do passo acompanha a velocidade de cada um
                                        return Math.floor(f * actor.pers.speed / 3) % 4;
                                    if (sheetRow === 2)
                                        return Math.floor(f / actor.pers.tempo) % 4;
                                    if (sheetRow === 3)
                                        return Math.floor(f / 5) % 4;
                                    if (sheetRow === 4)
                                        return Math.floor(f / 2) % 4;
                                    return Math.floor(f / 3) % 8;
                                }
                                Item {
                                    x: 0
                                    y: -4
                                    width: 32
                                    height: 36
                                    clip: true
                                    transform: Scale { origin.x: 16; xScale: actor.facingLeft ? -1 : 1 }
                                    Image {
                                        source: actor.agent ? aw.sheetSource(actor.agent.mascot) : ""
                                        width: 256
                                        height: 180
                                        x: -body.sheetCol * 32
                                        y: -body.sheetRow * 36
                                        smooth: false
                                        asynchronous: false
                                        cache: true
                                    }
                                }

                                // xícara de café com fumacinha
                                Rectangle {
                                    visible: !actor.moving && actor.act === "sip"
                                    x: actor.facingLeft ? -2 * actor.sc : 15 * actor.sc
                                    y: (actor.tick % 6 < 3 ? 7 : 8) * actor.sc
                                    width: 3 * actor.sc
                                    height: 3 * actor.sc
                                    color: "#e2e8f0"
                                    Rectangle {
                                        x: actor.sc
                                        y: -2 * actor.sc
                                        width: actor.sc
                                        height: actor.sc
                                        color: "#94a3b8"
                                        opacity: actor.tick % 2 === 0 ? 0.8 : 0.3
                                    }
                                }

                                // livro aberto
                                Rectangle {
                                    visible: !actor.moving && actor.act === "read"
                                    x: actor.facingLeft ? -3 * actor.sc : 14 * actor.sc
                                    y: 7 * actor.sc
                                    width: 5 * actor.sc
                                    height: 4 * actor.sc
                                    color: ["#d97757", "#60a5fa", "#fbbf24", "#a78bfa"][actor.index]
                                    Rectangle {
                                        x: 2 * actor.sc
                                        width: actor.sc
                                        height: parent.height
                                        color: "#f8fafc"
                                        opacity: 0.8
                                    }
                                }

                                // gotinhas regando a planta
                                Repeater {
                                    model: 2
                                    delegate: Rectangle {
                                        required property int index
                                        visible: !actor.moving && actor.act === "water"
                                        x: (17 + index * 2) * actor.sc
                                        y: (8 + ((actor.tick + index * 2) % 4) * 2) * actor.sc
                                        width: actor.sc
                                        height: actor.sc
                                        color: "#67e8f9"
                                    }
                                }

                                // pensamento do momento ocioso (zz, estrelas, conversa, ideia, música)
                                Text {
                                    readonly property string glyph: {
                                        if (actor.moving || actor.isWorking)
                                            return "";
                                        if (actor.act === "nap") return ["z", "zz", "zzz"][Math.floor(actor.tick / 2) % 3];
                                        if (actor.act === "stargaze") return actor.tick % 3 === 0 ? "✧" : "✦";
                                        if (actor.act === "chat") return actor.tick % 4 < 2 ? "…" : "!";
                                        if (actor.act === "think") return "?";
                                        if (actor.act === "dance") return "♪";
                                        if (actor.act === "look") return "☾";
                                        return "";
                                    }
                                    visible: glyph !== ""
                                    text: glyph
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.horizontalCenterOffset: actor.facingLeft ? -6 : 6
                                    y: -11 - (actor.tick % 4 < 2 ? 1 : 0)
                                    color: actor.act === "stargaze" || actor.act === "look" ? "#fde68a" : "#cbd5e1"
                                    opacity: 0.85
                                    font.family: aw.t.font
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                }

                                // balão de atenção (!) ou pensando (…)
                                Rectangle {
                                    visible: !!actor.agent && actor.atDesk && (actor.st === "wait" || actor.st === "think")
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
                                    id: actorMa
                                    anchors.fill: parent
                                    anchors.margins: -5
                                    hoverEnabled: true
                                    enabled: !!actor.agent && !aw.host.editMode
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: aw.hoveredSlot = actor.index
                                    onExited: if (aw.hoveredSlot === actor.index) aw.hoveredSlot = -1
                                    onClicked: if (actor.agent) aw.expandedKey = (aw.expandedKey === actor.agent.key) ? "" : actor.agent.key
                                }
                            }
                        }
                    }
                }

                // painel de espera calmo e organizado (substitui o antigo aviso "Nenhum agente em uso agora")
                Rectangle {
                    id: standbyBox
                    visible: aw.visibleList.length === 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: standbyCol.implicitHeight + 20
                    radius: 13
                    color: Qt.rgba(1, 1, 1, 0.026)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.055)

                    ColumnLayout {
                        id: standbyCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            Rectangle {
                                Layout.preferredWidth: 7
                                Layout.preferredHeight: 7
                                radius: 4
                                color: aw.t.inkFaint
                            }

                            Text {
                                Layout.fillWidth: true
                                text: "Estúdio em espera"
                                color: aw.t.ink
                                font.family: aw.t.font
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Text {
                                text: aw.sessionsToday > 0
                                    ? `${aw.sessionsToday} ${aw.sessionsToday === 1 ? "sessão hoje" : "sessões hoje"}`
                                    : "Pronto para iniciar"
                                color: aw.t.inkDim
                                font.family: aw.t.font
                                font.pixelSize: 11
                                font.features: { "tnum": 1 }
                            }
                        }

                        Rectangle {
                            visible: aw.launchers.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: Qt.rgba(1, 1, 1, 0.055)
                        }

                        Flow {
                            visible: aw.launchers.length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: aw.launchers
                                delegate: Rectangle {
                                    id: launchChip
                                    required property var modelData
                                    width: launchRow.implicitWidth + 14
                                    height: 26
                                    radius: 8
                                    color: launchMa.containsMouse
                                        ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.16)
                                        : Qt.rgba(1, 1, 1, 0.045)
                                    border.width: 1
                                    border.color: launchMa.containsMouse
                                        ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.42)
                                        : Qt.rgba(1, 1, 1, 0.07)

                                    Row {
                                        id: launchRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        Image {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 14
                                            height: 14
                                            source: aw.mascotSource(launchChip.modelData.mascot, "idle", 0)
                                            smooth: false
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: launchChip.modelData.name || ""
                                            color: launchMa.containsMouse ? aw.t.ink : aw.t.inkDim
                                            font.family: aw.t.font
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                        }
                                    }

                                    MouseArea {
                                        id: launchMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        enabled: !aw.host.editMode
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: aw.host.openOrFocusAgent(launchChip.modelData.id)
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: aw.recentList.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: Qt.rgba(1, 1, 1, 0.055)
                        }

                        Rectangle {
                            id: lastPeek
                            visible: aw.recentList.length > 0
                            readonly property var item: aw.recentList.length > 0 ? aw.recentList[0] : ({})
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            radius: 7
                            color: peekMa.containsMouse ? Qt.rgba(1, 1, 1, 0.05) : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                spacing: 7

                                Image {
                                    Layout.preferredWidth: 14
                                    Layout.preferredHeight: 14
                                    source: aw.mascotSource(lastPeek.item.mascot || "generic", "idle", 0)
                                    smooth: false
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: lastPeek.item.title || "Última sessão"
                                    color: aw.t.inkDim
                                    font.family: aw.t.font
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }

                                Text {
                                    text: aw.copiedTag === "standby_last"
                                        ? "Copiado!"
                                        : [lastPeek.item.agent || "", lastPeek.item.ago || ""].filter(Boolean).join(" · ")
                                    color: aw.copiedTag === "standby_last" ? "#4ade80" : aw.t.inkFaint
                                    font.family: aw.t.font
                                    font.pixelSize: 10
                                    font.features: { "tnum": 1 }
                                }
                            }

                            MouseArea {
                                id: peekMa
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !aw.host.editMode
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (lastPeek.item.resume_cmd)
                                        aw.copyToClipboard(lastPeek.item.resume_cmd, "standby_last");
                                    else
                                        aw.tab = "history";
                                }
                            }
                        }
                    }
                }

                // lista útil dos agentes ativos no momento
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
                            readonly property string projName: {
                                const p = String(modelData.project || "").trim();
                                const n = String(modelData.name || "").trim();
                                return (p && p.toLowerCase() !== n.toLowerCase()) ? p : "";
                            }
                            readonly property string lineTwo: String(modelData.focus || modelData.task || modelData.title || "")
                            readonly property bool hasDistinctTitle: !!(modelData.title && modelData.title !== lineTwo)
                            readonly property int stepsDone: Number(modelData.steps_done || 0)
                            readonly property int stepsTotal: Number(modelData.steps_total || 0)
                            readonly property var stepItems: (modelData.steps && modelData.steps.length !== undefined) ? Array.prototype.slice.call(modelData.steps, 0, 3) : []
                            readonly property var sessions: (modelData.sessions && modelData.sessions.length !== undefined) ? Array.prototype.slice.call(modelData.sessions) : []
                            readonly property bool multi: sessions.length > 1
                            readonly property var activeSessions: sessions.filter(x => x.state !== "idle")
                            readonly property var idleSessions: sessions.filter(x => x.state === "idle")
                            // no modo recolhido mostra só as tarefas em andamento; expandido mostra todas
                            readonly property var shownSessions: !multi ? [] : (expanded ? sessions.slice(0, 8) : (activeSessions.length > 0 ? activeSessions.slice(0, 4) : sessions.slice(0, 1)))
                            readonly property int hiddenSessions: multi ? sessions.length - shownSessions.length : 0

                            Layout.fillWidth: true
                            Layout.preferredHeight: cardCol.implicitHeight + 11
                            clip: true
                            radius: 10
                            color: rowArea.containsMouse || expanded
                                ? Qt.rgba(1, 1, 1, 0.055)
                                : Qt.rgba(1, 1, 1, 0.028)
                            border.width: 1
                            border.color: modelData.state === "wait"
                                ? Qt.rgba(0.98, 0.75, 0.14, 0.40)
                                : (expanded ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.28) : Qt.rgba(1, 1, 1, 0.055))

                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            ColumnLayout {
                                id: cardCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                anchors.topMargin: 5
                                spacing: 3

                                // linha 1: status dot + nome + projeto + badge de estado + razão de etapas
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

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
                                        visible: rowCard.multi || rowCard.projName !== ""
                                        Layout.fillWidth: true
                                        text: rowCard.multi
                                            ? (rowCard.activeSessions.length > 0
                                                ? `· ${rowCard.activeSessions.length} de ${rowCard.sessions.length} sessões ativas`
                                                : `· ${rowCard.sessions.length} sessões abertas`)
                                            : `· ${rowCard.projName}`
                                        color: aw.t.inkFaint
                                        font.family: aw.t.font
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }

                                    Item {
                                        visible: !rowCard.multi && rowCard.projName === ""
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        visible: !rowCard.multi && rowCard.stepsTotal > 0
                                        text: `${rowCard.stepsDone}/${rowCard.stepsTotal}`
                                        color: aw.t.inkDim
                                        font.family: aw.t.font
                                        font.pixelSize: 10
                                        font.features: { "tnum": 1 }
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: stBadgeTxt.implicitWidth + 10
                                        Layout.preferredHeight: 16
                                        radius: 5
                                        color: Qt.rgba(rowCard.stCol.r, rowCard.stCol.g, rowCard.stCol.b, 0.14)
                                        Text {
                                            id: stBadgeTxt
                                            anchors.centerIn: parent
                                            text: aw.stateBadge(rowCard.modelData.state)
                                            color: rowCard.stCol
                                            font.family: aw.t.font
                                            font.pixelSize: 10
                                            font.weight: Font.Medium
                                        }
                                    }
                                }

                                // linha 2: tarefa/foco concreto (com várias sessões vira a lista organizada abaixo)
                                Text {
                                    visible: !rowCard.multi
                                    Layout.fillWidth: true
                                    text: rowCard.lineTwo
                                    color: rowCard.modelData.state === "wait" ? "#fef08a" : aw.t.inkDim
                                    font.family: aw.t.font
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }

                                // tarefas de cada sessão do mesmo agente, organizadas (ativas primeiro)
                                ColumnLayout {
                                    visible: rowCard.multi
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Repeater {
                                        model: rowCard.shownSessions
                                        delegate: RowLayout {
                                            id: sessRow
                                            required property var modelData
                                            readonly property color sc: aw.stateColor(modelData.state)
                                            readonly property string label: {
                                                const t = String(modelData.title || "").trim();
                                                const p = String(modelData.project || "").trim();
                                                return t || p || "Sessão";
                                            }
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Rectangle {
                                                Layout.preferredWidth: 3
                                                Layout.preferredHeight: 12
                                                radius: 1.5
                                                color: sessRow.modelData.state === "idle" ? Qt.rgba(1, 1, 1, 0.14) : sessRow.sc
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 60
                                                text: sessRow.label
                                                color: sessRow.modelData.state === "idle" ? aw.t.inkDim : aw.t.ink
                                                font.family: aw.t.font
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.maximumWidth: 150
                                                text: {
                                                    const m = sessRow.modelData;
                                                    if (m.state === "idle")
                                                        return m.project && m.project !== sessRow.label ? m.project : "Pronto";
                                                    const sd = Number(m.steps_done || 0), stt = Number(m.steps_total || 0);
                                                    return (stt > 0 ? `${sd}/${stt} · ` : "") + (m.task || aw.stateBadge(m.state));
                                                }
                                                color: sessRow.modelData.state === "wait" ? "#fef08a" : (sessRow.modelData.state === "idle" ? aw.t.inkFaint : sessRow.sc)
                                                font.family: aw.t.font
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    Text {
                                        visible: rowCard.hiddenSessions > 0
                                        Layout.leftMargin: 9
                                        text: {
                                            const n = rowCard.hiddenSessions;
                                            const allIdle = rowCard.activeSessions.length <= rowCard.shownSessions.filter(x => x.state !== "idle").length;
                                            if (!allIdle) return `+${n} ${n === 1 ? "sessão" : "sessões"}`;
                                            return n === 1 ? "+1 sessão pronta" : `+${n} sessões prontas`;
                                        }
                                        color: aw.t.inkFaint
                                        font.family: aw.t.font
                                        font.pixelSize: 10
                                    }
                                }

                                // barra fina de progresso quando há etapas rastreadas
                                Rectangle {
                                    visible: !rowCard.multi && rowCard.stepsTotal > 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 2
                                    radius: 1
                                    color: Qt.rgba(1, 1, 1, 0.08)
                                    Rectangle {
                                        readonly property real ratio: rowCard.stepsTotal > 0 ? Math.max(0, Math.min(1, rowCard.stepsDone / rowCard.stepsTotal)) : 0
                                        width: ratio > 0 ? Math.max(4, parent.width * ratio) : 0
                                        height: parent.height
                                        radius: parent.radius
                                        color: rowCard.stCol
                                        Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                                    }
                                }

                                // título completo da conversa quando diferente do foco (modo expandido)
                                Text {
                                    visible: rowCard.expanded && !rowCard.multi && rowCard.hasDistinctTitle
                                    Layout.fillWidth: true
                                    Layout.topMargin: 2
                                    text: rowCard.modelData.title || ""
                                    color: aw.t.ink
                                    font.family: aw.t.font
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }

                                // prévia do checklist de etapas (modo expandido)
                                ColumnLayout {
                                    visible: rowCard.expanded && !rowCard.multi && rowCard.stepItems.length > 0
                                    Layout.fillWidth: true
                                    Layout.topMargin: 2
                                    spacing: 2

                                    Repeater {
                                        model: rowCard.stepItems
                                        delegate: RowLayout {
                                            id: stItem
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Rectangle {
                                                Layout.preferredWidth: 5
                                                Layout.preferredHeight: 5
                                                radius: 3
                                                color: stItem.modelData.status === "done"
                                                    ? "#4ade80"
                                                    : (stItem.modelData.status === "in_progress" ? aw.t.accent : aw.t.inkFaint)
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: stItem.modelData.title || ""
                                                color: stItem.modelData.status === "in_progress" ? aw.t.ink : aw.t.inkDim
                                                font.family: aw.t.font
                                                font.pixelSize: 10
                                                font.strikeout: stItem.modelData.status === "done"
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }

                                // linha final (expandida): modelo/contexto/uptime + ações rápidas
                                RowLayout {
                                    visible: rowCard.expanded
                                    Layout.fillWidth: true
                                    Layout.topMargin: 2
                                    spacing: 5

                                    Text {
                                        Layout.fillWidth: true
                                        text: {
                                            const parts = [];
                                            if (rowCard.modelData.meta) parts.push(rowCard.modelData.meta);
                                            const subs = Number(rowCard.modelData.subagents || 0);
                                            if (subs > 0) parts.push(`${subs} subagente${subs > 1 ? "s" : ""}`);
                                            const up = Number(rowCard.modelData.uptime_min || 0);
                                            if (up > 0) parts.push(`${up}m`);
                                            if (parts.length === 0) parts.push(rowCard.modelData.state_label || "Ativo");
                                            return parts.join(" · ");
                                        }
                                        color: aw.t.inkDim
                                        font.family: aw.t.font
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        visible: !!(rowCard.modelData.can_focus)
                                        Layout.preferredWidth: focusLbl.implicitWidth + 12
                                        Layout.preferredHeight: 19
                                        radius: 6
                                        color: focusMa.containsMouse
                                            ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.25)
                                            : Qt.rgba(1, 1, 1, 0.08)
                                        Text {
                                            id: focusLbl
                                            anchors.centerIn: parent
                                            text: "Focar"
                                            color: focusMa.containsMouse ? aw.t.accent : aw.t.ink
                                            font.family: aw.t.font
                                            font.pixelSize: 10
                                        }
                                        MouseArea {
                                            id: focusMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: !aw.host.editMode
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: aw.host.openOrFocusAgent(rowCard.modelData.id)
                                        }
                                    }

                                    Rectangle {
                                        visible: !!(rowCard.modelData.resume_cmd)
                                        Layout.preferredWidth: copyLbl.implicitWidth + 12
                                        Layout.preferredHeight: 19
                                        radius: 6
                                        color: copyMa.containsMouse
                                            ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.25)
                                            : Qt.rgba(1, 1, 1, 0.08)
                                        Text {
                                            id: copyLbl
                                            anchors.centerIn: parent
                                            text: aw.copiedTag === rowCard.modelData.key ? "Copiado!" : "Retomar"
                                            color: aw.copiedTag === rowCard.modelData.key ? "#4ade80" : aw.t.ink
                                            font.family: aw.t.font
                                            font.pixelSize: 10
                                        }
                                        MouseArea {
                                            id: copyMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: !aw.host.editMode
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: aw.copyToClipboard(rowCard.modelData.resume_cmd, rowCard.modelData.key)
                                        }
                                    }

                                    Rectangle {
                                        visible: !!(rowCard.modelData.cwd)
                                        Layout.preferredWidth: dirLbl.implicitWidth + 12
                                        Layout.preferredHeight: 19
                                        radius: 6
                                        color: dirMa.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.08)
                                        Text {
                                            id: dirLbl
                                            anchors.centerIn: parent
                                            text: "Pasta"
                                            color: aw.t.ink
                                            font.family: aw.t.font
                                            font.pixelSize: 10
                                        }
                                        MouseArea {
                                            id: dirMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: !aw.host.editMode
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: Qt.openUrlExternally("file://" + rowCard.modelData.cwd)
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                z: -1
                                hoverEnabled: true
                                enabled: !aw.host.editMode
                                cursorShape: Qt.PointingHandCursor
                                onClicked: aw.expandedKey = rowCard.expanded ? "" : rowCard.modelData.key
                            }
                        }
                    }
                }
            }

            // ---------- ABA 2: HISTÓRICO RECENTE DE CONVERSAS ----------
            ColumnLayout {
                visible: aw.tab === "history"
                Layout.fillWidth: true
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2
                    Text {
                        Layout.fillWidth: true
                        text: aw.sessionsToday > 0
                            ? `Hoje · ${aw.sessionsToday} ${aw.sessionsToday === 1 ? "sessão" : "sessões"}`
                            : "Sessões recentes"
                        color: aw.t.inkDim
                        font.family: aw.t.font
                        font.pixelSize: 11
                        font.features: { "tnum": 1 }
                    }
                    Text {
                        text: "Clique para copiar ou abrir"
                        color: aw.t.inkFaint
                        font.family: aw.t.font
                        font.pixelSize: 10
                    }
                }

                Repeater {
                    model: aw.recentList
                    delegate: Rectangle {
                        id: hRow
                        required property int index
                        required property var modelData
                        readonly property string tag: "hist_" + index
                        readonly property bool canCopy: !!(modelData.resume_cmd)
                        readonly property bool canFocus: modelData.id === "antigravity"

                        Layout.fillWidth: true
                        Layout.preferredHeight: 42
                        radius: 9
                        color: hMa.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(1, 1, 1, 0.03)
                        border.width: 1
                        border.color: modelData.running ? Qt.rgba(aw.t.accent.r, aw.t.accent.g, aw.t.accent.b, 0.32) : Qt.rgba(1, 1, 1, 0.05)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 9
                            anchors.rightMargin: 10
                            spacing: 9

                            Image {
                                Layout.preferredWidth: 18
                                Layout.preferredHeight: 18
                                source: aw.mascotSource(hRow.modelData.mascot, hRow.modelData.running ? "run" : "idle", 0)
                                smooth: false
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                Text {
                                    Layout.fillWidth: true
                                    text: hRow.modelData.title || "Sessão"
                                    color: aw.t.ink
                                    font.family: aw.t.font
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: {
                                        const parts = [hRow.modelData.agent || ""];
                                        if (hRow.modelData.project) parts.push(hRow.modelData.project);
                                        if (hRow.modelData.meta) parts.push(hRow.modelData.meta);
                                        return parts.filter(Boolean).join(" · ");
                                    }
                                    color: aw.t.inkDim
                                    font.family: aw.t.font
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }

                            Text {
                                text: aw.copiedTag === hRow.tag ? "Copiado!" : (hRow.modelData.ago || "")
                                color: aw.copiedTag === hRow.tag ? "#4ade80" : (hRow.modelData.running ? aw.t.accent : aw.t.inkFaint)
                                font.family: aw.t.font
                                font.pixelSize: 10
                                font.weight: hRow.modelData.running || aw.copiedTag === hRow.tag ? Font.Medium : Font.Normal
                                font.features: { "tnum": 1 }
                            }
                        }

                        MouseArea {
                            id: hMa
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !aw.host.editMode
                            cursorShape: (hRow.canCopy || hRow.canFocus) ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (hRow.canCopy)
                                    aw.copyToClipboard(hRow.modelData.resume_cmd, hRow.tag);
                                else if (hRow.canFocus)
                                    aw.host.openOrFocusAgent("antigravity");
                            }
                        }
                    }
                }

                Text {
                    visible: aw.recentList.length === 0
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    padding: 16
                    text: "Nenhuma conversa recente encontrada"
                    color: aw.t.inkDim
                    font.family: aw.t.font
                    font.pixelSize: 11
                }
            }
        }
    }
}
