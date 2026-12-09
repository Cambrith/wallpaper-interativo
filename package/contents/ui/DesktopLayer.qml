/*
 * Camada de widgets criada dentro da janela da área de trabalho (acima dos ícones).
 * Ela própria não captura o mouse: só os widgets (relógio, player, canto e painel) recebem cliques.
 */
import QtQuick
import QtCore
import QtQml
import Qt.labs.folderlistmodel
import org.kde.plasma.plasma5support as P5Support

Item {
    id: layer

    required property var wallpaper
    readonly property var cfg: wallpaper.configuration

    anchors.fill: parent

    // modo "Organizar": widgets mostram contorno e podem ser arrastados sem segurar
    property bool editMode: false
    onEditModeChanged: if (editMode) weatherOpen = false
    // modo "Foco": escurece levemente a tela, silencia notificações e esconde controles desnecessários
    property bool focusMode: false
    property bool focusAutoEnabled: false
    property bool focusDndActive: false
    readonly property string focoScript: decodeURIComponent(Qt.resolvedUrl("../code/foco.py").toString().replace("file://", ""))

    function syncSystemDnd(enable) {
        if (wallpaper.isPreview)
            return;
        const want = !!enable && (cfg.FocusDoNotDisturb !== false);
        if (want) {
            runScript(focoScript, ["--enable", "--watch-plasma", "--reason", "Modo foco Pomodoro"], r => {
                layer.focusDndActive = !!(r && r.ok && r.inhibited);
                if (!layer.focusMode || layer.cfg.FocusDoNotDisturb === false)
                    layer.syncSystemDnd(false);
            });
        } else {
            runScript(focoScript, ["--disable"], r => {
                layer.focusDndActive = false;
                if (layer.focusMode && layer.cfg.FocusDoNotDisturb !== false)
                    layer.syncSystemDnd(true);
            });
        }
    }
    function setFocusMode(enabled, fromAuto) {
        const next = !!enabled;
        focusAutoEnabled = next ? !!fromAuto : false;
        if (focusMode !== next)
            focusMode = next;
    }
    onFocusModeChanged: {
        if (focusMode) {
            weatherOpen = false;
            if (typeof corner !== "undefined" && corner)
                corner.panelOpen = false;
            syncSystemDnd(true);
        } else {
            focusAutoEnabled = false;
            syncSystemDnd(false);
        }
    }
    function toggleFocus() { setFocusMode(!focusMode, false); }

    // detalhe flutuante do clima (aberto ao clicar na pílula do relógio)
    property bool weatherOpen: false
    function toggleWeather() {
        weatherOpen = !weatherOpen;
        if (weatherOpen && !weather.ready && !weather.loading)
            refreshWeather(false);
    }
    function openClockSettings() {
        weatherOpen = false;
        corner.openPanelAt("relogio");
    }
    function openPomodoroSettings() {
        weatherOpen = false;
        corner.openPanelAt("foco");
    }

    // linhas-guia exibidas enquanto um widget é arrastado (-1 = escondida)
    property real guideV: -1
    property real guideH: -1

    function openSettings() {
        weatherOpen = false;
        corner.openPanel();
    }

    // ---------- tema visual compartilhado ----------
    readonly property QtObject theme: QtObject {
        readonly property color accent: layer.cfg.AccentColor || "#7fc4ff"
        readonly property color glass: Qt.rgba(0.04, 0.06, 0.10, 0.72)
        readonly property color glassStrong: Qt.rgba(0.04, 0.06, 0.10, 0.88)
        readonly property color glassHover: Qt.rgba(0.12, 0.16, 0.24, 0.92)
        readonly property color edge: Qt.rgba(0.62, 0.78, 1.0, 0.16)
        readonly property color ink: "#eef3fb"
        readonly property color inkDim: Qt.rgba(0.93, 0.95, 0.98, 0.58)
        readonly property color inkFaint: Qt.rgba(0.93, 0.95, 0.98, 0.32)
        readonly property string font: "Inter"
        readonly property int radius: 18
    }

    // áreas ocupadas pelos painéis do Plasma (topo 38 px, dock embaixo); widgets ficam fora delas
    readonly property int safeTop: 54
    readonly property int safeBottom: 84
    readonly property int safeSide: 40

    // ---------- Pomodoro (contagem precisa por timestamp, sem drift) ----------
    property string pomoPhase: "focus"   // "focus", "short", "long"
    property bool pomoRunning: false
    property int pomoCompleted: 0        // focos concluídos hoje
    property int pomoCycleIndex: 0       // posição no ciclo: decide quando vem a pausa longa
    property string pomoDay: ""          // dia (AAAA-MM-DD) a que os contadores acima se referem
    property double pomoFocusStartMs: 0  // início do foco em andamento (0 = ainda não começou)
    property bool pomoLoaded: false      // estado salvo já lido: antes disso nada é gravado
    readonly property int pomoLongEvery: Math.max(2, Math.min(8, Number(cfg.PomodoroLongEvery) || 4))
    property string pomoNotice: ""
    property int pomoTotalSeconds: 1500
    property int pomoSecondsLeft: 1500
    property double pomoEndTimeMs: 0
    property int pomoRemainingMs: 1500000
    readonly property real pomoProgress: pomoTotalSeconds > 0
        ? Math.max(0, Math.min(1, 1 - pomoRemainingMs / (pomoTotalSeconds * 1000))) : 0
    readonly property string pomoPresetKey: {
        const f = Number(cfg.PomodoroFocusMin) || 25;
        const s = Number(cfg.PomodoroShortMin) || 5;
        if (f === 25 && s === 5) return "25/5";
        if (f === 50 && s === 5) return "50/5";
        if (f === 50 && s === 10) return "50/10";
        if (f === 52 && s === 17) return "52/17";
        return "custom";
    }

    // ruído branco: soa só enquanto o foco está correndo (pausas e timer parado ficam em silêncio)
    readonly property bool pomoNoiseActive: !!cfg.PomodoroWhiteNoise && pomoRunning && pomoPhase === "focus" && !wallpaper.isPreview
    function togglePomoNoise() {
        wallpaper.setConfig("PomodoroWhiteNoise", !cfg.PomodoroWhiteNoise);
    }
    function haltMusicForPomodoro() {
        saveResume();
        if (sleepMode !== 0)
            setSleep(0);
        if (music.playing || music.bass > 0) {
            music.playing = false;
            music.bass = 0;
        }
        music.command("haltForFocus");
        pushMprisState();
    }
    function pomoPhaseDuration(phase) {
        if (phase === "short") return Math.max(1, Number(cfg.PomodoroShortMin) || 5) * 60;
        if (phase === "long") return Math.max(1, Number(cfg.PomodoroLongMin) || 15) * 60;
        return Math.max(1, Number(cfg.PomodoroFocusMin) || 25) * 60;
    }
    function pomoApplyConfig() {
        if (!pomoRunning) {
            pomoRecordPartial();
            pomoFocusStartMs = 0;
            pomoTotalSeconds = pomoPhaseDuration(pomoPhase);
            pomoRemainingMs = pomoTotalSeconds * 1000;
            pomoSecondsLeft = pomoTotalSeconds;
            pomoEndTimeMs = 0;
            pomoPersist();
        }
    }
    function pomoSetPhase(phase, notice) {
        pomoPhase = phase;
        pomoFocusStartMs = 0;
        pomoLastReminderKey = -1;
        pomoTotalSeconds = pomoPhaseDuration(phase);
        pomoRemainingMs = pomoTotalSeconds * 1000;
        pomoSecondsLeft = pomoTotalSeconds;
        pomoEndTimeMs = 0;
        pomoNotice = notice || "";
    }
    function pomoApplyPreset(focusMin, shortMin, longMin) {
        if (pomoRunning)
            pomoPause();
        pomoRecordPartial();
        pomoFocusStartMs = 0;
        wallpaper.setConfig("PomodoroFocusMin", focusMin);
        wallpaper.setConfig("PomodoroShortMin", shortMin);
        wallpaper.setConfig("PomodoroLongMin", longMin);
        pomoPhase = "focus";
        pomoTotalSeconds = focusMin * 60;
        pomoRemainingMs = pomoTotalSeconds * 1000;
        pomoSecondsLeft = pomoTotalSeconds;
        pomoEndTimeMs = 0;
        pomoNotice = "";
        pomoPersist();
    }
    function playPomoSound(kind) {
        const style = cfg.PomodoroSoundStyle || "sino";
        const vol = Math.max(0.1, Math.min(1, (Number(cfg.PomodoroSoundVolume) || 70) / 100));
        const repeat = (kind === "end_focus" || kind === "end_break") ? Math.max(1, Math.min(3, Number(cfg.PomodoroSoundRepeat) || 1)) : 1;
        music.command("pomoSound", { kind: kind, style: style, volume: vol, repeat: repeat });
    }
    function pomoCancelSound() {
        music.command("pomoSoundCancel", {});
    }
    function testPomoSound(kind) {
        playPomoSound(kind);
    }
    function pomoTodayStr() {
        return Qt.formatDate(new Date(), "yyyy-MM-dd");
    }
    // vira o dia: o contador de hoje e a posição no ciclo recomeçam
    function pomoRollDay() {
        const today = pomoTodayStr();
        if (pomoDay === today)
            return false;
        pomoDay = today;
        pomoCompleted = 0;
        pomoCycleIndex = 0;
        return true;
    }
    function pomoResetCycles() {
        pomoCompleted = 0;
        pomoCycleIndex = 0;
        pomoPersist();
    }

    // ---------- persistência: estado do timer e histórico em ~/.local/share/cambrith-wallpaper/pomodoro/ ----------
    function pomoSnapshot() {
        const remaining = pomoRunning && pomoEndTimeMs > 0 ? Math.max(0, pomoEndTimeMs - Date.now()) : pomoRemainingMs;
        return {
            phase: pomoPhase, running: pomoRunning, endTimeMs: Math.round(pomoEndTimeMs), remainingMs: Math.round(remaining),
            totalSeconds: pomoTotalSeconds, completedToday: pomoCompleted, cycleIndex: pomoCycleIndex,
            day: pomoDay || pomoTodayStr(), focusMode: focusMode, focusStartMs: Math.round(pomoFocusStartMs), updatedAt: Date.now()
        };
    }
    // grava só em mudança de estado (nunca no tick), agrupando chamadas seguidas
    function pomoPersist() {
        if (wallpaper.isPreview || !pomoLoaded)
            return;
        pomoPersistTimer.restart();
    }
    Timer {
        id: pomoPersistTimer
        interval: 300
        onTriggered: layer.runScript(layer.pomodoroScript, ["estado", "--gravar", JSON.stringify(layer.pomoSnapshot())], null)
    }
    // vira o dia com o desktop aberto, mesmo sem mexer no timer
    Timer {
        interval: 60000
        repeat: true
        running: layer.pomoLoaded && !layer.wallpaper.isPreview
        onTriggered: if (layer.pomoRollDay()) layer.pomoPersist()
    }
    // registra um foco no histórico (id fixo pelo início: o mesmo foco nunca duplica)
    function pomoRecordFocus(kind, startMs, endMs, minutes) {
        if (wallpaper.isPreview || minutes < 1)
            return;
        const task = pomoCurrentTask;
        runScript(pomodoroScript, ["registrar", JSON.stringify({
            id: "f" + Math.round(startMs), start: Math.round(startMs), end: Math.round(endMs),
            minutes: Math.round(minutes), kind: kind, planned: Math.round(pomoTotalSeconds / 60), preset: pomoPresetKey,
            tarefa: task ? task.name : "", projeto: task ? task.project : ""
        })], r => {
            pomoStatsRefresh();
            if (kind === "completo" && task)
                pomoTasksAct({ action: "count", auto_check: cfg.PomodoroTaskAutoCheck === true,
                               bottom: cfg.PomodoroTaskCheckBottom !== false, auto_next: cfg.PomodoroTaskAutoNext !== false });
        });
    }

    // ---------- tarefas do Pomodoro (arquivo tarefas.json, gerido por pomodoro.py) ----------
    property var pomoTasks: []
    property var pomoTemplates: []
    property string pomoCurrentTaskId: ""
    readonly property var pomoCurrentTask: {
        for (let i = 0; i < pomoTasks.length; i++)
            if (pomoTasks[i].id === pomoCurrentTaskId && !pomoTasks[i].finished)
                return pomoTasks[i];
        return null;
    }
    // pomodoros que ainda faltam nas tarefas abertas
    readonly property int pomoTasksRemaining: {
        let n = 0;
        for (const t of pomoTasks)
            if (!t.finished)
                n += Math.max(1, t.est - t.done_count);
        return n;
    }
    // previsão de término: cada pomodoro restante pede um foco e uma pausa curta (a última dispensa a pausa)
    function pomoTasksFinishMs() {
        const n = pomoTasksRemaining;
        if (n <= 0)
            return 0;
        const focusMs = pomoPhaseDuration("focus") * 1000;
        const breakMs = pomoPhaseDuration("short") * 1000;
        const first = pomoPhase === "focus" ? Math.max(0, (pomoRunning && pomoEndTimeMs > 0 ? pomoEndTimeMs - Date.now() : pomoRemainingMs)) : focusMs;
        return Date.now() + first + (n - 1) * (focusMs + breakMs);
    }
    function pomoTasksApply(r) {
        if (!r || !r.ok)
            return;
        pomoTasks = r.tasks || [];
        pomoTemplates = r.templates || [];
        pomoCurrentTaskId = r.current || "";
    }
    function pomoTasksLoad() {
        if (wallpaper.isPreview)
            return;
        runScript(pomodoroScript, ["tarefas", "--ler"], pomoTasksApply);
    }
    function pomoTasksAct(act) {
        if (wallpaper.isPreview)
            return;
        runScript(pomodoroScript, ["tarefas", "--acao", JSON.stringify(act)], pomoTasksApply);
    }

    // ---------- estatísticas e histórico ----------
    property var pomoStats: null
    property var pomoHistory: ({ blocos: [], pagina: 1, paginas: 1, total_blocos: 0 })
    property int pomoHistoryPage: 1
    function pomoStatsRefresh() {
        if (wallpaper.isPreview)
            return;
        const args = ["resumo", "--semana-inicia", String(cfg.PomodoroWeekStart || "seg")];
        if (cfg.PomodoroPartialCounts === false)
            args.push("--sem-parciais");
        runScript(pomodoroScript, args, r => { if (r && r.ok) pomoStats = r; });
    }
    function pomoHistoryRefresh(page) {
        if (wallpaper.isPreview)
            return;
        pomoHistoryPage = Math.max(1, page || pomoHistoryPage);
        runScript(pomodoroScript, ["listar", "--pagina", String(pomoHistoryPage), "--por", "3"], r => {
            if (!r || !r.ok)
                return;
            if (r.pagina > r.paginas) {
                pomoHistoryRefresh(r.paginas);
                return;
            }
            pomoHistory = r;
        });
    }
    function pomoHistoryAfterChange() {
        pomoStatsRefresh();
        pomoHistoryRefresh(pomoHistoryPage);
    }
    function pomoHistoryEdit(obj) {
        runScript(pomodoroScript, ["editar", JSON.stringify(obj)], r => pomoHistoryAfterChange());
    }
    function pomoHistoryDelete(id) {
        runScript(pomodoroScript, ["apagar", String(id)], r => pomoHistoryAfterChange());
    }
    function pomoHistoryAdd(startMs, minutes, task, project) {
        const mins = Math.max(1, Math.min(600, Math.round(minutes)));
        runScript(pomodoroScript, ["registrar", JSON.stringify({ start: Math.round(startMs), end: Math.round(startMs + mins * 60000),
            minutes: mins, kind: "manual", tarefa: task || "", projeto: project || "" })], r => pomoHistoryAfterChange());
    }
    property string pomoExportMsg: ""
    function pomoHistoryExport() {
        runScript(pomodoroScript, ["exportar"], r => {
            pomoExportMsg = r && r.ok ? `Salvo em ${String(r.arquivo).replace(/^\/home\/[^/]+/, "~")}` : "Não foi possível exportar";
            pomoExportMsgTimer.restart();
        });
    }
    property string pomoImportMsg: ""
    function pomoImportFile(path) {
        runScript(pomodoroScript, ["importar-pomofocus", path], r => {
            pomoImportMsg = r && r.ok ? `${r.adicionados} importados, ${r.ignorados} já existiam, ${r.invalidos} inválidos` : "Não foi possível ler o arquivo";
            pomoStatsRefresh();
        });
    }
    Timer { id: pomoExportMsgTimer; interval: 6000; onTriggered: layer.pomoExportMsg = "" }
    function pomoFmtHours(min) {
        const m = Math.round(min);
        if (m < 60) return m + " min";
        return Math.floor(m / 60) + "h" + (m % 60 > 0 ? String(m % 60).padStart(2, "0") : "");
    }
    // foco interrompido (pular, zerar, trocar ritmo): com 5 min ou mais de foco corrido vira registro parcial
    function pomoRecordPartial() {
        if (pomoPhase !== "focus")
            return;
        const remaining = pomoRunning && pomoEndTimeMs > 0 ? Math.max(0, pomoEndTimeMs - Date.now()) : pomoRemainingMs;
        const elapsedMs = pomoTotalSeconds * 1000 - remaining;
        if (elapsedMs < 300000)
            return;
        const now = Date.now();
        pomoRecordFocus("parcial", pomoFocusStartMs > 0 ? pomoFocusStartMs : now - elapsedMs, now, elapsedMs / 60000);
    }
    // retoma o que estava salvo: timer correndo continua, vencido conclui em silêncio, parado volta parado
    function pomoRestore(est) {
        pomoLoaded = true;
        if (!est) {
            pomoRollDay();
            return;
        }
        const today = pomoTodayStr();
        const sameDay = est.day === today;
        pomoDay = today;
        pomoCompleted = sameDay ? est.completedToday : 0;
        pomoCycleIndex = sameDay ? est.cycleIndex : 0;
        pomoPhase = est.phase;
        pomoTotalSeconds = est.totalSeconds;
        pomoFocusStartMs = est.focusStartMs || 0;
        const now = Date.now();
        if (est.running && est.endTimeMs > now + 500) {
            pomoRemainingMs = est.endTimeMs - now;
            pomoSecondsLeft = Math.ceil(pomoRemainingMs / 1000);
            pomoEndTimeMs = est.endTimeMs;
            pomoRunning = true;
            if (est.phase === "focus" && est.focusMode && cfg.PomodoroAutoFocusMode !== false && now - est.updatedAt < 12 * 3600 * 1000)
                setFocusMode(true, true);
            sendSettings();
        } else if (est.running) {
            pomoFinishPhase({
                restored: true, endMs: est.endTimeMs,
                notice: est.phase === "focus" ? "Foco concluído enquanto o desktop reiniciava" : "Pausa concluída enquanto o desktop reiniciava"
            });
        } else {
            pomoRemainingMs = est.remainingMs > 0 ? est.remainingMs : est.totalSeconds * 1000;
            pomoSecondsLeft = Math.ceil(pomoRemainingMs / 1000);
            pomoEndTimeMs = 0;
            if (pomoRemainingMs >= est.totalSeconds * 1000)
                pomoApplyConfig();   // timer inteiro: o ritmo pode ter mudado nos ajustes
            sendSettings();
        }
    }

    function pomoStart(opts) {
        pomoNotice = "";
        pomoSwitchPending = "";
        pomoCancelSound();
        pomoRollDay();
        haltMusicForPomodoro();
        if (pomoRemainingMs <= 0) {
            pomoTotalSeconds = pomoPhaseDuration(pomoPhase);
            pomoRemainingMs = pomoTotalSeconds * 1000;
        }
        if (pomoPhase === "focus" && pomoFocusStartMs <= 0)
            pomoFocusStartMs = Date.now() - Math.max(0, pomoTotalSeconds * 1000 - pomoRemainingMs);
        pomoEndTimeMs = Date.now() + pomoRemainingMs;
        pomoRunning = true;
        if (!(opts && opts.silent) && cfg.PomodoroSoundStart !== false)
            playPomoSound("start");
        if (pomoPhase === "focus") {
            if (cfg.PomodoroAutoFocusMode !== false)
                setFocusMode(true, true);
        } else if (focusAutoEnabled) {
            setFocusMode(false, false);
        }
        sendSettings();
        pomoPersist();
    }
    function pomoPause() {
        pomoCancelSound();
        if (pomoRunning && pomoEndTimeMs > 0) {
            pomoRemainingMs = Math.max(0, Math.round(pomoEndTimeMs - Date.now()));
            pomoSecondsLeft = Math.ceil(pomoRemainingMs / 1000);
        }
        pomoRunning = false;
        pomoEndTimeMs = 0;
        if (focusMode)
            setFocusMode(false, false);
        sendSettings();
        pomoPersist();
    }
    function pomoToggle() {
        if (pomoRunning) pomoPause();
        else pomoStart();
    }
    function pomoReset() {
        pomoCancelSound();
        pomoRecordPartial();
        pomoRunning = false;
        pomoEndTimeMs = 0;
        if (focusMode)
            setFocusMode(false, false);
        pomoSetPhase(pomoPhase, "");
        sendSettings();
        pomoPersist();
    }
    function pomoSkip() {
        pomoCancelSound();
        pomoRecordPartial();
        pomoRunning = false;
        pomoEndTimeMs = 0;
        if (focusMode)
            setFocusMode(false, false);
        if (pomoPhase === "focus") {
            const nextP = ((pomoCycleIndex % pomoLongEvery) === pomoLongEvery - 1) ? "long" : "short";
            pomoSetPhase(nextP, "");
        } else {
            pomoSetPhase("focus", "");
        }
        sendSettings();
        pomoPersist();
    }
    // opts: { restored, endMs, notice } vêm da retomada após reinício (sem som nem início automático)
    function pomoFinishPhase(opts) {
        const o = opts || {};
        const wasFocus = (pomoPhase === "focus");
        const endMs = o.endMs || Date.now();
        const doneMin = Math.round(pomoTotalSeconds / 60);
        pomoRollDay();
        pomoRunning = false;
        pomoEndTimeMs = 0;
        pomoRemainingMs = 0;
        pomoSecondsLeft = 0;
        if (focusMode)
            setFocusMode(false, false);
        if (!o.restored && cfg.PomodoroSoundEnd !== false)
            playPomoSound(wasFocus ? "end_focus" : "end_break");
        if (wasFocus) {
            pomoRecordFocus("completo", pomoFocusStartMs > 0 ? pomoFocusStartMs : endMs - pomoTotalSeconds * 1000, endMs, pomoTotalSeconds / 60);
            pomoCompleted = pomoCompleted + 1;
            pomoCycleIndex = pomoCycleIndex + 1;
            const nextP = (pomoCycleIndex % pomoLongEvery === 0) ? "long" : "short";
            pomoSetPhase(nextP, o.notice || (nextP === "long" ? "Foco concluído · pausa longa pronta" : "Foco concluído · pausa curta pronta"));
            const autoBreak = !!cfg.PomodoroAutoBreak && !o.restored;
            if (!o.restored)
                pomoNotify("fim_foco", doneMin, autoBreak);
            if (autoBreak)
                pomoStart({ silent: true });
        } else {
            pomoSetPhase("focus", o.notice || "Pausa concluída · pronto para focar");
            const autoFocus = !!cfg.PomodoroAutoFocus && !o.restored;
            if (!o.restored)
                pomoNotify("fim_pausa", doneMin, autoFocus);
            if (autoFocus)
                pomoStart({ silent: true });
        }
        sendSettings();
        pomoPersist();
    }
    // ---------- cores por fase (editáveis nos ajustes): a cor muda com uma animação única ----------
    function pomoColorOr(str, fallback) {
        try { return Qt.color(String(str)); } catch (e) { return Qt.color(fallback); }
    }
    readonly property color pomoColorTarget: pomoPhase === "short" ? pomoColorOr(cfg.PomodoroColorShort, "#2A9D8F")
        : (pomoPhase === "long" ? pomoColorOr(cfg.PomodoroColorLong, "#E07B2E") : pomoColorOr(cfg.PomodoroColorFocus, "#E53935"))
    property color pomoColor: pomoColorTarget
    Behavior on pomoColor { ColorAnimation { duration: 400; easing.type: Easing.InOutCubic } }
    readonly property color pomoColorLight: Qt.lighter(pomoColor, 1.18)
    readonly property color pomoColorDeep: Qt.darker(pomoColor, 1.4)
    readonly property color pomoBar: Qt.lighter(pomoColor, 1.35)
    readonly property color pomoSoft: Qt.lighter(pomoColor, 1.9)
    readonly property color pomoCardColor: Qt.rgba(Qt.darker(pomoColor, 2.5).r, Qt.darker(pomoColor, 2.5).g, Qt.darker(pomoColor, 2.5).b, 0.90)

    // ---------- troca direta de fase (clique na aba): com tempo corrido pede um segundo clique ----------
    property string pomoSwitchPending: ""
    function pomoElapsedMs() {
        const rem = pomoRunning && pomoEndTimeMs > 0 ? Math.max(0, pomoEndTimeMs - Date.now()) : pomoRemainingMs;
        return Math.max(0, pomoTotalSeconds * 1000 - rem);
    }
    function pomoSelectPhase(phase) {
        if (phase === pomoPhase)
            return;
        if ((pomoRunning || pomoElapsedMs() >= 60000) && pomoSwitchPending !== phase) {
            pomoSwitchPending = phase;
            pomoNotice = "Clique de novo para trocar e descartar o tempo corrido";
            pomoSwitchTimer.restart();
            return;
        }
        pomoSwitchPending = "";
        pomoCancelSound();
        pomoRecordPartial();
        pomoRunning = false;
        pomoEndTimeMs = 0;
        if (focusMode)
            setFocusMode(false, false);
        pomoSetPhase(phase, "");
        sendSettings();
        pomoPersist();
    }
    Timer {
        id: pomoSwitchTimer
        interval: 4000
        onTriggered: {
            if (layer.pomoSwitchPending !== "") {
                layer.pomoSwitchPending = "";
                layer.pomoNotice = "";
            }
        }
    }

    // ---------- notificações do Plasma: fim de fase (com botões) e lembretes durante o foco ----------
    property int pomoNotifToken: 0
    property string pomoNotifyKind: ""
    property int pomoNotifyDoneMin: 0
    property bool pomoNotifyAuto: false
    property int pomoLastReminderKey: -1
    function pomoNotify(kind, doneMin, auto) {
        if (wallpaper.isPreview || cfg.PomodoroNotify === false)
            return;
        pomoNotifyKind = kind;
        pomoNotifyDoneMin = doneMin;
        pomoNotifyAuto = !!auto;
        pomoNotifyTimer.restart();   // dá tempo de o Não Perturbe ser liberado antes de avisar
    }
    Timer {
        id: pomoNotifyTimer
        interval: 900
        onTriggered: layer.pomoSendNotification()
    }
    function pomoSendNotification() {
        const kind = pomoNotifyKind;
        const token = ++pomoNotifToken;
        const phase = pomoPhase;
        const auto = pomoNotifyAuto;
        const nextMin = Math.round(pomoPhaseDuration(phase) / 60);
        const label = phase === "long" ? "pausa longa" : (phase === "short" ? "pausa curta" : "foco");
        let title, body, action;
        if (kind === "fim_foco") {
            title = `Foco concluído · ${pomoNotifyDoneMin} min`;
            body = auto ? `A ${label} de ${nextMin} min começou · ${pomoCompleted}º foco de hoje`
                        : `A ${label} de ${nextMin} min está pronta · ${pomoCompleted}º foco de hoje`;
            action = phase === "long" ? "Iniciar pausa longa" : "Iniciar pausa";
        } else {
            title = "Pausa concluída";
            body = auto ? `O foco de ${nextMin} min começou` : `Pronto para o próximo foco de ${nextMin} min`;
            action = "Iniciar foco";
        }
        const args = ["notificar", "--titulo", title, "--corpo", body];
        if (auto)
            args.push("--sem-acoes", "--timeout-ms", "8000");
        else
            args.push("--acao", "iniciar:" + action, "--acao", "pular:Pular", "--espera", "300");
        runScript(pomodoroScript, args, r => {
            if (!r || auto || token !== pomoNotifToken || pomoRunning || pomoPhase !== phase)
                return;
            if (r.acao === "iniciar") pomoStart();
            else if (r.acao === "pular") pomoSkip();
        });
    }
    // lembrete discreto durante o foco: a cada N min ou nos últimos N min
    function pomoCheckReminder(remMs) {
        if (pomoPhase !== "focus" || wallpaper.isPreview)
            return;
        const mode = String(cfg.PomodoroReminderMode || "off");
        const n = Math.max(1, Number(cfg.PomodoroReminderMin) || 5);
        let key = -1;
        if (mode === "last") {
            if (pomoTotalSeconds > n * 60 && remMs <= n * 60000 && remMs > n * 60000 - 2000)
                key = 0;
        } else if (mode === "every") {
            const el = pomoTotalSeconds * 1000 - remMs;
            const idx = Math.floor(el / (n * 60000));
            if (idx >= 1 && el - idx * n * 60000 < 2000 && remMs > 60000)
                key = idx;
        }
        if (key < 0 || key === pomoLastReminderKey)
            return;
        pomoLastReminderKey = key;
        const left = Math.ceil(remMs / 60000);
        runScript(pomodoroScript, ["notificar", "--titulo", mode === "last" ? `Faltam ${left} min de foco` : `${key * n} min de foco`,
            "--corpo", mode === "last" ? "Hora de ir fechando o que está em andamento" : `Faltam ${left} min para o fim`,
            "--sem-acoes", "--timeout-ms", "6000"], null);
    }

    function pomoFmt(secs) {
        const s = Math.max(0, Math.floor(secs));
        return String(Math.floor(s / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
    }
    Timer {
        id: pomoTimer
        interval: 250
        repeat: true
        running: layer.pomoRunning
        onTriggered: {
            if (layer.pomoEndTimeMs <= 0)
                return;
            const remMs = Math.max(0, Math.round(layer.pomoEndTimeMs - Date.now()));
            layer.pomoRemainingMs = remMs;
            const secs = Math.ceil(remMs / 1000);
            if (secs !== layer.pomoSecondsLeft)
                layer.pomoSecondsLeft = secs;
            layer.pomoCheckReminder(remMs);
            if (remMs <= 0)
                layer.pomoFinishPhase();
        }
    }

    // ---------- playlists: cada subpasta da pasta de músicas é uma playlist ----------
    readonly property var audioFilters: ["*.mp3", "*.ogg", "*.opus", "*.flac", "*.m4a", "*.aac", "*.wav", "*.webm", "*.aiff"]
    property var tracksAll: []          // [{ url, name, list, favorite, lyric_offset, size_bytes }]
    property var playlistInfo: []       // [{ name, count }] só das subpastas
    readonly property var playlistNames: playlistInfo.map(p => p.name)
    readonly property int favoriteCount: tracksAll.filter(t => !!t.favorite).length
    property double libraryBytes: 0
    property int heavyTrackCount: 0
    property double originalsBytes: 0
    property bool libraryBusy: false
    property string libraryActionMsg: ""
    // lista ativa: "" = todas, "__favoritas__" = favoritas; nome que não existe mais volta para "todas"
    readonly property string activeList: (cfg.MusicPlaylist === "__favoritas__" && favoriteCount > 0)
        ? "__favoritas__"
        : (playlistNames.indexOf(cfg.MusicPlaylist || "") >= 0 ? cfg.MusicPlaylist : "")
    onActiveListChanged: rebuildVisible()

    ListModel { id: visibleTracks }
    readonly property alias playlist: visibleTracks

    // vigia a pasta raiz (arquivos e subpastas novas) e cada subpasta: qualquer mudança dispara a varredura
    FolderListModel {
        id: musicFolder
        folder: layer.cfg.MusicFolder
        nameFilters: layer.audioFilters
        showDirs: true
        showDotAndDotDot: false
        showHidden: false
        caseSensitive: false
        sortField: FolderListModel.Name
        onStatusChanged: if (status === FolderListModel.Ready) layer.scanSoon()
        onCountChanged: layer.scanSoon()
    }
    Instantiator {
        model: musicFolder
        delegate: QtObject {
            required property bool fileIsDir
            required property url fileUrl
            property FolderListModel watcher: FolderListModel {
                folder: fileIsDir ? fileUrl : "file:///nonexistent"
                nameFilters: layer.audioFilters
                showDirs: false
                onCountChanged: if (fileIsDir) layer.scanSoon()
            }
        }
    }
    Timer { id: scanTimer; interval: 500; onTriggered: layer.scan() }
    function scanSoon() { scanTimer.restart(); }

    function scan() {
        const root = decodeURIComponent(String(cfg.MusicFolder).replace("file://", "")).replace(/\/+$/, "");
        if (!root)
            return;
        runTool(["listar", root], r => {
            if (!r || !r.faixas)
                return;
            const counts = {};
            for (const n of (r.playlists || []))
                counts[n] = 0;
            const byUrl = {};
            const list = r.faixas.map(f => {
                const t = {
                    path: f.path,
                    url: "file://" + f.path.split("/").map(encodeURIComponent).join("/"),
                    name: f.name, list: f.list,
                    title: f.title, artist: f.artist, album: f.album, year: f.year,
                    cover: f.cover, complete: f.complete, lufs: f.lufs,
                    favorite: !!f.favorite,
                    lyric_offset: typeof f.lyric_offset === "number" ? f.lyric_offset : 0,
                    size_bytes: f.size_bytes || 0
                };
                byUrl[t.url] = t;
                if (f.list)
                    counts[f.list] = (counts[f.list] || 0) + 1;
                return t;
            });
            layer.libraryBytes = r.total_bytes || 0;
            layer.heavyTrackCount = r.heavy_count || 0;
            layer.originalsBytes = r.originals_bytes || 0;
            layer.tracksByUrl = byUrl;
            layer.tracksAll = list;
            layer.playlistInfo = Object.keys(counts).sort((a, b) => a.localeCompare(b)).map(n => ({ name: n, count: counts[n] }));
            layer.syncCurrentLyricOffset();
            layer.rebuildVisible();
            layer.afterScan(list);
        });
    }

    // executa um script Python local e entrega o JSON da última linha para todos os chamadores pendentes
    property var toolCallbacks: ({})
    property var toolStartedAt: ({})
    readonly property string toolScript: decodeURIComponent(Qt.resolvedUrl("../code/organizar.py").toString().replace("file://", ""))
    readonly property string sistemaScript: decodeURIComponent(Qt.resolvedUrl("../code/sistema.py").toString().replace("file://", ""))
    readonly property string agentesScript: decodeURIComponent(Qt.resolvedUrl("../code/agentes.py").toString().replace("file://", ""))
    readonly property string pomodoroScript: decodeURIComponent(Qt.resolvedUrl("../code/pomodoro.py").toString().replace("file://", ""))
    readonly property string mprisScript: decodeURIComponent(Qt.resolvedUrl("../code/mpris.py").toString().replace("file://", ""))

    function runScript(scriptPath, args, callback) {
        const cmd = ["python3", "-I", scriptPath].concat(args).map(shellQuote).join(" ");
        const nowMs = Date.now();
        if (toolCallbacks[cmd] && (nowMs - (toolStartedAt[cmd] || 0)) > 20000) {
            toolExec.disconnectSource(cmd);
            delete toolCallbacks[cmd];
            delete toolStartedAt[cmd];
        }
        const first = !toolCallbacks[cmd];
        if (first) {
            toolCallbacks[cmd] = [];
            toolStartedAt[cmd] = nowMs;
        }
        if (callback)
            toolCallbacks[cmd].push(callback);
        if (first)
            toolExec.connectSource(cmd);
    }
    function runTool(args, callback) {
        runScript(toolScript, args, callback);
    }

    P5Support.DataSource {
        id: toolExec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            const cbs = layer.toolCallbacks[source] || [];
            delete layer.toolCallbacks[source];
            delete layer.toolStartedAt[source];
            const lines = String(data["stdout"] || "").trim().split("\n");
            let r = null;
            try { r = JSON.parse(lines[lines.length - 1]); } catch (e) {}
            for (const cb of cbs)
                cb(r);
        }
    }
    property var tracksByUrl: ({})

    function rebuildVisible() {
        visibleTracks.clear();
        for (const t of tracksAll) {
            const match = activeList === ""
                       || (activeList === "__favoritas__" ? !!t.favorite : t.list === activeList);
            if (match)
                visibleTracks.append({ fileBaseName: t.name, fileUrl: t.url, filePath: t.path, title: t.title, artist: t.artist,
                                      album: t.album, year: t.year, complete: t.complete, list: t.list, favorite: !!t.favorite });
        }
        sendPlaylist();
    }

    readonly property string libraryRoot: decodeURIComponent(String(cfg.MusicFolder).replace("file://", "")).replace(/\/+$/, "")

    function createPlaylist(name, done) {
        runTool(["criar", libraryRoot, name], r => {
            scan();
            if (done)
                done(r || { ok: false, erro: "Não foi possível criar a playlist" });
        });
    }
    // grava título/artista/álbum, busca a capa e (opcional) move para outra playlist ("" = sem playlist)
    function editTrack(path, f, done) {
        const args = ["editar", path, "--artista", f.artist, "--titulo", f.title, "--album", f.album,
                      "--playlist", f.list, "--raiz", libraryRoot];
        if (!f.search)
            args.push("--sem-busca");
        runTool(args, r => {
            metaCache = {};
            scan();
            Qt.callLater(() => readMeta(music.url));
            if (done)
                done(r || { ok: false, erro: "Não foi possível salvar" });
        });
    }

    // ---------- status do sistema e clima ----------
    property string systemLine: ""
    property string weatherLine: ""
    property string weatherStatus: ""

    readonly property QtObject weather: QtObject {
        property bool ready: false
        property bool loading: false
        property string cidade: ""
        property int temp: 0
        property int feelsLike: 0
        property int humidity: 0
        property int windKmh: 0
        property string desc: ""
        property string icon: "weather-few-clouds-symbolic"
        property bool rainingNow: false
        property string rainShort: ""
        property string rainDetail: ""
        property bool rainLikely: false
        property int todayMin: 0
        property int todayMax: 0
        property string precipToday: "0 mm"
        property string uvText: "0 · Baixo"
        property string sunLabel: "Pôr do sol"
        property string sunTime: "--"
        property string updatedAt: ""
        property var hourly: []
        property var daily: []
        property int ts: 0
        property bool stale: false
    }

    function fmtSpeed(bps) {
        const b = Math.max(0, Number(bps) || 0);
        if (b >= 1048576) return (b / 1048576).toFixed(1).replace(".", ",") + " MB/s";
        return Math.round(b / 1024) + " KB/s";
    }
    function fmtUptime(sec) {
        const s = Math.max(0, Math.floor(Number(sec) || 0));
        const d = Math.floor(s / 86400);
        const h = Math.floor((s % 86400) / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (d > 0) return `${d}d ${h}h`;
        if (h > 0) return `${h}h ${m}m`;
        return `${m}m`;
    }
    function fmtGb(val) {
        return Number(val || 0).toFixed(1).replace(".", ",");
    }

    readonly property QtObject stats: QtObject {
        property bool ready: false
        property int cpu: 0
        property var cpuGhz: null
        property var cpuTemp: null
        property var gpu: null
        property var gpuMhz: null
        property int ram: 0
        property real ramUsedGb: 0
        property real ramTotalGb: 0
        property int swap: 0
        property real swapUsedGb: 0
        property real swapTotalGb: 0
        property bool swapZram: false
        property int disk: 0
        property int diskFreeGb: 0
        property var diskTemp: null
        property int netRxBps: 0
        property int netTxBps: 0
        property string netName: ""
        property string netType: ""
        property string netBand: ""
        property var netSignal: null
        property string netIp: ""
        property int uptimeSec: 0
        property string uptimeText: ""
        property string rxText: "0 KB/s"
        property string txText: "0 KB/s"
        property var bat: null
        property string batStatus: ""
    }

    function fetchStats() {
        runScript(sistemaScript, ["stats"], r => {
            if (!r || !r.ok) return;
            stats.ready = true;
            stats.cpu = r.cpu ?? 0;
            stats.cpuGhz = (typeof r.cpu_ghz === "number") ? r.cpu_ghz : null;
            stats.cpuTemp = r.cpu_temp !== undefined ? r.cpu_temp : null;
            stats.gpu = (typeof r.gpu === "number") ? r.gpu : null;
            stats.gpuMhz = (typeof r.gpu_mhz === "number") ? r.gpu_mhz : null;
            stats.ram = r.ram ?? 0;
            stats.ramUsedGb = r.ram_used_gb ?? 0;
            stats.ramTotalGb = r.ram_total_gb ?? 0;
            stats.swap = r.swap ?? 0;
            stats.swapUsedGb = r.swap_used_gb ?? 0;
            stats.swapTotalGb = r.swap_total_gb ?? 0;
            stats.swapZram = !!r.swap_zram;
            stats.disk = r.disk ?? 0;
            stats.diskFreeGb = r.disk_free_gb ?? 0;
            stats.diskTemp = r.disk_temp !== undefined ? r.disk_temp : null;
            stats.netRxBps = r.net_rx_bps ?? 0;
            stats.netTxBps = r.net_tx_bps ?? 0;
            stats.netName = r.net_name || "";
            stats.netType = r.net_type || "";
            stats.netBand = r.net_band || "";
            stats.netSignal = (typeof r.net_signal === "number") ? r.net_signal : null;
            stats.netIp = r.net_ip || "";
            stats.uptimeSec = r.uptime_sec ?? 0;
            stats.uptimeText = fmtUptime(stats.uptimeSec);
            stats.rxText = fmtSpeed(stats.netRxBps);
            stats.txText = fmtSpeed(stats.netTxBps);
            stats.bat = (typeof r.bat === "number") ? r.bat : null;
            stats.batStatus = r.bat_status || "";

            const parts = [`CPU ${stats.cpu}%`, `RAM ${stats.ram}%`];
            if (typeof stats.bat === "number" && stats.batStatus === "Discharging")
                parts.push(`Bat ${stats.bat}%`);
            layer.systemLine = parts.join(" · ");
        });
    }
    Timer {
        id: statsTimer
        interval: Math.max(2, Number(layer.cfg.StatsInterval) || 3) * 1000
        repeat: true
        triggeredOnStart: true
        running: (!!layer.cfg.ShowStats || (!!layer.cfg.ShowClock && !!layer.cfg.ClockShowSystem)) && !!layer.wallpaper.desktopVisible && !layer.wallpaper.isPreview
        onTriggered: layer.fetchStats()
    }

    function refreshWeather(force) {
        const city = String(cfg.WeatherCity || "").trim();
        if (!cfg.ClockShowWeather || !city) {
            weather.ready = false;
            weather.loading = false;
            weatherLine = "";
            weatherStatus = cfg.ClockShowWeather ? "Informe uma cidade acima" : "";
            weatherOpen = false;
            return;
        }
        weather.loading = true;
        weatherStatus = "Atualizando…";
        const args = force ? ["clima", city, "--forcar"] : ["clima", city];
        runScript(sistemaScript, args, r => {
            layer.weather.loading = false;
            if (r && r.ok) {
                layer.weather.ready = true;
                layer.weather.cidade = r.cidade || city;
                layer.weather.temp = Number(r.temp || 0);
                layer.weather.feelsLike = Number(r.feels_like !== undefined ? r.feels_like : r.temp || 0);
                layer.weather.humidity = Number(r.humidity || 0);
                layer.weather.windKmh = Number(r.wind_kmh || 0);
                layer.weather.desc = r.desc || "";
                layer.weather.icon = r.icon || "weather-few-clouds-symbolic";
                layer.weather.rainingNow = !!r.raining_now;
                layer.weather.rainShort = r.rain_short || r.desc || "";
                layer.weather.rainDetail = r.rain_detail || "";
                layer.weather.rainLikely = !!r.rain_likely;
                layer.weather.todayMin = Number(r.today_min !== undefined ? r.today_min : r.temp || 0);
                layer.weather.todayMax = Number(r.today_max !== undefined ? r.today_max : r.temp || 0);
                layer.weather.precipToday = r.precip_today || "0 mm";
                layer.weather.uvText = r.uv_text || "0 · Baixo";
                layer.weather.sunLabel = r.sun_label || "Pôr do sol";
                layer.weather.sunTime = r.sun_time || "--";
                layer.weather.updatedAt = r.updated_at || "";
                layer.weather.hourly = Array.isArray(r.hourly) ? r.hourly : [];
                layer.weather.daily = Array.isArray(r.daily) ? r.daily : [];
                layer.weather.ts = Number(r.ts || 0);
                layer.weather.stale = !!r.stale;
                const rainPart = (layer.weather.rainLikely && !layer.weather.rainingNow && layer.weather.rainShort)
                    ? ` · ${layer.weather.rainShort}` : "";
                layer.weatherLine = `${layer.weather.temp}°C · ${layer.weather.desc}${rainPart}`;
                layer.weatherStatus = `${layer.weather.cidade} · ${layer.weatherLine}${layer.weather.stale ? " (cache)" : ""}`;
            } else {
                layer.weatherStatus = (r && r.erro) || "Não foi possível obter o clima";
            }
        });
    }
    Timer {
        id: weatherTimer
        interval: 1200000
        repeat: true
        running: !!layer.cfg.ShowClock && !!layer.cfg.ClockShowWeather && String(layer.cfg.WeatherCity || "").trim() !== "" && !layer.wallpaper.isPreview
        onTriggered: layer.refreshWeather(false)
    }
    Timer {
        id: weatherDebounce
        interval: 900
        onTriggered: layer.refreshWeather(false)
    }

    function openSystemMonitor() {
        runScript(sistemaScript, ["abrir-monitor"], null);
    }

    // ---------- estúdio de agentes de IA ----------
    property var agentsList: []
    property var agentsRecent: []
    property int agentsWaiting: 0
    property var agentsLaunchers: []
    property var agentsSummary: ({ sessions_today: 0, working: 0, waiting: 0, idle: 0 })
    property bool agentsInFlight: false
    property string agentsActiveCmd: ""

    P5Support.DataSource {
        id: agentsExec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            agentsWatchdog.stop();
            disconnectSource(source);
            layer.agentsInFlight = false;
            const lines = String(data["stdout"] || "").trim().split("\n").filter(Boolean);
            let r = null;
            if (lines.length > 0) {
                try { r = JSON.parse(lines[lines.length - 1]); } catch (e) {}
            }
            if (!r || !r.ok) return;
            layer.agentsList = Array.isArray(r.agents) ? r.agents : [];
            layer.agentsRecent = Array.isArray(r.recent) ? r.recent : [];
            layer.agentsWaiting = Number(r.waiting || 0);
            layer.agentsLaunchers = Array.isArray(r.launchers) ? r.launchers : [];
            if (r.summary && typeof r.summary === "object")
                layer.agentsSummary = r.summary;
        }
    }
    Timer {
        id: agentsWatchdog
        interval: 8000
        onTriggered: {
            if (layer.agentsActiveCmd)
                agentsExec.disconnectSource(layer.agentsActiveCmd);
            layer.agentsInFlight = false;
        }
    }
    function fetchAgents() {
        if (agentsInFlight || wallpaper.isPreview)
            return;
        agentsInFlight = true;
        agentsActiveCmd = ["python3", "-I", agentesScript].map(shellQuote).join(" ");
        agentsWatchdog.restart();
        agentsExec.connectSource(agentsActiveCmd);
    }
    function openOrFocusAgent(agentId) {
        if (!agentId)
            return;
        if (wallpaper.activateAgentWindow && wallpaper.activateAgentWindow(agentId))
            return;
        runScript(agentesScript, ["--launch", String(agentId)], () => Qt.callLater(layer.fetchAgents));
    }
    Timer {
        id: agentsTimer
        interval: layer.wallpaper.desktopVisible ? 2500 : 15000
        repeat: true
        triggeredOnStart: true
        running: !!layer.cfg.ShowAgents && !layer.wallpaper.isPreview
        onTriggered: layer.fetchAgents()
    }

    // ---------- favoritos, sincronia de letras, agrupamento e otimização ----------
    property real currentLyricOffset: 0
    function syncCurrentLyricOffset() {
        const t = tracksByUrl[music.url];
        currentLyricOffset = t && typeof t.lyric_offset === "number" ? t.lyric_offset : 0;
    }
    function toggleFavorite(url) {
        const cur = tracksByUrl[url];
        if (!cur) return;
        const nextVal = !cur.favorite;
        const applyVal = (val) => {
            const updated = Object.assign({}, tracksByUrl[url] || cur, { favorite: val });
            const nextMap = Object.assign({}, tracksByUrl);
            nextMap[url] = updated;
            tracksByUrl = nextMap;
            tracksAll = tracksAll.map(x => x.url === url ? Object.assign({}, x, { favorite: val }) : x);
            if (activeList === "__favoritas__")
                rebuildVisible();
        };
        applyVal(nextVal);
        runTool(["favoritar", cur.path, "--valor", nextVal ? "1" : "0"], r => {
            if (!r || !r.ok)
                applyVal(!nextVal);
            else if (typeof r.favorite === "boolean" && r.favorite !== nextVal)
                applyVal(r.favorite);
        });
    }
    function adjustLyricOffset(delta) {
        const t = tracksByUrl[music.url];
        if (!t) return;
        const next = Math.max(-15.0, Math.min(15.0, Math.round((currentLyricOffset + delta) * 10) / 10));
        currentLyricOffset = next;
        t.lyric_offset = next;
        runTool(["atraso-letra", t.path, "--segundos", String(next)], null);
    }
    function resetLyricOffset() {
        const t = tracksByUrl[music.url];
        if (!t) return;
        currentLyricOffset = 0;
        t.lyric_offset = 0;
        runTool(["atraso-letra", t.path, "--segundos", "0"], null);
    }
    function groupLibrary(by) {
        if (libraryBusy || !libraryRoot) return;
        libraryBusy = true;
        libraryActionMsg = by === "album" ? "Agrupando por álbum…" : "Agrupando por artista…";
        runTool(["agrupar", libraryRoot, "--por", by], r => {
            layer.libraryBusy = false;
            if (!r || !r.ok) {
                layer.libraryActionMsg = (r && r.erro) || "Não foi possível organizar as pastas";
                return;
            }
            if (r.movidas > 0)
                layer.libraryActionMsg = `${r.movidas} ${r.movidas === 1 ? "faixa organizada" : "faixas organizadas"} em ${r.pastas} ${r.pastas === 1 ? "playlist" : "playlists"}`;
            else
                layer.libraryActionMsg = "Nenhuma faixa solta com tag suficiente para agrupar";
            layer.metaCache = {};
            layer.scan();
        });
    }
    function optimizeLibrary(bitrate, removeOriginals) {
        if (libraryBusy || !libraryRoot) return;
        libraryBusy = true;
        libraryActionMsg = "Convertendo faixas pesadas para Opus…";
        const args = ["otimizar", libraryRoot, "--bitrate", String(bitrate || 160)];
        if (removeOriginals)
            args.push("--remover-originais");
        runTool(args, r => {
            layer.libraryBusy = false;
            if (!r || !r.ok) {
                layer.libraryActionMsg = (r && r.erro) || "Não foi possível otimizar agora";
                return;
            }
            if (r.convertidas > 0)
                layer.libraryActionMsg = `${r.convertidas} ${r.convertidas === 1 ? "faixa otimizada" : "faixas otimizadas"} · ${String(r.economizados_mb).replace(".", ",")} MB economizados`;
            else
                layer.libraryActionMsg = "Nenhuma faixa pesada para otimizar";
            layer.metaCache = {};
            layer.scan();
        });
    }
    function cleanOriginals() {
        if (libraryBusy || !libraryRoot) return;
        libraryBusy = true;
        libraryActionMsg = "Limpando cópias originais…";
        runTool(["limpar-originais", libraryRoot], r => {
            layer.libraryBusy = false;
            if (r && r.ok)
                layer.libraryActionMsg = `Cópias removidas · ${String(r.liberados_mb).replace(".", ",")} MB liberados`;
            else
                layer.libraryActionMsg = "Não foi possível limpar as cópias";
            layer.scan();
        });
    }
    function setPlaylistVideo(playlistName, videoUrl) {
        let map = {};
        try { map = JSON.parse(cfg.PlaylistVideos || "{}"); } catch (e) {}
        if (videoUrl)
            map[playlistName] = videoUrl;
        else
            delete map[playlistName];
        wallpaper.setConfig("PlaylistVideos", JSON.stringify(map));
    }

    // ---------- recursos de player moderno ----------
    readonly property color playerAccent: cfg.CoverColors && music.coverColor !== "" ? music.coverColor : theme.accent

    property bool measuring: false
    property int lyricsCheckedFor: -1
    property bool lyricsBusy: false
    property string lyricsStatus: ""
    function fetchLyricsNow(force) {
        if (lyricsBusy || !libraryRoot)
            return;
        lyricsBusy = true;
        lyricsStatus = "Buscando letras oficiais no LRCLIB…";
        const args = ["letras", libraryRoot];
        if (force)
            args.push("--forcar");
        runTool(args, r => {
            layer.lyricsBusy = false;
            if (!r || !r.ok) {
                layer.lyricsStatus = (r && r.erro) || "Não foi possível buscar letras agora";
                return;
            }
            if (r.letras > 0) {
                layer.lyricsStatus = `${r.letras} ${r.letras === 1 ? "letra sincronizada salva" : "letras sincronizadas salvas"}`;
                layer.metaCache = {};
                layer.readMeta(layer.music.url);
            } else {
                layer.lyricsStatus = r.verificadas > 0
                    ? "Nenhuma letra sincronizada nova encontrada"
                    : "Todas as faixas já possuem letra";
            }
        });
    }
    function fetchTrackLyrics() {
        const t = tracksByUrl[music.url];
        if (!t || lyricsBusy)
            return;
        lyricsBusy = true;
        lyricsStatus = "Buscando letra oficial da faixa…";
        runTool(["buscar-letra", t.path, "--forcar"], r => {
            layer.lyricsBusy = false;
            if (!r || !r.ok) {
                layer.lyricsStatus = (r && r.erro) || "Não foi possível buscar a letra";
                return;
            }
            if (r.encontrada) {
                layer.lyricsStatus = r.palavra_a_palavra
                    ? "Letra palavra por palavra atualizada (LRCLIB)"
                    : "Letra oficial atualizada (LRCLIB)";
                delete layer.metaCache[t.url];
                layer.readMeta(t.url);
            } else {
                layer.lyricsStatus = "Letra sincronizada não encontrada no LRCLIB";
            }
        });
    }
    function afterScan(list) {
        if (!measuring && list.some(t => t.lufs === null || t.lufs === undefined)) {
            measuring = true;
            runTool(["medir", libraryRoot], () => { measuring = false; scan(); });
        }
        if (cfg.LyricsOnline && lyricsCheckedFor !== list.length) {
            lyricsCheckedFor = list.length;
            runTool(["letras", libraryRoot], r => {
                if (r && r.letras > 0) { metaCache = {}; readMeta(music.url); }
            });
        }
    }

    function countSyllables(word) {
        const clean = String(word || "").toLowerCase().replace(/[^a-záéíóúâêîôûãõàç]/g, "");
        if (!clean)
            return 1;
        const m = clean.match(/[aeiouyáéíóúâêîôûãõà]+/g);
        let c = m ? m.length : 1;
        if (clean.length > 3 && clean.endsWith("e") && !/[aeiouy]e$/.test(clean) && !/(?:le|ce|ge)$/.test(clean))
            c = Math.max(1, c - 1);
        return Math.max(1, c);
    }

    function estimateLineDuration(text) {
        const words = String(text || "").trim().split(/\s+/).filter(Boolean);
        if (!words.length)
            return 1.2;
        let total = 0.25;
        for (let i = 0; i < words.length; i++) {
            const w = words[i];
            total += countSyllables(w) * 0.24 + 0.06;
            if (/[,;:—–]$/.test(w))
                total += 0.22;
            else if (/[.!?]$/.test(w))
                total += 0.30;
        }
        return Math.max(0.85, Math.min(8.5, total));
    }

    function parseLrc(text) {
        const rawLines = String(text || "").split(/\r?\n/);
        let offsetSec = 0;
        const rawEntries = [];

        for (const rawLine of rawLines) {
            const offM = rawLine.match(/^\s*\[offset\s*:\s*([+-]?\d+)\s*\]/i);
            if (offM) {
                offsetSec = parseInt(offM[1], 10) / 1000.0;
                continue;
            }
            const re = /\[(\d+):(\d+(?:\.\d+)?)\]/g;
            const stamps = [];
            let m;
            while ((m = re.exec(rawLine)) !== null)
                stamps.push(parseInt(m[1], 10) * 60 + parseFloat(m[2]));
            if (!stamps.length)
                continue;

            const bodyRaw = rawLine.replace(/\[[^\]]*\]/g, "").trim();
            const wordRe = /<(\d+):(\d+(?:\.\d+)?)>/g;
            const hasWordTags = wordRe.test(bodyRaw);
            const cleanText = bodyRaw.replace(/<\d+:\d+(?:\.\d+)?>/g, "").replace(/\s+/g, " ").trim();
            const low = cleanText.toLowerCase();
            const isBreak = cleanText === "" || low === "♪" || low === "..." || low === "instrumental" || low === "[instrumental]";

            let parsedWords = null;
            let explicitEnd = null;
            if (hasWordTags && !isBreak) {
                wordRe.lastIndex = 0;
                const matches = [];
                let wm;
                while ((wm = wordRe.exec(bodyRaw)) !== null)
                    matches.push({ idx: wm.index, len: wm[0].length, t: parseInt(wm[1], 10) * 60 + parseFloat(wm[2]) });
                if (matches.length > 0) {
                    parsedWords = [];
                    for (let k = 0; k < matches.length; k++) {
                        const startPos = matches[k].idx + matches[k].len;
                        const endPos = (k + 1 < matches.length) ? matches[k + 1].idx : bodyRaw.length;
                        const wTxt = bodyRaw.slice(startPos, endPos).replace(/\s+/g, " ").trim();
                        if (wTxt !== "")
                            parsedWords.push({ t: Math.max(0, matches[k].t - offsetSec), text: wTxt });
                        else if (k === matches.length - 1)
                            explicitEnd = Math.max(0, matches[k].t - offsetSec);
                    }
                    if (!parsedWords.length)
                        parsedWords = null;
                }
            }

            for (const st of stamps) {
                const adj = Math.max(0, st - offsetSec);
                rawEntries.push({
                    t: adj,
                    text: isBreak ? "" : cleanText,
                    isBreak: isBreak,
                    words: parsedWords && stamps.length === 1 ? parsedWords : null,
                    explicitEnd: explicitEnd !== null && stamps.length === 1 ? explicitEnd : null
                });
            }
        }

        rawEntries.sort((a, b) => a.t - b.t);

        // calcula fim vocal real (vocalEnd) e janela de exibição (endT) preservando pausas instrumentais
        const sung = [];
        for (let i = 0; i < rawEntries.length; i++) {
            const cur = rawEntries[i];
            if (cur.isBreak)
                continue;
            const next = (i + 1 < rawEntries.length) ? rawEntries[i + 1] : null;
            let vocalEnd;
            let endT;
            if (cur.explicitEnd !== null) {
                vocalEnd = Math.max(cur.t + 0.25, cur.explicitEnd);
                if (!next)
                    endT = vocalEnd + 0.6;
                else if (next.isBreak)
                    endT = Math.min(next.t, vocalEnd + 0.4);
                else if ((next.t - vocalEnd) > 2.2)
                    endT = vocalEnd + 0.45;
                else
                    endT = Math.max(vocalEnd, next.t);
            } else {
                const estDur = estimateLineDuration(cur.text);
                const maxVocal = next ? Math.max(cur.t + 0.45, next.t - 0.06) : (cur.t + estDur);
                vocalEnd = Math.min(maxVocal, cur.t + estDur);
                if (!next)
                    endT = vocalEnd + 0.8;
                else if (next.isBreak)
                    endT = Math.min(next.t, vocalEnd + 0.55);
                else if ((next.t - vocalEnd) > 3.0)
                    endT = vocalEnd + 0.55;
                else
                    endT = Math.max(cur.t + 0.6, next.t);
            }

            let words = cur.words;
            if (words && words.length > 0) {
                const outW = [];
                for (let w = 0; w < words.length; w++) {
                    const wt = words[w].t;
                    const wEnd = (w + 1 < words.length) ? Math.max(wt + 0.08, words[w + 1].t) : Math.max(wt + 0.12, vocalEnd);
                    outW.push({ t: wt, end: wEnd, text: words[w].text });
                }
                words = outW;
            }
            sung.push({ t: cur.t, end: endT, vocalEnd: vocalEnd, text: cur.text, words: words });
        }
        return sung;
    }

    // retomar de onde parou
    property bool resumeDone: false
    function saveResume() {
        if (!music.url || !cfg.ResumePlayback)
            return;
        wallpaper.setConfig("LastTrack", music.url);
        wallpaper.setConfig("LastPos", Math.floor(music.pos));
    }
    Timer {
        interval: 30000
        repeat: true
        running: layer.music.playing && layer.cfg.ResumePlayback
        onTriggered: layer.saveResume()
    }

    // timer de sono: 0 = desligado, -1 = no fim da faixa, N = minutos
    property int sleepMode: 0
    property real sleepEnd: 0
    property int sleepLeft: 0
    function cycleSleep() {
        const steps = [0, 15, 30, 45, 60, 90, -1];
        setSleep(steps[(steps.indexOf(sleepMode) + 1) % steps.length]);
    }
    function setSleep(m) {
        sleepMode = m;
        sleepEnd = m > 0 ? Date.now() + m * 60000 : 0;
        sleepTick();
    }
    function sleepTick() {
        if (sleepMode <= 0) { sleepLeft = 0; return; }
        const ms = sleepEnd - Date.now();
        sleepLeft = Math.max(1, Math.ceil(ms / 60000));
        if (ms <= 12000) {
            music.command("sleepFade", 12);
            sleepMode = 0;
            sleepLeft = 0;
        }
    }
    Timer { interval: 5000; repeat: true; running: layer.sleepMode > 0; onTriggered: layer.sleepTick() }
    function onTrackChanged() {
        if (sleepMode === -1 && music.playing) {
            music.command("sleepFade", 1.5);
            sleepMode = 0;
        }
        saveResume();
        pushMprisState();
    }

    // fila "Tocar a seguir"
    function trackPayload(url) {
        const t = tracksByUrl[url];
        if (!t) return null;
        return { url: t.url, name: t.name, lufs: typeof t.lufs === "number" ? t.lufs : null };
    }
    function enqueueNext(url) {
        const p = trackPayload(url);
        if (p) music.command("enqueueNext", p);
    }
    function enqueueEnd(url) {
        const p = trackPayload(url);
        if (p) music.command("enqueueEnd", p);
    }
    function removeQueue(idx) { music.command("removeQueue", idx); }
    function moveQueue(from, to) { music.command("moveQueue", { from: from, to: to }); }
    function clearQueue() { music.command("clearQueue"); }
    function playQueueIndex(idx) { music.command("playQueueIndex", idx); }

    property var pendingPlaylistAction: null

    function nextPlaylist() {
        const all = [""].concat(favoriteCount > 0 ? ["__favoritas__"] : []).concat(playlistNames);
        wallpaper.setConfig("MusicPlaylist", all[(all.indexOf(activeList) + 1) % all.length]);
    }
    function selectPlaylist(listName, keepCurrent) {
        const target = String(listName || "");
        if (target === activeList)
            return;
        pendingPlaylistAction = keepCurrent ? { keepCurrent: true } : null;
        wallpaper.setConfig("MusicPlaylist", target);
    }
    function playPlaylist(listName) {
        const target = String(listName || "");
        if (target === activeList) {
            music.command("playFromPlaylist");
            return;
        }
        pendingPlaylistAction = { startPlaying: true };
        wallpaper.setConfig("MusicPlaylist", target);
    }
    function playTrack(url, listName) {
        const target = listName !== undefined ? String(listName || "") : activeList;
        if (target === activeList) {
            const p = trackPayload(url);
            if (p)
                music.command("playUrl", p);
            return;
        }
        pendingPlaylistAction = { playUrl: url };
        wallpaper.setConfig("MusicPlaylist", target);
    }
    function playSolo(url) {
        const p = trackPayload(url);
        if (p)
            music.command("playUrl", p);
    }

    function trackInfo(name) {
        const i = name.indexOf(" - ");
        return i > 0 ? { title: name.slice(i + 3), artist: name.slice(0, i) } : { title: name, artist: "" };
    }

    function sendPlaylist() {
        const list = [];
        for (let i = 0; i < visibleTracks.count; i++) {
            const t = visibleTracks.get(i);
            const full = tracksByUrl[t.fileUrl];
            list.push({ url: t.fileUrl, name: t.fileBaseName, lufs: full && typeof full.lufs === "number" ? full.lufs : null });
        }
        if (!music.ready)
            return;
        const opts = pendingPlaylistAction || {};
        pendingPlaylistAction = null;
        player.run(`wp.setPlaylist(${JSON.stringify(list)}, ${JSON.stringify(opts)})`);
        if (!resumeDone && list.length) {
            resumeDone = true;
            if (cfg.ResumePlayback && cfg.LastTrack && !cfg.AutoplayMusic)
                music.command("cue", { url: cfg.LastTrack, pos: cfg.LastPos });
        }
    }

    function parsedEqBands() {
        const parts = String(cfg.EqBands || "0,0,0,0,0").split(",").map(x => Number(x));
        const out = [0, 0, 0, 0, 0];
        for (let i = 0; i < 5; i++)
            if (isFinite(parts[i])) out[i] = Math.max(-12, Math.min(12, parts[i]));
        return out;
    }

    function sendSettings() {
        player.run(`wp.setSettings(${JSON.stringify({
            volume: cfg.MusicVolume / 100,
            shuffle: cfg.Shuffle,
            repeatCount: cfg.RepeatCount,
            normalize: cfg.Normalize,
            crossfade: cfg.Crossfade,
            smoothPause: cfg.SmoothPause,
            autoplay: cfg.AutoplayMusic,
            visualizer: cfg.ShowVisualizer && cfg.ShowPlayer,
            reactive: !!cfg.MusicReactive && !wallpaper.isPreview,
            eqEnabled: !!cfg.EqEnabled,
            eqBands: parsedEqBands(),
            accent: String(theme.accent),
            visible: wallpaper.desktopVisible,
            pomodoroActive: (typeof player !== "undefined" && player && player.isPomodoro) || layer.pomoRunning,
            pomoSoundStyle: cfg.PomodoroSoundStyle || "sino",
            pomoSoundVolume: Math.max(0.05, Math.min(1, (Number(cfg.PomodoroSoundVolume) || 70) / 100)),
            noiseActive: layer.pomoNoiseActive,
            noiseVolume: Math.max(0.05, Math.min(1, (Number(cfg.PomodoroNoiseVolume) || 40) / 100)),
            noiseType: String(cfg.PomodoroNoiseType || "ruido")
        })})`);
    }

    Connections {
        target: layer.wallpaper.configuration
        function onValueChanged(key, value) {
            Qt.callLater(layer.sendSettings);
            if (key === "LyricsOnline" && value) {
                layer.lyricsCheckedFor = -1;
                layer.afterScan(layer.tracksAll);
            }
            if (key === "PomodoroFocusMin" || key === "PomodoroShortMin" || key === "PomodoroLongMin")
                layer.pomoApplyConfig();
            if (key === "PomodoroWeekStart" || key === "PomodoroPartialCounts")
                layer.pomoStatsRefresh();
            if (key === "FocusDoNotDisturb" && layer.focusMode)
                layer.syncSystemDnd(!!value);
            if (key === "ClockShowWeather" || key === "WeatherCity")
                weatherDebounce.restart();
            if (key === "MprisEnabled") {
                if (value) layer.ensureMpris();
                else layer.stopMpris();
            }
            if (key === "MusicVolume" || key === "Shuffle" || key === "RepeatCount")
                Qt.callLater(layer.pushMprisState);
        }
    }
    Connections {
        target: layer.wallpaper
        function onDesktopVisibleChanged() {
            layer.sendSettings();
            if (!layer.wallpaper.desktopVisible) {
                layer.editMode = false;
                layer.weatherOpen = false;
            } else if (layer.cfg.ShowAgents && !layer.wallpaper.isPreview) {
                layer.fetchAgents();
                agentsTimer.restart();
            }
        }
    }
    Connections {
        target: corner
        function onPanelOpenChanged() {
            if (corner.panelOpen)
                layer.weatherOpen = false;
        }
    }

    // ---------- ponte MPRIS2 (D-Bus) ----------
    property int mprisPort: 0
    property string mprisToken: ""
    property var mprisPollXhr: null
    property bool mprisStarting: false
    property bool mprisDestroyed: false

    function ensureMpris() {
        if (wallpaper.isPreview || !cfg.MprisEnabled || mprisPort > 0 || mprisStarting || mprisDestroyed)
            return;
        mprisStarting = true;
        runScript(mprisScript, ["--ensure"], r => {
            layer.mprisStarting = false;
            if (r && r.ok && r.port && r.token && layer.cfg.MprisEnabled && !layer.mprisDestroyed) {
                layer.mprisPort = r.port;
                layer.mprisToken = r.token;
                layer.pushMprisState();
                layer.pollMpris();
            } else if (layer.cfg.MprisEnabled && !layer.mprisDestroyed) {
                mprisRetryTimer.restart();
            }
        });
    }
    function stopMpris() {
        if (mprisPollXhr) {
            try { mprisPollXhr.abort(); } catch (e) {}
            mprisPollXhr = null;
        }
        if (mprisPort > 0 && mprisToken) {
            const port = mprisPort, tok = mprisToken;
            mprisPort = 0;
            mprisToken = "";
            const xhr = new XMLHttpRequest();
            xhr.open("POST", `http://127.0.0.1:${port}/shutdown`, true);
            xhr.setRequestHeader("X-Token", tok);
            xhr.send("{}");
        } else {
            mprisPort = 0;
            mprisToken = "";
        }
    }
    function pushMprisState() {
        if (!mprisPort || !mprisToken || wallpaper.isPreview || mprisDestroyed)
            return;
        const xhr = new XMLHttpRequest();
        xhr.open("POST", `http://127.0.0.1:${mprisPort}/state`, true);
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.setRequestHeader("X-Token", mprisToken);
        const payload = {
            playing: !!music.playing,
            url: music.url || "",
            title: music.info.title || music.name || "",
            artist: music.info.artist || "",
            album: music.info.album || "",
            cover: music.cover ? String(music.cover).split("?")[0] : "",
            pos: music.pos || 0,
            dur: music.dur || 0,
            volume: (cfg.MusicVolume ?? 60) / 100,
            shuffle: !!cfg.Shuffle,
            repeatCount: Number(cfg.RepeatCount ?? 0),
            canGoNext: visibleTracks.count > 1 || (music.queue && music.queue.length > 0),
            canGoPrev: visibleTracks.count > 0
        };
        xhr.send(JSON.stringify(payload));
    }
    function handleMprisCmd(c) {
        if (!c || !c.cmd) return;
        if (c.cmd === "setVolume") wallpaper.setConfig("MusicVolume", Math.max(0, Math.min(100, Number(c.arg) || 0)));
        else if (c.cmd === "setShuffle") wallpaper.setConfig("Shuffle", !!c.arg);
        else if (c.cmd === "setRepeat") wallpaper.setConfig("RepeatCount", Number(c.arg) || 0);
        else music.command(c.cmd, c.arg);
    }
    function pollMpris() {
        if (!mprisPort || !mprisToken || mprisDestroyed || !cfg.MprisEnabled || wallpaper.isPreview)
            return;
        const xhr = new XMLHttpRequest();
        mprisPollXhr = xhr;
        xhr.open("GET", `http://127.0.0.1:${mprisPort}/poll`, true);
        xhr.setRequestHeader("X-Token", mprisToken);
        xhr.timeout = 25000;
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (layer.mprisPollXhr === xhr)
                layer.mprisPollXhr = null;
            if (layer.mprisDestroyed || !layer.cfg.MprisEnabled || !layer.mprisPort)
                return;
            if (xhr.status === 200) {
                try {
                    const res = JSON.parse(xhr.responseText);
                    for (const c of (res.commands || []))
                        layer.handleMprisCmd(c);
                } catch (e) {}
                Qt.callLater(layer.pollMpris);
            } else {
                layer.mprisPort = 0;
                layer.mprisToken = "";
                mprisRetryTimer.restart();
            }
        };
        xhr.send();
    }
    Timer {
        id: mprisHeartbeat
        interval: 5000
        repeat: true
        running: layer.mprisPort > 0 && layer.music.playing
        onTriggered: layer.pushMprisState()
    }
    Timer {
        id: mprisRetryTimer
        interval: 3000
        onTriggered: layer.ensureMpris()
    }

    // ---------- estado da música (vem da página de áudio do player) ----------
    readonly property QtObject music: QtObject {
        property bool ready: false
        property bool playing: false
        property int index: -1
        property string url: ""
        property string name: ""
        property real pos: 0
        property real dur: 0
        property real bass: 0
        property var queue: []
        property string cover: ""
        property string coverColor: ""
        property var lyrics: []
        property var tags: ({})
        property real audioLatency: 0
        property real posStamp: 0
        onPosChanged: posStamp = Date.now()
        readonly property var info: {
            const f = layer.trackInfo(name);
            const t = layer.tracksByUrl[url] || {};
            return { title: t.title || tags.title || f.title, artist: t.artist || tags.artist || f.artist,
                     album: t.album || tags.album || "", year: t.year || String(tags.date || "").slice(0, 4) };
        }
        onUrlChanged: {
            layer.syncCurrentLyricOffset();
            layer.readMeta(url);
            layer.onTrackChanged();
        }
        onPlayingChanged: {
            layer.saveResume();
            layer.pushMprisState();
        }
        onDurChanged: layer.pushMprisState()
        onCoverChanged: layer.pushMprisState()
        function command(cmd, arg) {
            player.run(`wp.command(${JSON.stringify(cmd)}, ${JSON.stringify(arg ?? null)})`);
        }
    }

    // ---------- capa e tags (ffmpeg local, com cache em ~/.cache) ----------
    property var metaCache: ({})
    readonly property string coverScript: decodeURIComponent(Qt.resolvedUrl("../code/capa.sh").toString().replace("file://", ""))

    function shellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }
    function coverCacheUrl(url) {
        if (!url)
            return "";
        const base = StandardPaths.writableLocation(StandardPaths.GenericCacheLocation).toString().replace("file://", "");
        return "file://" + base + "/cambrith-wallpaper/capas/" + Qt.md5(url) + ".jpg";
    }
    function readMeta(url) {
        music.cover = "";
        music.coverColor = "";
        music.lyrics = [];
        music.tags = {};
        if (!url)
            return;
        const c = metaCache[url];
        if (c) {
            music.cover = c.cover;
            music.coverColor = c.color;
            music.lyrics = c.lyrics;
            music.tags = c.tags;
            return;
        }
        const file = decodeURIComponent(url.replace("file://", ""));
        const out = coverCacheUrl(url).replace("file://", "");
        const cmd = ["sh", coverScript, file, out].map(shellQuote).join(" ");
        metaExec.pending[cmd] = url;
        metaExec.connectSource(cmd);
    }
    P5Support.DataSource {
        id: metaExec
        engine: "executable"
        connectedSources: []
        property var pending: ({})
        onNewData: (source, data) => {
            const url = pending[source];
            delete pending[source];
            disconnectSource(source);
            if (!url)
                return;
            const outText = String(data["stdout"] || "");
            let cover = "";
            const m = outText.match(/^CAPA:(.*)$/m);
            if (m)
                cover = "file://" + m[1];
            const cm = outText.match(/^COR:(#[0-9a-fA-F]{6})$/m);
            const color = cm ? cm[1] : "";
            let lyrics = [];
            const lm = outText.match(/^LETRA:(.*)$/m);
            if (lm) {
                try { lyrics = layer.parseLrc(JSON.parse(lm[1])); } catch (e) {}
            }
            let tags = {};
            try {
                const t = JSON.parse(outText.slice(outText.indexOf("\n{") + 1)).format.tags || {};
                for (const k in t)
                    tags[k.toLowerCase()] = String(t[k]).trim();
            } catch (e) {}
            layer.metaCache[url] = { cover: cover, color: color, lyrics: lyrics, tags: tags };
            if (layer.music.url === url) {
                layer.music.cover = cover;
                layer.music.coverColor = color;
                layer.music.lyrics = lyrics;
                layer.music.tags = tags;
            }
        }
    }

    // ---------- organizar músicas: capa oficial, álbum e ano (MusicBrainz) ----------
    property bool organizing: false
    property string organizeStatus: ""
    readonly property string organizeScript: decodeURIComponent(Qt.resolvedUrl("../code/organizar.py").toString().replace("file://", ""))
    function organize() {
        if (organizing)
            return;
        organizing = true;
        organizeStatus = "Buscando capas oficiais…";
        const folder = decodeURIComponent(String(cfg.MusicFolder).replace("file://", ""));
        organizeExec.connectSource(["python3", "-I", organizeScript, "organizar", folder].map(shellQuote).join(" "));
    }
    P5Support.DataSource {
        id: organizeExec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            layer.organizing = false;
            const lines = String(data["stdout"] || "").trim().split("\n");
            let fim = null;
            try { fim = JSON.parse(lines[lines.length - 1]).fim; } catch (e) {}
            if (!fim) {
                layer.organizeStatus = "Não foi possível organizar agora. Verifique a internet e tente de novo.";
                return;
            }
            const parts = [];
            if (fim.organizadas) parts.push(fim.organizadas === 1 ? "1 música organizada" : fim.organizadas + " músicas organizadas");
            if (fim.ja_estavam) parts.push(fim.ja_estavam + " já estavam");
            if (fim.nao_encontradas) parts.push(fim.nao_encontradas + " sem capa oficial");
            if (fim.erros) parts.push(fim.erros + " com erro");
            layer.organizeStatus = parts.length ? parts.join(" · ") : "Nenhuma música na pasta";
            layer.metaCache = {};
            layer.readMeta(layer.music.url);
            layer.scan();
        }
    }

    function onEngineReady() {
        music.ready = true;
        sendSettings();
        sendPlaylist();
    }

    Component.onCompleted: {
        pomoApplyConfig();
        pomoRollDay();
        if (wallpaper.isPreview)
            pomoLoaded = true;
        else
            runScript(pomodoroScript, ["estado", "--ler"], r => pomoRestore(r && r.ok ? r.estado : null));
        pomoTasksLoad();
        pomoStatsRefresh();
        if (!wallpaper.isPreview) {
            if (cfg.MprisEnabled) ensureMpris();
            if (cfg.ClockShowWeather && String(cfg.WeatherCity || "").trim() !== "") refreshWeather(false);
        }
    }
    Component.onDestruction: {
        pomoRunning = false;
        pomoEndTimeMs = 0;
        if (focusMode || focusDndActive)
            syncSystemDnd(false);
        mprisDestroyed = true;
        saveResume();
        stopMpris();
    }

    // ---------- linhas-guia ----------
    Rectangle {
        x: Math.round(layer.guideV)
        width: 1
        height: layer.height
        color: layer.theme.accent
        opacity: layer.guideV >= 0 ? 0.55 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
    }
    Rectangle {
        y: Math.round(layer.guideH)
        height: 1
        width: layer.width
        color: layer.theme.accent
        opacity: layer.guideH >= 0 ? 0.55 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
    }

    // ---------- widgets ----------
    ClockWidget {
        id: clock
        host: layer
    }

    PlayerWidget {
        id: player
        host: layer
    }

    StatsWidget {
        id: statsWidget
        host: layer
    }

    AgentsWidget {
        id: agentsWidget
        host: layer
    }

    MouseArea {
        anchors.fill: parent
        z: 49
        enabled: layer.weatherOpen
        visible: layer.weatherOpen
        onClicked: layer.weatherOpen = false
    }

    WeatherPopover {
        id: weatherPopover
        host: layer
        anchorItem: clock
        avoidItem: statsWidget
        z: 50
    }

    CornerControls {
        id: corner
        host: layer
        z: 100
    }
}
