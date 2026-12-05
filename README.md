# Papel de Parede Interativo (`cambrith.wallpaper.interativo`)

Plugin de papel de parede vivo para **KDE Plasma 6** que combina um vídeo em loop acelerado por hardware (VAAPI) com widgets interativos direto na área de trabalho: **relógio com clima e previsão de chuva**, **player de música completo**, **cartão de desempenho do hardware**, **estúdio pixel-art dos agentes de IA** e **painel de ajustes embutido**.

> Este arquivo serve tanto como **guia completo para humanos** quanto como **relatório técnico / documento de handoff para agentes de IA** continuarem evoluindo o projeto sem perder contexto.

![Área de trabalho completa com relógio/clima, player, desempenho e estúdio pixel-art de agentes de IA](previa/desktop-atual.png)

---

## Sumário

1. [Para Humanos — O que o plugin faz](#para-humanos--o-que-o-plugin-faz)
2. [Instalação, Uso e Scripts](#instalação-uso-e-scripts)
3. [Para Agentes de IA — Relatório Técnico e Handoff](#para-agentes-de-ia--relatório-técnico-e-handoff)
4. [Licença](#licença)

---

## Para Humanos — O que o plugin faz

### 1. Fundo em Vídeo, Atmosfera e Pausa Inteligente
- **Decodificação VAAPI:** toca vídeo em loop (`1080p`, 24 fps) com pausas automáticas quando você abre uma janela maximizada/em tela cheia (`WindowWatcher.qml`) ou quando a área de trabalho fica oculta. Pausado, o consumo cai para **0% de CPU e GPU**.
- **Modos de vídeo:** vídeo único, troca automática por período do dia (manhã, tarde, noite) ou vídeo vinculado por playlist de música.
- **Efeitos em GPU (`Effects.qml`):** brilho, saturação, desfoque (`MultiEffect`, só ligado quando diferente de zero), vinheta, tonalidade por hora do dia, chuva em partículas e grão cinematográfico.
- **Luz reativa à música:** reage aos graves do áudio em tempo real (modo mesa/teclado ou ambiente).

### 2. Relógio, Clima e Previsão de Chuva (`Open-Meteo ECMWF`)
- **Na tela (antes de clicar):** relógio limpo com data em português e uma pílula clicável discreta exibindo **ícone + temperatura + condição atual** (ex.: `17°C · Chuva` ou `23°C · Parcialmente nublado`). Quando há chuva ativa ou risco próximo, destaca em azul (`· Agora` ou `· Chuva às 17h (70%)`).
- **Cartão detalhado (ao clicar na pílula):**
  - **Sem chaves de API:** usa **Open-Meteo (ECMWF)** com cache local de 20 minutos (`~/.cache/cambrith-wallpaper/clima.json`), prioridade para cidades brasileiras e fallback offline.
  - **Cabeçalho:** temperatura atual, mínima (`↓` azul) e máxima (`↑` vermelho-coral) de hoje, condição, cidade e nascer/pôr do sol.
  - **Faixa de chuva:** status (`CHOVENDO AGORA`, `TEMPESTADE AGORA`, `ALERTA DE CHUVA` ou `TEMPO FIRME`), acumulado do dia (`Hoje: X mm`) e intensidade/horário de pico.
  - **Métricas rápidas:** Sensação térmica, Umidade, Vento e Índice UV.
  - **Previsão:** próximas horas (5 blocos espaçados) e próximos 3 dias com mín/máx coloridas.

![Cartão detalhado de clima aberto com alerta de chuva, métricas e próximos dias](previa/clima-detalhes.png)

### 3. Player de Música e Biblioteca Local
- **Motor Web Audio (`audio/`):** dois decks com transição contínua, **crossfade** configurável (0/3/6/10 s), pausa suave, **normalização de volume (-14 LUFS via EBU R128)**, **equalizador gráfico de 5 bandas** com presets e **visualizador de espectro** ao vivo.
- **Controles:** capa embutida (ou `.capas/`) com extração automática de cor de destaque, fila de reprodução (`queue`), **favoritos** com filtro na biblioteca, **Pomodoro** integrado ao cartão e ao relógio, **timer de sono** (fade de 12 s), **letras sincronizadas `.lrc`** com ajuste de atraso/avanço em milissegundos salvo na faixa e controle externo via **MPRIS2 D-Bus**.
- **Organizador em lote (`organizar.py`):** busca metadados e capas oficiais no MusicBrainz / Cover Art Archive (protegendo edições manuais com `WP_MANUAL`), organiza pastas por artista/álbum e converte faixas pesadas (ex.: FLAC/WAV) para **Opus 192 kbps** preservando capas, tags e letras.

### 4. Cartão de Desempenho (`StatsWidget.qml` + `sistema.py`)
- Monitora localmente via `/proc` e `/sys` (sem chamadas externas): **CPU** (% + GHz + °C), **GPU** (% + MHz), **Memória RAM** (GB usados/totais), **Swap/ZRAM**, **Disco** (GB livres + °C), **tempo ligado** e **bateria**.
- Clicar no cabeçalho/ícone do cartão abre diretamente o **Monitor do Sistema** do KDE (`plasma-systemmonitor`).

### 5. Estúdio Pixel-Art dos Agentes de IA (`AgentsWidget.qml` + `agentes.py`)
- **Cenário retrô 16-bit (`smooth: false`):** sprites em pixel-art criados sob medida para **Claude (Clawd)**, **Antigravity**, **Nod**, **Minerva Dev**, **Minerva**, **Codex**, **Gemini CLI** e outros CLIs ativos.
- **Somente quem está em uso agora:** lê `/proc`, delta de CPU e a cauda (*tail*) dos logs de sessão locais a cada 3 s, **ignorando daemons parados em segundo plano** e evitando duplicatas.
- **Animações por estado:**
  - **Trabalhando (`edit`, `read`, `run`, `think`):** mascote na mesa digitando com brilho colorido no monitor conforme a ferramenta ativa + mini-ajudante quando há subagentes em paralelo.
  - **Aguardando você (`wait`):** balãozinho `!` pulsando em âmbar para evitar sessões travadas esperando permissão.
  - **Ocioso (`idle`):** mascote caminhando suavemente pelo estúdio até o cantinho do café.
  - Clicar em um agente expande tempo ativo, estado detalhado e contagem de subagentes.

### 6. Controles no Canto, Modo Organizar e Modo Foco
- **Canto inferior direito (`CornerControls.qml`):** 4 botões rápidos ao passar o mouse (**Modo Foco**, **Ajustes**, **Música**, **Vídeo**).
- **Modo Organizar:** segure qualquer widget por ~170 ms (ou ative "Organizar") para arrastar livremente com efeito mola, inclinação sutil e linhas-guia com ímã; todas as posições são salvas como fração da tela (`0..1`).
- **Painel de Ajustes (`SettingsPanel.qml`):** 7 seções (*Fundo*, *Atmosfera*, *Relógio*, *Player*, *Biblioteca*, *Desempenho*, *Aparência*); fecha automaticamente ao clicar fora.

---

## Instalação, Uso e Scripts

### Requisitos
- **KDE Plasma 6** (testado em Plasma 6.8.4 / Wayland, Qt 6.11.3)
- `python3` (apenas biblioteca padrão para execução dos scripts do plugin), `ffmpeg`/`ffprobe` (capas/normalização/Opus), `qt6-webengine` (player Web Audio), `kpackagetool6`

### Comandos na raiz do projeto

| Script / Arquivo | Função |
|---|---|
| `./aplicar.sh` | Instala/atualiza o pacote em `~/.local/share/plasma/wallpapers/cambrith.wallpaper.interativo/` e reinicia `plasma-plasmashell` (~6 s). |
| `./voltar.sh` | Restaura o papel de parede anterior (`Smart Video`) preservando as configurações antigas. |
| `./devolver-relogio-painel.sh` | Reinstaura o applet de relógio no painel superior do Plasma, caso desejado. |
| `./medir.sh [s]` | Mede uso de CPU, GPU e VRAM do `plasmashell` e do WebEngine. |
| `backup/` | Cópias de segurança do `plasma-org.kde.plasma.desktop-appletsrc` antes das alterações. |
| `video/` | Auditoria e correção de cintilação/loop do vídeo original gerado por IA (`corrigir_video.py`, `auditar.py`, `emenda.py`). |

Para usar em outra máquina com Plasma 6: copie o vídeo desejado para `~/Vídeos`, execute `./aplicar.sh` e configure o caminho do vídeo e a pasta de músicas no próprio painel de ajustes da área de trabalho.

---

## Para Agentes de IA — Relatório Técnico e Handoff

Esta seção concentra todo o contexto necessário para que qualquer agente de IA entenda o sistema rapidamente, respeite as decisões arquiteturais e consiga validar mudanças com segurança.

### 1. Regras e Restrições do Dono (`cambrith`)
- **Idioma:** toda interface, logs voltados ao usuário e comunicação devem estar em **português do Brasil (pt-BR)**.
- **Zero chaves de API / zero contas na nuvem:** funcionalidades de rede (como Open-Meteo e MusicBrainz/LRCLIB opcional) **nunca** devem exigir cadastro, API key ou serviço pago.
- **Execução local e discreta:** scripts locais usam apenas stdlib Python. **Nunca** interrompa janelas ativas do usuário durante o desenvolvimento; valide a UI em renderização *offscreen* antes de rodar `./aplicar.sh`.
- **Qualidade visual:** o dono avalia visualmente cada mudança. Preserve a coesão do tema vidro escuro (`accent` único + neutros, sem excesso de caixas, sem ícones repetidos e sem sobreposição entre widgets).

### 2. Ambiente de Referência
- **SO / Desktop:** Gentoo Linux, KDE Plasma 6 (Wayland), Qt 6, GPU Intel UHD 620 (VAAPI iHD).
- **Tela principal:** `1920×1080` com barra superior (`38 px`) e dock inferior (`60 px`).
- **Áreas seguras em `DesktopLayer.qml`:** `safeTop: 54`, `safeBottom: 84`, `safeSide: 40`. Todos os widgets e popovers respeitam esses limites.

### 3. Mapa Completo da Arquitetura

```text
wallpaper-interativo/
├── aplicar.sh / voltar.sh / medir.sh / devolver-relogio-painel.sh
├── docs/
│   ├── HANDOFF.md                       # Notas históricas da criação inicial
│   └── pesquisa-player.md               # Pesquisa que guiou as funções do player
├── package/                             # Pacote KPackage (Plasma/Wallpaper)
│   ├── metadata.json                    # Id: cambrith.wallpaper.interativo
│   ├── contents/config/main.xml         # 83 chaves de configuração persistidas no KConfig
│   ├── contents/assets/agents/          # 42 sprites PNG pixel-art (studio_bg, helper, 8 mascotes × 5 poses)
│   ├── contents/images/                 # Texturas GPU (vinheta, grão, gota, sombra)
│   ├── contents/code/
│   │   ├── agentes.py                   # Detector local /proc + CPU delta + tail JSONL dos agentes de IA
│   │   ├── sistema.py                   # Telemetria de sistema + previsão Open-Meteo ECMWF (cache v4) + monitor KDE
│   │   ├── organizar.py                 # Biblioteca, favoritos, playlists, offset de letra, Opus, MusicBrainz
│   │   ├── mpris.py                     # Daemon HTTP local (127.0.0.1 + token) conectado ao MPRIS2 D-Bus
│   │   ├── capa.sh / capa_ajusta.py     # Extração/recorte de capa de álbum + cor dominante (cache em ~/.cache)
│   │   └── letra.py                     # Parser .lrc local, tag embutida e busca LRCLIB opcional
│   └── contents/ui/
│       ├── main.qml                     # WallpaperItem (MediaPlayer VAAPI + Effects + janela WindowWatcher)
│       ├── Effects.qml                  # MultiEffect + vinheta + matiz por hora + chuva + grão + reativo ao grave
│       ├── WindowWatcher.qml            # TaskManager watcher para pausa com janela maximizada
│       ├── DesktopLayer.qml             # Controlador central injetado sobre os ícones da área de trabalho
│       ├── Movable.qml                  # Arrasto com mola, inclinação, ímã de alinhamento e linhas-guia
│       ├── ClockWidget.qml              # Relógio + pílula clicável de clima/chuva (ou Pomodoro em modo foco)
│       ├── WeatherPopover.qml           # Popover detalhado de clima com prevenção de colisão (`avoidItem`)
│       ├── PlayerWidget.qml             # Player completo (capa/vinil, visualizador, fila, Pomodoro, sono)
│       ├── StatsWidget.qml              # Cartão Desempenho (CPU, GPU, RAM, Swap/ZRAM, Disco, Bateria)
│       ├── AgentsWidget.qml             # Palco Pixel-Art 2× (360×136 / 380 px) + lista expansível de agentes ativos
│       ├── CornerControls.qml           # Controles flutuantes do canto inferior direito + faixa do modo Organizar
│       ├── SettingsPanel.qml            # Painel lateral de ajustes (7 seções) + editor de faixa
│       ├── config.qml                   # Tela mínima nativa do Plasma (redireciona uso para o painel na tela)
│       └── audio/audio.html + audio.js  # WebEngineView com Web Audio API (2 decks, EQ 5 bandas, analisador FFT)
├── tools/
│   ├── gen_sprites.py                   # Gera os 42 PNGs em package/contents/assets/agents/ (stdlib pura)
│   ├── gerar_texturas.py                # Gera texturas de vinheta, grão e gota em contents/images/
│   ├── preview.qml                      # Harness de renderização offscreen (gera screenshots sem mexer no desktop)
│   ├── quadro.jpg                       # Frame de referência para prévia offscreen
│   └── visualizador-teste.html          # Teste isolado de audio.js no navegador
├── tests/
│   └── test_wallpaper.py                # Suíte unittest (organizar, sistema/clima v4, agentes, MPRIS2 D-Bus)
└── video/ + videos/                     # Pipeline de estabilização por mediana temporal do vídeo em loop
```

### 4. Decisões Técnicas Críticas e Armadilhas Conhecidas

1. **Injeção de Mouse no Plasma 6:** o Plasma não entrega eventos de mouse ao `WallpaperItem`. Por isso `main.qml` instancia `DesktopLayer` como filho de `main.Window.window.contentItem` com `z: 100000`.
   - **Proibido:** nunca declare `property ... layer` dentro de `WallpaperItem` (`Item.layer` é `FINAL` no Qt6). A propriedade se chama `widgets` em `main.qml` e `host` nos widgets filhos.
2. **Cache de QML do `plasmashell`:** editar os arquivos em `package/` ou rodar apenas `kpackagetool6 -u` não recarrega o QML em execução. É obrigatório reiniciar o `plasma-plasmashell` (automatizado em `./aplicar.sh`).
3. **Execução de scripts Python (`DataSource`):** `DesktopLayer.runScript(scriptPath, args, cb)` invoca `python3 -I <script> ...` via `Plasma5Support.DataSource` (`executable`) e faz `JSON.parse` da **última linha** de `stdout`. Todo script CLI chamado pelo QML deve imprimir um único JSON válido nessa linha.
4. **Ponte WebEngine (`audio/`):** a `WebEngineView` tem CSP estrita sem acesso à rede externa (`file://` apenas). Envia estado para o QML a cada ~1 s via `document.title` (`onTitleChanged`) e recebe comandos via `runJavaScript("wp....")`.
5. **Ponte MPRIS2 (`mpris.py`):** roda como daemon local em `127.0.0.1:<porta>` com token aleatório (`secrets.token_hex(32)` passado no cabeçalho `X-Token`) e expõe o player no D-Bus da sessão (`org.mpris.MediaPlayer2.*`). Não há senhas nem tokens fixos em disco.
6. **Caches locais em `~/.cache/cambrith-wallpaper/`:**
   - `clima.json` (**versão atual `v: 4`**): altere o número de versão em `sistema.py` sempre que mudar o schema do retorno de `cmd_clima`, garantindo invalidação automática do cache antigo.
   - `cpu.json` e `agentes_cpu.json`: guardam ticks anteriores de `/proc` para cálculo de delta de CPU entre chamadas.
   - `tags.json` e `capas/`: cache de tags ID3/Vorbis, LUFS e miniaturas recortadas.
7. **Regras estritas de QML / Qt 6.11 (`qmllint`):**
   - Sempre use **`font.pixelSize` inteiro** (Qt6 rejeita floats como `10.5` em tempo de carregamento).
   - Dentro de `RowLayout`, `ColumnLayout` e `GridLayout`, use **`Layout.preferredWidth` / `Layout.preferredHeight`** em vez de `width` / `height` diretos para manter zero avisos `[Quick.layout-positioning]`.
   - Sprites em pixel-art devem usar `smooth: false` e escalas inteiras (ex.: cenário `180×68` exibido a `2×` em altura `136`, mascotes `16×16` em `32×32`, ajudante `10×10` em `20×20`).
   - Em `SettingsPanel.qml`, os blocos são geridos dentro de um `ColumnLayout`/`Repeater` — ao editar via patch de texto, atenção redobrada porque vários grupos compartilham títulos como `"Posição na tela"`.
8. **Detector de agentes (`agentes.py`):**
   - Ignora wrappers e helpers (`--type=renderer`, `--type=gpu-process`, `disclaimer`, `language_server`, `cowork-linux-helper`, `computer-use-linux mcp` — nunca filtre `"computer-use-linux"` puro porque `--add-dir=.../computer-use-linux` aparece na linha de comando legítima do Claude).
   - Ignora daemons ociosos em segundo plano (`fcc-server`, `jarvis serve`, `open_webui`, `dsh web --no-open`), consolidando `claude-desktop` + subprocesso `claude` em uma única entrada e priorizando a tríade (`Claude` → `Antigravity` → `Nod` → `Minerva Dev` → `Minerva` → `Codex` → `Gemini CLI`).

### 5. Fluxo Obrigatório de Verificação (antes de rodar `./aplicar.sh`)

Sempre execute toda a bateria abaixo após editar código:

```bash
# 1. Regenerar sprites se tools/gen_sprites.py foi alterado
python3 -I tools/gen_sprites.py

# 2. Validar sintaxe Python
python3 -I -m py_compile package/contents/code/*.py tools/*.py

# 3. Validar QML (deve ter 0 avisos nos arquivos criados/editados)
/usr/lib64/qt6/bin/qmllint --unqualified disable package/contents/ui/*.qml

# 4. Rodar suíte de testes unitários e integração MPRIS2 D-Bus
python3 -I tests/test_wallpaper.py

# 5. Validar coleta real de agentes na máquina
python3 -I package/contents/code/agentes.py

# 6. Renderizar prévias visuais offscreen (não interrompe o Plasma do usuário)
mkdir -p /tmp/previa-wallpaper
QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=kde \
  /usr/lib64/qt6/bin/qml tools/preview.qml -- /tmp/previa-wallpaper
```

> Nota: na prévia offscreen, `fakeWallpaper.configuration` é um objeto JS simples e não um `KConfigPropertyMap`, portanto o aviso de runtime do QML sobre `Connections { target: layer.wallpaper.configuration }` (`onValueChanged`) é esperado apenas no harness `preview.qml`.

Inspecione as imagens geradas (`1-normal.png`, `1f-clima-detalhes.png`, `3-painel-*.png`) antes de aplicar com `./aplicar.sh`.

---

## Licença

Distribuído sob a licença **MIT**. Veja o arquivo [LICENSE](LICENSE) para mais detalhes.
