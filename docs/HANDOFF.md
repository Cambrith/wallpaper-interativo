# Handoff Técnico: Wallpaper Interativo (`cambrith.wallpaper.interativo`)

Guia completo de arquitetura, roteamento rápido por tarefa, regras do ambiente, armadilhas já resolvidas e checklist de validação para qualquer agente de IA (**Claude**, **Antigravity**, **Codex**, **Minerva**, **Nod**) implementar melhorias nos widgets ou na área de trabalho sem causar regressões.

- **Atualizado em:** 08/12/2026 (inclui o ruído branco do Pomodoro)
- **Dono:** `cambrith` (pt-BR)
- **Repositório:** `https://github.com/Cambrith/wallpaper-interativo.git` (branch `main`)
- **Diretório local:** `/home/cambrith/Projetos/wallpaper-interativo`
- **Pacote instalado no Plasma:** `~/.local/share/plasma/wallpapers/cambrith.wallpaper.interativo/`

---

## 1. Ambiente Real e Restrições do Dono

| Item | Valor verificado |
|---|---|
| Sistema / Desktop | Gentoo Linux, **KDE Plasma 6 (Wayland)**, Qt **6.11** |
| Tela principal | `1920×1080` (contêiner da tela 0; tela secundária desativada usa `org.kde.image`) |
| Safe areas (`DesktopLayer.qml`) | Painel topo `38 px`, dock inferior `60 px` → `safeTop: 54`, `safeBottom: 84`, `safeSide: 40` |
| Biblioteca de músicas | `~/Músicas/Papel de Parede` (fora do repo Git) |
| Idioma da UI | **100% pt-BR** (rótulos, tooltips, descrições, commits) |

### Regras inegociáveis ao trabalhar neste projeto
1. **Visual limpo e sem poluição:** `cambrith` rejeita texto redundante/cortado, elementos apertados, cores agressivas ou sobreposições. Sempre inspecione capturas em prévia offscreen antes de aplicar.
2. **Zero chaves de API ou serviços pagos na nuvem** sem pedir aprovação antes. As únicas integrações externas gratuitas e anônimas atuais são **Open-Meteo ECMWF** (clima), **MusicBrainz + Cover Art Archive** (metadados/capas sob demanda) e **LRCLIB** (letras sincronizadas oficiais). Sons embutidos (ex.: ruído branco) são arquivos locais do pacote, nunca streaming.
3. **Python stdlib puro:** todo script chamado pelo QML roda em modo isolado `python3 -I`. Não dependa de pacotes `pip` terceiros dentro de `package/contents/code/`.
4. **Não atrapalhar janelas do usuário:** nunca alterne ou maximize janelas reais da área de trabalho para testar; use `tools/preview.qml` (`QT_QPA_PLATFORM=offscreen qml6`).
5. **Aviso antes de `./aplicar.sh`:** o script atualiza via `kpackagetool6` e **reinicia o `plasma-plasmashell`** (~6 s piscando a tela/painéis). Evite rodar sem necessidade durante o trabalho iterativo; valide tudo offscreen antes.
6. **Elevação de privilégios (`sudo-temp`):** este plugin é 100% user-space (não precisa de `root`). Caso alguma outra tarefa de sistema precise de `sudo`, rode `/usr/local/bin/sudo-temp verify` antes e só prossiga com `VERDICT: OK`.
7. **Commits e entrega:** sempre testar após a última edição, aplicar via `./aplicar.sh`, conferir `journalctl --user -u plasma-plasmashell`, e ao finalizar fazer commit em pt-BR e `git push origin main`.

---

## 2. Roteamento Rápido: Onde Mexer Para Cada Tipo de Pedido

| O que o usuário pediu | Arquivos principais | Observação-chave |
|---|---|---|
| **Novo widget ou layout global** | [main.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/main.qml), [DesktopLayer.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/DesktopLayer.qml), [Movable.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/Movable.qml), [main.xml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/config/main.xml) | Todo widget móvel herda `Movable`, persiste posição fracional `0..1` no `KConfig` (`main.xml`) e recebe `host: layer`. |
| **Vídeo de fundo / luz / chuva / pausa** | [main.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/main.qml), [Effects.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/Effects.qml), [WindowWatcher.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/WindowWatcher.qml), `video/` | Vídeo padrão VAAPI (`PlaybackRate`, brilho/saturação/blur, `PauseWhenMaximized`, troca por hora/playlist). |
| **Relógio, data ou clima/chuva** | [ClockWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/ClockWidget.qml), [WeatherPopover.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/WeatherPopover.qml), [sistema.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/sistema.py) | `sistema.py` usa cache v4 (`~/.cache/cambrith-wallpaper/clima.json`); incremente `"v"` se mudar o schema JSON. |
| **Player, fila, capa ou visualizador** | [PlayerWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/PlayerWidget.qml), [audio.js](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/audio/audio.js), [capa.sh](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/capa.sh) | `audio.js` roda em `WebEngineView` invisível/ativo e publica estado no `document.title` JSON. |
| **Letras sincronizadas (palavra a palavra)** | [organizar.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/organizar.py), [letra.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/letra.py), [DesktopLayer.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/DesktopLayer.qml), [PlayerWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/PlayerWidget.qml) | Letras ficam em modo dedicado (`cardMode === "lyrics"`), **nunca** sobrepostas ao visualizador do modo música. |
| **Favoritos e biblioteca de músicas** | [organizar.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/organizar.py), [DesktopLayer.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/DesktopLayer.qml), [PlayerWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/PlayerWidget.qml), [SettingsPanel.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/SettingsPanel.qml) | Favoritos são gravados em `~/.config/cambrith-wallpaper/favorites.json` (nunca regravar áudio com `ffmpeg`). |
| **Pomodoro, sons, ruído branco e Modo Foco / DND** | [DesktopLayer.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/DesktopLayer.qml), [PlayerWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/PlayerWidget.qml), [SettingsPanel.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/SettingsPanel.qml), [foco.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/foco.py), [audio.js](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/audio/audio.js), `assets/sons/` | `foco.py` controla D-Bus `org.freedesktop.Notifications.Inhibit`; `audio.js` sintetiza chimes Web Audio e toca o ruído branco em loop sem emenda (ver 4.6). |
| **Painel de configurações / canto** | [SettingsPanel.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/SettingsPanel.qml), [CornerControls.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/CornerControls.qml) | 3 categorias e 8 seções no painel lateral (`z: 100` em `CornerControls` para ficar acima do `PlayerWidget`). |
| **Cartão de desempenho (CPU/GPU/RAM)** | [StatsWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/StatsWidget.qml), [sistema.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/sistema.py) | Coleta local via `/proc` e `/sys` + abre `plasma-systemmonitor` no clique. |
| **Estúdio Pixel-Art dos Agentes de IA** | [AgentsWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/AgentsWidget.qml), [agentes.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/agentes.py), [gen_sprites.py](file:///home/cambrith/Projetos/wallpaper-interativo/tools/gen_sprites.py) | Sprites `2×` sem suavização (`smooth: false`); detector consolida CLIs/logs ativos sem daemons ociosos. |
| **MPRIS2 / teclas de mídia do Plasma** | [mpris.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/mpris.py), [DesktopLayer.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/DesktopLayer.qml) | Servidor HTTP local (`127.0.0.1` + `X-Token` efêmero) conectado ao barramento D-Bus `org.mpris.MediaPlayer2`. |

---

## 3. Arquitetura Completa

```text
wallpaper-interativo/
├── aplicar.sh / voltar.sh / devolver-relogio-painel.sh / medir.sh
├── docs/
│   ├── HANDOFF.md                       # Este guia técnico para agentes
│   └── pesquisa-player.md               # Pesquisa de UX de players modernos
├── package/
│   ├── metadata.json                    # KPackageStructure Plasma/Wallpaper (id: cambrith.wallpaper.interativo)
│   └── contents/
│       ├── config/main.xml              # 96 chaves de configuração persistidas no KConfig
│       ├── assets/
│       │   ├── icons/                   # SVGs monocromáticos com .ColorScheme-Text:
│       │   │                            # pomodoro.svg, focus-target.svg, lyrics.svg,
│       │   │                            # heart-filled.svg, heart-outline.svg, white-noise.svg
│       │   ├── sons/ruido-branco.opus   # Ruído de foco sintetizado (4 min, loop perfeito, -20 LUFS) — tools/gerar_ruido.py
│       │   └── agents/                  # Sprites pixel-art (gen_sprites.py) + ai_icon.svg
│       ├── images/                      # Texturas GPU (gerar_texturas.py)
│       ├── code/
│       │   ├── agentes.py               # Monitor de agentes ativos (/proc + logs + DB Antigravity)
│       │   ├── sistema.py               # Hardware stats + clima Open-Meteo ECMWF (v4)
│       │   ├── organizar.py             # Biblioteca, favoritos, offsets, LRCLIB word-sync, Opus, MusicBrainz
│       │   ├── pomodoro.py              # Estado do timer, histórico, tarefas, CSV, importação e notificações (JSON local)
│       │   ├── foco.py                  # Controle D-Bus de Não Perturbe (Inhibit/UnInhibit + watchdog Plasma)
│       │   ├── letra.py                 # Leitura rápida de .lrc local / tags embutidas
│       │   ├── capa.sh / capa_ajusta.py # Extração/cache de capas e cor dominante
│       │   └── mpris.py                 # Ponte D-Bus org.mpris.MediaPlayer2 ↔ HTTP+X-Token
│       └── ui/
│           ├── main.qml                 # WallpaperItem: vídeo + efeitos + injeta DesktopLayer
│           ├── DesktopLayer.qml         # Hub central de estado, Pomodoro, Foco/DND, scan e parseLrc
│           ├── Movable.qml              # Base arrastável (hold 170ms, mola, tilt, linhas-guia com ímã)
│           ├── ClockWidget.qml          # Relógio + pílula clima/chuva (e selo Pomodoro em foco)
│           ├── WeatherPopover.qml       # Popover de previsão horária e 3 dias com anti-colisão
│           ├── PlayerWidget.qml         # Card multimodo: music | browse | queue | pomodoro | lyrics
│           ├── SettingsPanel.qml        # Painel 830×650 em 3 categorias / 8 seções + editor de faixa
│           ├── CornerControls.qml       # 4 atalhos (Foco, Ajustes, Música, Vídeo) + faixa Organizar (z: 100)
│           ├── StatsWidget.qml          # Cartão de CPU/GPU/RAM/Swap/Disco/Rede/Bateria
│           ├── AgentsWidget.qml         # Estúdio pixel-art dos agentes ativos + histórico
│           ├── Effects.qml              # MultiEffect + vinheta + hora do dia + chuva + grão + luz reativa
│           ├── WindowWatcher.qml        # Pausa vídeo quando há janela maximizada/fullscreen
│           ├── config.qml               # Tela mínima nativa no diálogo do Plasma
│           └── audio/
│               ├── audio.html
│               └── audio.js             # Web Audio (2 decks, LUFS, EQ 5 bandas, FFT, chimes, ruído branco, clock 200ms)
├── tests/test_wallpaper.py              # 21 testes unitários e de integração (inclui Node VM para audio.js e o ruído branco)
└── tools/
    ├── preview.qml                      # Renderiza todos os widgets e modos em PNGs offscreen
    ├── gen_sprites.py / gerar_texturas.py / gerar_ruido.py / medir-ab.sh / visualizador-teste.html
```

### Persistência e caches fora do repositório
- `~/.config/cambrith-wallpaper/favorites.json`: mapa atômico `{ "/caminho/arquivo": true|false }`.
- `~/.cache/cambrith-wallpaper/tags.json` (`v:2`): metadados + duração + medição `lufs` via EBU R128.
- `~/.cache/cambrith-wallpaper/lyric_offsets.json`: deslocamento manual por faixa (`-15.0` a `+15.0 s`).
- `~/.cache/cambrith-wallpaper/clima.json` (`v:4`): cache de previsão por 20 minutos.
- `~/.cache/cambrith-wallpaper/capas/`: capas em cache indexadas por MD5 da URL.
- `~/.cache/cambrith-wallpaper/foco.json` (permissão `0600`): estado/PID do daemon de Não Perturbe (`foco.py`).

---

## 4. Decisões Críticas e Armadilhas Já Resolvidas (Não Regredir!)

### 4.1. Injeção no `Desktop`, `z-order` e `qmllint` (Qt 6.11)
- **Mouse no wallpaper:** O `WallpaperItem` do Plasma não recebe eventos de ponteiro por padrão, por isso `main.qml` injeta `DesktopLayer` em `main.Window.window.contentItem` com `z: 100000`.
- **Nome proibido:** nunca declare `property ... layer` dentro de `WallpaperItem` (`Item.layer` é `FINAL` em Qt 6); no raiz se chama `widgets`, e nos filhos `host`.
- **Ordem `z` das camadas:**
  - `PlayerWidget`: `z: cardMode !== "music" ? 20 : 0` (sobe quando abre fila, playlists, letras ou Pomodoro).
  - `CornerControls`: **`z: 100`** (garante que `SettingsPanel` nunca fique atrás do `PlayerWidget`).
  - `PlayerWidget` `floatingTip`: camada única global `z: 2000` fora dos cabeçalhos, evitando corte por `clip` ou sobreposição com o título da faixa.
- **Zero binding loops com texto:** largura do `floatingTip` usa `TextMetrics` (`fTipTitleMetrics`, `fTipHintMetrics`), nunca `implicitWidth` de um `Text` com `WordWrap` preso à largura do pai.
- **`font.pixelSize`:** sempre inteiro (`int`). Decimais como `12.5` quebram o carregamento inteiro do componente no Qt 6 (`Invalid property assignment: int expected`).
- **Layouts:** itens filhos diretos de `RowLayout`/`ColumnLayout`/`GridLayout` devem usar `Layout.preferredWidth`/`Layout.preferredHeight`, nunca `width:`/`height:` diretos.
- **Sem cascata de `ColorAnimation`:** não coloque `Behavior on color` numa propriedade compartilhada (`SettingsPanel.activeAccent`) se os controles filhos (`Toggle`, `Pill`, `Segmented`) já tiverem `Behavior on color`.

### 4.2. Ícones SVG customizados no Plasma 6 e no Preview Offscreen
- Todos os ícones em `package/contents/assets/icons/` usados com `Kirigami.Icon { isMask: true }` **devem** declarar:
  ```xml
  <style type="text/css" id="current-color-scheme">.ColorScheme-Text { color: #eef3fb; }</style>
  ```
  e `class="ColorScheme-Text" fill="currentColor"`. Sem isso, no modo `offscreen` do `qml6` (onde o tema KDE completo pode não ser aplicado), o SVG renderiza todo preto!
- Caso específico **`heart-filled.svg`**: usa `.ColorScheme-Text { color: #F43F5E; }` para sempre renderizar em vermelho vivo tanto com `isMask: true` no Plasma quanto em fallback offscreen.

### 4.3. Player de Áudio (`audio.js`) e Favoritos
- **Por que `cmd_favoritar` NÃO usa `ffmpeg`:**
  1. Regravar o áudio alterava `st.st_size` em ~20 bytes, fazendo `cmd_listar` invalidar o cache `lufs` e mandar `lufs: null` para `audio.js`, o que causava um **pico súbito de volume** (de `-14 LUFS` para `0 dB`).
  2. Em arquivos `.opus`, o `ffmpeg` grava metadados no stream (`stream_tags`), mas `-metadata WP_FAVORITE=0` escrevia apenas em `format_tags`, impossibilitando desfavoritar `.opus`.
  - **Solução atual:** favoritos vivem exclusivamente em `~/.config/cambrith-wallpaper/favorites.json` (com fallback de leitura para tag legada `wp_favorite == "1"` caso ainda não haja entrada no JSON; `false` explícito no JSON sobrescreve qualquer tag presa). Chaves são migradas automaticamente em `_move_track_and_sidecars()` e `cmd_otimizar()`.
  - Em `DesktopLayer.toggleFavorite(url)`, `tracksByUrl` é recriado imutavelmente (nunca mutar `t.favorite = ...` *in-place* nem chamar `scan()` completo ao favoritar).
  - Em `audio.js` `wp.setPlaylist`, `lufs` já conhecido da faixa em execução é preservado caso chegue `lufs: null`.

### 4.4. Modo Música Limpo + Tela Dedicada de Letras + Precisão Palavra a Palavra
- **Separação visual estrita:** no modo `"music"`, o visualizador fica 100% desobstruído (sem texto por cima das barras). O botão circular com [lyrics.svg](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/assets/icons/lyrics.svg) no topo direito abre o modo `"lyrics"` (`lyricsCol`).
- **Sempre palavras inteiras:** `buildKaraokeHtml` em [PlayerWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/PlayerWidget.qml) **nunca** fatia caracteres dentro de uma palavra; interpola a cor `#7d8ca6` → `#ffffff` na palavra inteira.
- **Precisão temporal (5 pilares integrados):**
  1. [organizar.py](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/code/organizar.py) consome `lyricsfile` (`hasWordSync: true`) do LRCLIB em milissegundos, valida por linha com `_words_are_sane()` para descartar rajadas colapsadas do alinhador do servidor e gera Enhanced LRC com tag explícita de fim `<mm:ss.xxx>`.
  2. Auto-compensação de silêncio inicial (`_detect_leading_silence` via `ffmpeg silencedetect` + `_apply_leading_silence_offset`) adiciona `[offset:-ms]` quando um arquivo local (ex.: rip de videoclipe) tem intro silenciosa maior que a versão de estúdio. *Lembrete de sinal em `parseLrc`: `adj = st - offsetSec`, logo `[offset:-1000]` atrasa a letra em `+1 s`.*
  3. [audio.js](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/audio/audio.js) publica posição a cada `200 ms` + no evento `playing`, incluindo `sentAt` e `latency` (`outputLatency + baseLatency`).
  4. [PlayerWidget.qml](file:///home/cambrith/Projetos/wallpaper-interativo/package/contents/ui/PlayerWidget.qml) interpola `livePos` a `33 ms` com `computeLivePos()` compensando atraso de IPC e latência de áudio.
  5. `parseLrc` separa `vocalEnd` real do tempo em tela (`end`), preservando pausas instrumentais (`♪ · · ·`), e `buildKaraokeHtml` ilumina no **ataque vocal** (`w.t`, rampa curta de `50–140 ms` com `+40 ms` de avanço visual). Há ajuste ao vivo direto na tela de letras via botão **`± Sinc`**.

### 4.5. Pomodoro, Áudio de Foco e Modo Foco / DND
- **Isolamento atômico ao entrar no Pomodoro (`setCardMode("pomodoro")` / `pomoStart()`):** chama `haltMusicForPomodoro()` (salva posição de retomada, zera timer de sono, pausa imediatamente os 2 decks em `audio.js` limpando `fadeTimer`/`pausing`/barras sem esperar fade) e bloqueia autoplay enquanto `pomodoroActive` for verdadeiro.
- **Contagem sem drift:** baseada em timestamp absoluto (`pomoEndTimeMs = Date.now() + pomoRemainingMs`), não em contagem de ticks de `Timer`.
- **DND automático (`foco.py`):** ao iniciar foco com `PomodoroAutoFocusMode` e `FocusDoNotDisturb` ativos, executa `foco.py --enable --watch-plasma`, mantendo `org.freedesktop.Notifications.Inhibit` vivo e liberando automaticamente caso o foco pause, termine ou o Plasma feche.
- **Ícones semânticos:** substituição completa do antigo `view-private-symbolic` por `pomodoro.svg`, `focus-target.svg` e `notifications-disabled-symbolic`.
- **Persistência e histórico (Fase 1 do plano de evolução do Pomodoro):** `code/pomodoro.py` guarda dados em `~/.local/share/cambrith-wallpaper/pomodoro/` (não em `~/.cache`, que pode ser limpo): `estado.json` (timer em andamento, gravação atômica 0600) e `historico.jsonl` (um foco por linha: `id`, `start`, `end`, `minutes`, `kind` = completo/parcial/manual/importado). Comandos: `estado --ler|--gravar <json>`, `registrar <json>`, `resumo [--semana-inicia seg|dom] [--sem-parciais]` (hoje, semana, mês, total, dias de uso, streak, média). `POMODORO_DIR` troca a pasta (testes).
- **Fase 2 (etapas, avisos, sons):** cor por etapa (`pomoColor*` em `DesktopLayer`, chaves `PomodoroColorFocus/Short/Long`, uma `ColorAnimation` de 400 ms); abas Foco/Curta/Longa no cartão (`pomoSelectPhase`, pede segundo clique se há tempo corrido); "Termina às HH:MM" (`PomodoroShowEnd`); notificação do Plasma via D-Bus em `pomodoro.py notificar` (botões Iniciar/Pular, espera ≤300 s pelo clique e devolve o id no JSON; `PomodoroNotify`); lembrete a cada/nos últimos N min (`PomodoroReminderMode/Min`); alarme de fim repetido 1–3× (`PomodoroSoundRepeat`, `pomoSoundCancel` no audio.js); timbres digital/madeira/pássaro; sons de foco `PomodoroNoiseType` = ruido | grave (`ruido-grave.opus`, `tools/gerar_ruido.py --perfil grave`) | tique-lento | tique-rapido (sintetizados).
- **Tarefas:** `tarefas.json` (tarefas, modelos, atual) via `pomodoro.py tarefas --ler|--acao <json>` (add, edit, delete, toggle, move, select, count, clear_done, clear_all, zero_counts, save/load/delete_template). O papel de parede não recebe teclado, então texto (criar/editar) fica em Ajustes > Pomodoro > Tarefas; o cartão "tasks" (`PomoTasksPanel.qml`) só seleciona, conclui, reordena e apaga. Cada foco registra `tarefa`/`projeto` e soma 1 pomodoro à atual (`PomodoroTaskAutoCheck/CheckBottom/AutoNext`).
- **Estatísticas:** cartão "stats" (`PomoStatsPanel.qml`): hoje/semana/sequência/total, barras 7/30 dias, projetos, histórico em blocos (`listar`, intervalo ≤ 20 min), ajuste de minutos, apagar (com `.bak`), lançamento manual, `exportar` (CSV em ~/Documentos) e `importar-pomofocus <json|csv>` (idempotente, id `pf-AAAAMMDDHHMM-min`).
- **Teste do D-Bus:** `tests/fake_notifd.py` sobe um servidor de notificações num `dbus-daemon` privado.
  - **QML (`DesktopLayer.qml`):** `pomoPersist()` grava com debounce de 300 ms só em mudança de estado (nunca no tick de 250 ms) e só depois de `pomoLoaded`. No `Component.onCompleted`, `pomoRestore()` lê o estado: timer correndo e ainda no futuro continua sem som (e religa o Modo Foco se estava ativo há menos de 12 h); vencido enquanto o desktop estava fora conclui em silêncio, registra o foco e mostra aviso; parado volta parado. `pomoCompleted` agora é **focos concluídos hoje** (zera à meia-noite por `pomoRollDay()`); `pomoCycleIndex` é a posição no ciclo e decide a pausa longa com `pomoLongEvery` (chave `PomodoroLongEvery`, 2–8, padrão 4; os pontinhos do cartão seguem esse valor).
  - **Histórico:** `pomoFinishPhase` grava foco `completo`; pular, zerar ou trocar o ritmo com 5 min ou mais de foco corrido grava `parcial` (`pomoRecordPartial`). O `id` é `"f"+início`, então o mesmo foco nunca duplica. Preview (`isPreview`) não grava nada. Preset novo **50/5** (pausa longa 10).

### 4.6. Ruído Branco Durante o Foco
- **Interface minimalista (pedido do dono):** só um ícone (`white-noise.svg`) no cabeçalho do cartão Pomodoro, à esquerda de Ajustes. Clique liga/desliga. Com ele ligado, passar o mouse abre um mini-volume (96 px) que cresce **para a esquerda por cima do selo DND** (o slot no `RowLayout` é fixo em 28 px, então nada é empurrado para fora do cartão); roda do mouse e setas ←/→ ajustam de 5 em 5. O cartão **não** ganhou altura. Não volte a colocar uma faixa larga com botão + barra (foi rejeitada como poluída). Também em Ajustes → Pomodoro e Foco → grupo **"Som de fundo"**.
- **Chaves KConfig:** `PomodoroWhiteNoise` (Bool, padrão `false`) e `PomodoroNoiseVolume` (Int `5..100`, padrão `40`).
- **Quando soa:** `DesktopLayer.pomoNoiseActive = PomodoroWhiteNoise && pomoRunning && pomoPhase === "focus" && !isPreview`, enviado em `sendSettings()` como `noiseActive`/`noiseVolume`. As funções do Pomodoro já chamam `sendSettings()`: entra com fade de 2,5 s, sai com 1,2 s, silencia em pausas/intervalos. Estado declarativo; não adicione chamadas imperativas.
- **O som (sintetizado, não gravado):** `tools/gerar_ruido.py` (numpy + ffmpeg, semente fixa) gera 4 min estéreo 48 kHz por IFFT circular, então o loop é matematicamente perfeito. Espectro por oitava: plano abaixo de 200 Hz com passa-altas em 35 Hz; **−6 dB/oitava de 200 Hz a 10 kHz** (entre a curva de mascaramento de fala de escritório, −5, e a preferida em laboratório, −7); queda extra acima de 10 kHz. Resultado: estacionário (desvio de 0,38 dB/s), sem tons, L/R descorrelacionados, −20 LUFS, pico −5 dBFS, Opus 112 kbps (~3 MB). Tecnicamente é um ruído "marrom-rosado", não branco puro: branco puro é áspero/chiado e cansa; o nome "Ruído branco" fica na UI por ser o termo que o dono usa.
- **Por que trocou o MP3 baixado** (`themediaguy-soft-soothing-deep-white-noise-378857.mp3`): análise espectral mostrou −11,6 dB/oitava de densidade (mais escuro que ruído marrom), muita energia de subgrave 30–60 Hz (pressão/ronco em fones, some em alto-falantes de notebook) e a faixa da fala (1–4 kHz) 4–7 dB mais fraca que o ideal, ou seja, mascara mal conversas. Era bom em estabilidade e sem tons, mas tinha só 5 min e precisava de emenda artificial. Para regerar/ajustar: `python3 tools/gerar_ruido.py`.
- **Volume de referência:** pesquisas de mascaramento sugerem ~40–48 dBA no ouvido (≈45 dB foi o melhor nível num estudo com 40 adultos; acima de ~48 dBA aumentam queixas). O padrão 40% foi pensado para ficar nessa faixa com volume de sistema comum; acima disso cansa sem ganho.
- **Motor em `audio.js` (`noise*`):** dois elementos `Audio` se revezam com curva seno/cosseno 4 s antes do fim (não use `el.loop = true`: o Chromium pode deixar micro-silêncio). Saída por ganho próprio (`noise.out`) direto em `ctx.destination`, **fora** do master/EQ/analisador (não altera volume da música, visualizador nem luz reativa). Volume com curva perceptiva `v^1.6`. `NOISE_SRC = "../../assets/sons/ruido-branco.opus"` (relativo a `ui/audio/audio.html`; CSP `media-src file:` já permite).

---

## 5. Checklist Obrigatório Antes de Finalizar Qualquer Alteração

Execute **nesta ordem** dentro de `/home/cambrith/Projetos/wallpaper-interativo`:

```bash
# 1. Sintaxe Python
python3 -I -m py_compile package/contents/code/*.py tools/*.py

# 2. Lint QML estrito (deve sair 0 erros; zero avisos novos em linhas alteradas)
/usr/lib64/qt6/bin/qmllint --unqualified disable package/contents/ui/*.qml

# 3. Suíte de testes unitários e Node (audio.js)
python3 -m unittest tests/test_wallpaper.py

# 4. Prévia visual offscreen (sem mexer na tela do usuário)
mkdir -p /tmp/wp-previa
QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl QT_QPA_PLATFORM=offscreen \
  /usr/bin/qml6 tools/preview.qml -- /tmp/wp-previa
```

Inspecione os PNGs gerados em `/tmp/wp-previa/` (ex.: `1-normal.png`, `1c-pomodoro.png`, `1i-letras.png`, `3-painel-foco.png`, etc.). Só depois de validar visualmente:

```bash
# 5. Instalar no Plasma (avisar o usuário que a tela pisca ~6s) e checar logs reais
./aplicar.sh && sleep 3
journalctl --user -u plasma-plasmashell --since "20 seconds ago" --no-pager | \
  grep -iE "wallpaper-interativo|PlayerWidget|SettingsPanel|DesktopLayer|Binding loop|error|qml:"

# 6. Versionar e enviar ao GitHub
git status -sb
git add -A && git commit -m "feat/fix: descrição clara em pt-BR" && git push origin main
```

---

## 6. Histórico Recente e Limitações Conhecidas

### Commits recentes em `main`
- *(este commit)*: Ruído de foco sintetizado (`tools/gerar_ruido.py`, −6 dB/oitava, loop perfeito) e controle minimalista: só um ícone no cabeçalho com mini-volume ao passar o mouse.
- `f4e73e0`: Ruído branco opcional durante o foco do Pomodoro (motor em `audio.js`, chaves `PomodoroWhiteNoise`/`PomodoroNoiseVolume`, grupo "Som de fundo" nos Ajustes).
- `44d3cc9`: Coração vermelho preenchido nos favoritos (`heart-filled.svg`/`heart-outline.svg`), toggle sem reescrever áudio (`favorites.json`) e preservação de `LUFS`.
- `a71bcc6`: Precisão de sincronia palavra a palavra (LRCLIB `lyricsfile` + `_words_are_sane`, relógio `audio.js` `200ms`/`latency`, auto-offset via `ffmpeg silencedetect`, ataque vocal imediato e barra `± Sinc`).
- `1983c25`: Refatoração do Pomodoro (tema vermelho, frases contextuais, sons start/end, D-Bus DND em `foco.py`, painel em 3 categorias / 8 seções e visão dedicada de letras).
- `fdf8364`: Separação do `README.md` e `docs/HANDOFF.md`.

### Limitações conhecidas
- **Campos de texto na área de trabalho sob Wayland:** em algumas composições, digitar em caixas de texto dentro do wallpaper em Wayland exige verificação na sessão real (alternativa funcional para playlists/tags existe via pastas e `organizar.py`).
- **Testes auditivos reais:** fades, chimes Web Audio, ruído branco (volume/emenda), normalização `-14 LUFS` e sincronia subjetiva fina podem ser validados auditivamente apenas pelo dono (agentes validam via prévia offscreen, `tests/test_wallpaper.py`, inspeção de espectrograma/RMS e `audio.js` em Node VM).
- **Backup & tamanho do repo:** `videos/` e `backup/` ficam no repositório (~13 MB); nunca exponha segredos nem dados sensíveis ao editar arquivos públicos.
