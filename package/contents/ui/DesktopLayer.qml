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

    // linhas-guia exibidas enquanto um widget é arrastado (-1 = escondida)
    property real guideV: -1
    property real guideH: -1

    function openSettings() {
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

    // ---------- playlists: cada subpasta da pasta de músicas é uma playlist ----------
    // "Todas" toca tudo (arquivos soltos + todas as subpastas). O varredor (find) lê no máximo
    // um nível de subpastas e ignora pastas ocultas (.originais, .capas).
    readonly property var audioFilters: ["*.mp3", "*.ogg", "*.opus", "*.flac", "*.m4a", "*.aac", "*.wav", "*.webm"]
    property var tracksAll: []          // [{ url, name, list }]
    property var playlistInfo: []       // [{ name, count }] só das subpastas
    readonly property var playlistNames: playlistInfo.map(p => p.name)
    // lista ativa: "" = todas; nome que não existe mais volta para "todas"
    readonly property string activeList: playlistNames.indexOf(cfg.MusicPlaylist || "") >= 0 ? cfg.MusicPlaylist : ""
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
                    cover: f.cover, complete: f.complete
                };
                byUrl[t.url] = t;
                if (f.list)
                    counts[f.list] = (counts[f.list] || 0) + 1;
                return t;
            });
            layer.tracksByUrl = byUrl;
            layer.tracksAll = list;
            layer.playlistInfo = Object.keys(counts).sort((a, b) => a.localeCompare(b)).map(n => ({ name: n, count: counts[n] }));
            layer.rebuildVisible();
        });
    }

    // executa uma ordem do organizador (python local) e devolve o JSON da última linha
    property var toolCallbacks: ({})
    readonly property string toolScript: decodeURIComponent(Qt.resolvedUrl("../code/organizar.py").toString().replace("file://", ""))
    function runTool(args, callback) {
        const cmd = ["python3", "-I", toolScript].concat(args).map(shellQuote).join(" ");
        toolCallbacks[cmd] = callback;
        toolExec.connectSource(cmd);
    }
    P5Support.DataSource {
        id: toolExec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            const cb = layer.toolCallbacks[source];
            delete layer.toolCallbacks[source];
            if (!cb)
                return;
            const lines = String(data["stdout"] || "").trim().split("\n");
            let r = null;
            try { r = JSON.parse(lines[lines.length - 1]); } catch (e) {}
            cb(r);
        }
    }
    property var tracksByUrl: ({})

    function rebuildVisible() {
        visibleTracks.clear();
        for (const t of tracksAll)
            if (activeList === "" || t.list === activeList)
                visibleTracks.append({ fileBaseName: t.name, fileUrl: t.url, filePath: t.path, title: t.title, artist: t.artist,
                                      album: t.album, year: t.year, complete: t.complete, list: t.list });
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

    // passa para a próxima playlist (Todas -> A -> B -> ... -> Todas)
    function nextPlaylist() {
        const all = [""].concat(playlistNames);
        wallpaper.setConfig("MusicPlaylist", all[(all.indexOf(activeList) + 1) % all.length]);
    }

    function trackInfo(name) {
        // "Artista - Música" vira título + artista
        const i = name.indexOf(" - ");
        return i > 0 ? { title: name.slice(i + 3), artist: name.slice(0, i) } : { title: name, artist: "" };
    }

    function sendPlaylist() {
        const list = [];
        for (let i = 0; i < visibleTracks.count; i++) {
            const t = visibleTracks.get(i);
            list.push({ url: t.fileUrl, name: t.fileBaseName });
        }
        player.run(`wp.setPlaylist(${JSON.stringify(list)})`);
    }

    function sendSettings() {
        player.run(`wp.setSettings(${JSON.stringify({
            volume: cfg.MusicVolume / 100,
            shuffle: cfg.Shuffle,
            repeatCount: cfg.RepeatCount,
            autoplay: cfg.AutoplayMusic,
            visualizer: cfg.ShowVisualizer && cfg.ShowPlayer,
            accent: String(theme.accent),
            visible: wallpaper.desktopVisible
        })})`);
    }

    Connections {
        target: layer.wallpaper.configuration
        function onValueChanged() {
            Qt.callLater(layer.sendSettings);
        }
    }
    Connections {
        target: layer.wallpaper
        function onDesktopVisibleChanged() {
            layer.sendSettings();
            if (!layer.wallpaper.desktopVisible)
                layer.editMode = false;
        }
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
        // capa e tags lidas do arquivo (vazias até a leitura terminar)
        property string cover: ""
        property var tags: ({})
        readonly property var info: {
            const f = layer.trackInfo(name);
            const t = layer.tracksByUrl[url] || {};
            return { title: t.title || tags.title || f.title, artist: t.artist || tags.artist || f.artist,
                     album: t.album || tags.album || "", year: t.year || String(tags.date || "").slice(0, 4) };
        }
        onUrlChanged: layer.readMeta(url)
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
    function readMeta(url) {
        music.cover = "";
        music.tags = {};
        if (!url)
            return;
        const c = metaCache[url];
        if (c) {
            music.cover = c.cover;
            music.tags = c.tags;
            return;
        }
        const file = decodeURIComponent(url.replace("file://", ""));
        const out = (StandardPaths.writableLocation(StandardPaths.GenericCacheLocation).toString().replace("file://", "")
                     + "/cambrith-wallpaper/capas/" + Qt.md5(url) + ".jpg");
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
            let tags = {};
            try {
                const t = JSON.parse(outText.slice(outText.indexOf("{"))).format.tags || {};
                for (const k in t)
                    tags[k.toLowerCase()] = String(t[k]).trim();
            } catch (e) {}
            layer.metaCache[url] = { cover: cover, tags: tags };
            if (layer.music.url === url) {
                layer.music.cover = cover;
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
            // relê a biblioteca e a capa da música atual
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

    CornerControls {
        id: corner
        host: layer
    }
}
