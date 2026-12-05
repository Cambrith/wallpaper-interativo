# Handoff: Papel de parede interativo (KDE Plasma 6)

> **Nota (atualizado):** para a visão completa e atualizada de toda a arquitetura (incluindo Clima/Chuva, Cartão de Desempenho, Estúdio Pixel-Art dos Agentes de IA e fluxo de testes), leia primeiro o [`README.md`](../README.md). Este arquivo preserva o histórico detalhado da fase inicial do player e correção de vídeo.

Relatório técnico inicial escrito em 04/12/2026.
Dono do projeto: `cambrith` (fala português do Brasil; quer o resultado **limpo, profissional e bonito**, e valida tudo olhando a tela).

- **Repositório (público):** https://github.com/Cambrith/wallpaper-interativo, branch `main`.
- **Pasta local:** `/home/cambrith/Projetos/wallpaper-interativo`.
- **Estado:** funcionando e instalado no computador do dono.

---

## 1. O que é

Um plugin de **papel de parede do Plasma 6** (`cambrith.wallpaper.interativo`, tipo `Plasma/Wallpaper`) que:

1. toca um **vídeo em loop** de fundo (um personagem de anime num quarto escuro, gerado por IA, 1080p, 24 fps);
2. desenha por cima uma **camada de widgets**: relógio, **player de música**, cantinho de controles e painel de ajustes;
3. tudo é configurável pela própria tela, sem abrir janelas de configuração do Plasma.

Substituiu o papel de parede anterior (`luisbocanegra.smart.video.wallpaper.reborn`, "Smart Video"). Voltar ao antigo: `./voltar.sh`.

## 2. Ambiente (importante)

| Item | Valor |
|---|---|
| SO | Gentoo, kernel 7.3 (cachyos-dist), KDE **Plasma 6.8.4 em Wayland**, Qt **6.11.3** |
| GPU | Intel UHD 620 (VAAPI iHD). Monitor HDMI 1920x1080 é a tela 0; o eDP do notebook está desligado |
| Painéis | topo 38 px, dock embaixo 60 px (por isso os widgets respeitam `safeTop 54`, `safeBottom 84`, `safeSide 40`) |
| Idioma | Textos de interface todos em pt-BR |
| Plasma | Contêiner 1 = tela 0 (usa nosso plugin). Existe também um contêiner `56` na tela 1 com `org.kde.image` |

O `~/.claude/CLAUDE.md` do dono tem regras que valem para agentes: ler código de terceiros antes de instalar, preferir execução local, nunca pedir chaves de API, nada na nuvem sem aprovação, não perturbar as janelas dele (ele usa o PC enquanto trabalhamos), um só cursor (modo padrão de computer-use), e **sempre** rodar `/usr/local/bin/sudo-temp verify` antes de usar sudo.

## 3. Arquitetura

Estrutura de `package/` (o que o `kpackagetool6` instala):

```
package/
  metadata.json                 id cambrith.wallpaper.interativo, KPackageStructure Plasma/Wallpaper
  contents/config/main.xml      53 chaves de configuração (ver seção 6)
  contents/ui/
    main.qml                    WallpaperItem: vídeo, efeitos, pausa inteligente, injeta a camada de widgets
    Effects.qml                 vinheta, cor por hora do dia, chuva (partículas), grão
    WindowWatcher.qml           detecta janela maximizada/tela cheia (TaskManager) para pausar o vídeo
    DesktopLayer.qml            cérebro da camada: biblioteca de músicas, playlists, estado do player, timer de sono...
    Movable.qml                 base de arrasto dos widgets (segurar, levantar, inclinar, ímã, salvar posição)
    ClockWidget.qml             relógio
    PlayerWidget.qml            player de música (a parte mais trabalhada)
    CornerControls.qml          canto inferior direito: 3 botões ao passar o mouse + painel + faixa do modo "Organizar"
    SettingsPanel.qml           painel de ajustes (6 seções) + editor de faixa
    config.qml                  tela de configuração padrão do Plasma (só um aviso + campos de vídeo e pasta)
    audio/audio.html + audio.js motor de áudio (página web) + visualizador
  contents/code/                ferramentas locais chamadas pelo QML
    organizar.py                biblioteca: listar, organizar, editar, criar playlist, medir volume, letras online
    capa.sh, capa_ajusta.py     lê capa/cor/letra de uma faixa (com cache em ~/.cache)
    letra.py                    lê .lrc local ou letra embutida
  contents/images/              texturas (vinheta, grão, gota, sombra) geradas por tools/gerar_texturas.py
```

### Decisões técnicas que não são óbvias (leia antes de mexer)

1. **O Plasma não entrega mouse ao papel de parede.** Por isso `main.qml` cria a camada de widgets (`DesktopLayer`) como filha de `main.Window.window.contentItem` com `z: 100000`. Não renomeie essa propriedade para `layer` (conflita com `Item.layer`, que é FINAL); no wallpaper ela se chama `widgets`, e nos widgets o `host`.
2. **Cache de QML:** atualizar o pacote não basta; é preciso `systemctl --user restart plasma-plasmashell`. O `./aplicar.sh` já faz isso (leva ~6 s e pisca a área de trabalho).
3. **Vídeo:** `QtMultimedia` (`MediaPlayer` + `VideoOutput`) com decodificação por hardware. `MultiEffect` (brilho/saturação/desfoque) só é ligado quando algum valor sai de zero. O vídeo pausa quando: o usuário pausa; há janela maximizada/tela cheia cobrindo (`PauseWhenMaximized`); ou o desktop está oculto. Pausado = 0% de CPU/GPU.
4. **Áudio fica numa mini `WebEngineView` transparente** (`audio.html`), porque dá o Web Audio API (analisador, ganhos, dois decks). Comunicação:
   - página → QML: publica um JSON no `document.title` (a cada 1 s tocando); o QML lê em `onTitleChanged`;
   - QML → página: `runJavaScript("wp.command(...)")`, `wp.setSettings`, `wp.setPlaylist`.
   A página tem CSP restrita e só navega para `file://`.
5. **Ferramentas em Python via `Plasma5Support.DataSource` (engine `executable`).** `DesktopLayer.runTool([...], callback)` monta `python3 -I organizar.py <subcomando> ...`, executa e devolve o JSON da última linha. Há 3 `DataSource`: `metaExec` (capa/tags/letra da faixa atual), `organizeExec` (varredura MusicBrainz) e `toolExec` (genérico).
6. **Configuração:** `configuration[key] = v` + `writeConfig()` com debounce de 800 ms (`setConfig` em `main.qml`). Valores novos precisam existir em `main.xml`.
7. **Playlists = subpastas** de `MusicFolder` (um nível; pastas ocultas como `.originais`, `.capas`, `.letras` são ignoradas). A varredura roda `organizar.py listar` e é disparada por `FolderListModel` (raiz + um por subpasta via `Instantiator`) com debounce de 500 ms.
8. **Cache de tags/volume** em `~/.cache/cambrith-wallpaper/tags.json` (chave: caminho; invalida por mtime+tamanho; versão `v:2`); capas reduzidas em `~/.cache/cambrith-wallpaper/capas/<md5-da-url>.jpg(+.cor)`.
9. **Prévia sem tocar na área de trabalho do dono:** `tools/preview.qml` renderiza os widgets fora da tela e salva PNGs. Comando:
   `QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=kde /usr/lib64/qt6/bin/qml tools/preview.qml -- <pasta de saída>`
   (sem `QT_QUICK_BACKEND=rhi` os efeitos de GPU, como cantos arredondados da capa, não aparecem). A prévia simula a música tocando; o som real não é testado ali.
10. **Visualizador sem som:** `tools/visualizador-teste.html` roda o `audio.js` num navegador com volume 0 (as barras leem o sinal antes do volume). Sirva a pasta com `python3 -m http.server` e abra com `?musica=arquivo`.

## 4. O que existe hoje (funcionalidades)

### Fundo
- Vídeo em loop (`videos/final-respirando_v2.mp4`, 9,5 s, 1080p) com velocidade, brilho, saturação, desfoque.
- Efeitos: vinheta, cor por hora do dia, chuva (partículas), grão de filme.
- Pausa automática quando algo cobre a área de trabalho. Medições (UHD 620): tocando ~5-6% de CPU, 10-14% de GPU, ~185-285 MB de memória gráfica; pausado 0%. A RAM fica ~90 MB acima do papel antigo por causa da página do player.

### Cantinho de controles (canto inferior direito)
Ao passar o mouse sobem 3 botões: **ajustes**, **música** (tocar/pausar) e **animação** (pausar/retomar o vídeo). O botão direito no desktop também tem essas ações.

### Relógio
Hora (12/24 h, segundos), saudação, data (completa/curta/com ano; dia da semana com inicial maiúscula, minúscula ou caixa alta), posição por grade 3x3 ou livre (arrastável), tamanho, espessura, cor (branco ou cor de destaque), sombra, opacidade.

### Player de música (o mais completo)
- **Capa oficial** do álbum (embutida no arquivo, recortada sem bordas brancas de scan), título/artista/álbum/ano lidos das tags; sem música tocando mostra um **disco de vinil** e a mensagem "O que vamos ouvir?".
- **Visualizador de áudio** de barras finas (log 40 Hz a 10 kHz, RMS + pico, ataque rápido e soltura por faixa, ganho automático só do desenho) **em pé sobre a linha do tempo**, sempre na cor de destaque; brilho suave; desce devagar ao pausar.
- **Linha do tempo arrastável** (arraste em qualquer ponto das barras ou da linha; bolinha e etiqueta de tempo seguem o mouse), clique na duração alterna para "quanto falta".
- **Controles:** play/pausa, anterior (volta ao início se passou de 4 s), próxima, aleatório, **repetir com contagem** (cada clique: 1x, 2x, 3x, 5x, infinito; selo numérico, o infinito é desenhado em `Shape`), **timer de sono** (lua: 15/30/45/60/90 min ou fim da faixa, com fade de 12 s), **volume** (botão abre painel limpo no lugar das barras com clique/arrasto; rolagem do mouse também ajusta; alto-falante silencia).
- **Dicas flutuantes** (`Tip`) nos botões, com atraso de 450 ms, duas linhas.
- **Motor de áudio com dois decks:** transição entre faixas (sem pausa ou crossfade de 3/6/10 s; não mistura com repetição ativa), pausa/pulo suaves (fade curto), **volume uniforme** (alvo -14 LUFS medido por EBU R128 com ffmpeg, ou ReplayGain da tag; corta até 12 dB, sobe no máx. 4 dB), **continuar de onde parou** (guarda faixa e posição; ao reiniciar volta pronta, parada).
- **Cores da capa:** o botão de play e a linha do tempo assumem a cor do álbum (opção desligável); as barras ficam sempre na cor de destaque (pedido do dono).
- **Letra sincronizada (.lrc):** arquivo `.lrc` ao lado da música, em `.letras/` ou embutida; busca opcional no LRCLIB (**desligada por padrão**, envia artista/título/álbum).
- **Playlists por subpasta:** botão no canto do player alterna ("Todas" -> A -> B -> ...) e seletor em Ajustes. Música nova em qualquer subpasta entra sozinha.

### Biblioteca (Ajustes -> Biblioteca)
- Pasta (`~/Músicas/Papel de Parede`), contagem, abrir/alterar.
- **Criar playlist** (campo de texto + botão; criar a pasta no gerenciador de arquivos funciona igual).
- **Buscar dados:** `organizar.py organizar` pesquisa no **MusicBrainz + Cover Art Archive** o primeiro álbum de estúdio oficial (prefere álbum > single/EP > coletânea/ao vivo), grava capa (até 1200 px), álbum e ano **dentro do arquivo** (FLAC/MP3/M4A; OGG/OPUS/WAV guardam a capa em `.capas/`). Faz cópia do original em `<pasta>/.originais/`, não recodifica o áudio, trata nomes do tipo "Música [Official Video] - Artista" tentando as duas ordens.
- **Editor de faixa** (lápis em cada faixa): título, artista, álbum, playlist (move o arquivo) e opção de buscar a capa de novo. O que o dono digita fica marcado com a tag `WP_MANUAL` e a busca automática **nunca sobrescreve**. Faixas com dados faltando ganham o aviso "Incompleta".

### Arrastar widgets
Segurar ~170 ms levanta o widget (no modo "Organizar" é imediato): afunda ao segurar, levanta com sombra, segue o mouse com mola, inclina até 3,5° conforme a velocidade, é puxado (ímã de 16 px) para o centro e margens com linhas-guia, assenta com um quique. A posição é salva em fração da tela (0..1).

### Painel de ajustes
780x580, barra lateral com 6 seções: Animação, Efeitos, Relógio, Player, Biblioteca, Aparência. Linhas de altura fixa, rótulo + descrição de uma linha (cortada com "..." se precisar), controles à direita. Componentes reutilizáveis: `Group`, `Row2`, `ToggleRow`, `SliderRow`, `Segmented`, `Pill`, `Field`, `RoundIcon`, `PositionPicker`.

## 5. Vídeo (partes que exigiram engenharia)

O vídeo original (`videos/original-com-defeitos.mp4`, 240 quadros) tinha erros típicos de IA. O que a auditoria (`video/auditar.py`, correlação de fase por bloco) mostrou:

- **Respiração real** de gola, peito, jaqueta e pernas (ciclo ~3,3 s, até 5 px) e **luz do monitor piscando** em tudo: precisam continuar.
- **Defeitos:** cabeça (cabelo, contorno, óculos) e **mão** "fervem" (redesenhadas a cada quadro, tremor de até 21 px em surtos); leve tremor de detalhe sobre a respiração do corpo; **pulo na emenda do loop**.
- **3 piscadas reais** (quadros 99-108, 189-197, 216-223): mantidas.

`video/corrigir_video.py` (sempre use o ORIGINAL como entrada, versões já tratadas perdem nitidez e respiração):
1. cabeça e mão: quadro-base mais nítido (12), fixo, recebendo a luz de cada quadro (ganho de baixa frequência, mediana de 5 quadros);
2. piscadas: só o miolo das lentes vem do quadro original, alinhado com precisão subpixel;
3. corpo: mediana temporal de 5 quadros **só no detalhe** (luz separada antes e devolvida depois): tira o tremor curto e preserva a respiração;
4. teclado/monitor/resto idênticos ao original; emenda do loop com transição cruzada de 12 quadros.

Resultado: `videos/final-respirando_v2.mp4` (tremor na cabeça e na mão ~0; respiração preservada; nitidez 214 contra 190 do original). Uma primeira tentativa (`_limpo`) partiu de um vídeo já tratado e ficou borrada e sem respiração; foi descartada.

## 6. Configuração (`main.xml`)

Animação: `VideoUrl PlaybackRate Brightness Saturation Blur PauseWhenMaximized`
Efeitos: `Vignette VignetteStrength TimeTint TintStrength Rain RainAmount Grain GrainStrength`
Relógio: `ShowClock ClockPos ClockX ClockY ClockSize ClockWeight ClockSeconds ClockShowDate ClockOpacity Clock12h ClockGreeting ClockDateFormat ClockDateCase ClockColor ClockShadow`
Player: `ShowPlayer PlayerStyle PlayerX PlayerY PlayerHideWhenIdle ShowVisualizer ShowLyrics CoverColors`
Música: `MusicFolder MusicPlaylist MusicVolume Shuffle RepeatCount AutoplayMusic Normalize Crossfade SmoothPause ResumePlayback LastTrack LastPos LyricsOnline`
Aparência: `AccentColor`

## 7. Como operar

```bash
cd ~/Projetos/wallpaper-interativo
./aplicar.sh            # instala/atualiza o plugin, reinicia o plasmashell e aplica na tela 0
./voltar.sh             # volta ao papel de parede antigo (Smart Video)
./devolver-relogio-painel.sh   # devolve o relógio ao painel superior (o dono o tirou de lá)
./medir.sh / tools/medir-ab.sh # mede CPU/GPU (DRM fdinfo) do papel de parede
python3 -I video/auditar.py <video> <pasta>        # auditoria de tremor
python3 -I video/corrigir_video.py <original.mp4> <saida.mp4>
python3 -I package/contents/code/organizar.py listar|organizar|editar|criar|medir|letras ...
git add -A && git commit && git push     # versionar (repositório privado)
```

Mudar a configuração ao vivo pelo terminal (sem abrir o painel):
`qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'var d=desktops(); ... d[i].currentConfigGroup=["Wallpaper","cambrith.wallpaper.interativo","General"]; d[i].writeConfig("Chave", valor)'`

`backup/` guarda cópias do `plasma-org.kde.plasma.desktop-appletsrc` de antes de mexer nos painéis. A música do dono fica em `~/Músicas/Papel de Parede` (2 faixas de teste: Slipknot - Duality, Linkin Park - In The End), **fora do repositório**.

## 8. Limitações e riscos conhecidos (seja honesto com o dono sobre estes)

1. **Teclado em campos de texto no desktop não foi verificado na tela real.** O painel tem campos (nome da playlist, editor de faixa). Em Wayland, o foco de teclado da janela da área de trabalho pode não funcionar. Se não digitar: criar playlists pelo gerenciador de arquivos e editar tags por outro programa funcionam como alternativa. Precisa de confirmação do dono.
2. **Som, fades e crossfade nunca foram ouvidos por um agente.** Só foram testados visualmente (prévia offscreen e página sem som). Dono precisa ouvir: pausa suave, transição entre faixas, normalização, timer de sono, retomar posição.
3. **O arrasto do tempo e o painel de volume foram simulados** na prévia (estados forçados), não com o mouse real.
4. **Sem integração MPRIS:** teclas de mídia do teclado e o widget de mídia do Plasma não controlam este player (descoberto na pesquisa, `docs/pesquisa-player.md`). É a lacuna mais relevante no Linux.
5. **Cada `aplicar.sh` reinicia o plasmashell** (pisca a tela e derruba widgets do Plasma por ~6 s). Não rode enquanto o dono está jogando ou digitando: ele já teve teclas indo parar no KRunner por causa de uma janela que abri por engano.
6. **Mensagens "No QSGTexture" no journal** são do Plasma e já existiam; não são deste plugin.
7. **Apenas a tela 0** tem o plugin. O contêiner da tela 1 (eDP, desligado) usa `org.kde.image`.
8. **MusicBrainz limita a 1 req/s** e às vezes devolve 503 (há reintentos com espera crescente). Músicas pouco conhecidas podem não ter capa: aparecem como "Incompleta" e o dono corrige no lápis.
9. **Escalas:** posições são salvas em fração da tela, mas safe areas (`safeTop/Bottom/Side`) são fixas para esta máquina (painel 38 px, dock 60 px).
10. A arte do vinil e as cores são desenhadas com retângulos; não há arte do vídeo exportada em outras resoluções.
11. O vídeo e o original estão no repositório (~13 MB). Se virar público, revisar (o `backup/` tem lista de apps do dono e caminhos `/home/cambrith`).

## 9. O que é possível fazer (ideias para propor ao dono)

Agrupadas por esforço e valor. Todas respeitam: tudo local, nada na nuvem sem aprovação, visual limpo.

**Alto valor, esforço médio**
- **MPRIS** (D-Bus): expor o player como `org.mpris.MediaPlayer2` para teclas de mídia, o widget do Plasma, KDE Connect e a tela de bloqueio mostrarem capa/título e controlarem a música. Provável caminho: pequeno serviço Python (`dbus-next`/`pydbus`, ver licença/segurança antes de instalar) falando com a camada QML, ou `Plasma5Support` + um script.
- **Fila ("Tocar a seguir")** com arrastar para reordenar e "tocar a seguir" por faixa.
- **Equalizador de 5-10 bandas** (BiquadFilter no grafo Web Audio) com presets; pedido recorrente nos fóruns pesquisados.
- **Favoritar/avaliar** faixas gravando a nota na tag, e uma playlist inteligente "Favoritas".
- **Busca e filtro** na lista de faixas (campo de texto) e ordenação por artista/álbum/ano.

**Visual/experiência**
- **Vídeo reagindo à música** (leve): brilho do vídeo ou da vinheta acompanhando os graves, ou o brilho RGB do teclado do personagem pulsando com o ritmo (a região do teclado é animada no vídeo original).
- **Modo "Foco/Ambiente":** esconder tudo menos o relógio e escurecer; atalho único.
- **Temas de cor** do painel e relógio (além da cor de destaque), e fontes alternativas.
- **Mais vídeos:** vários fundos com troca por hora do dia ou por playlist, com transição cruzada entre vídeos. Já existe a cor por hora; falta trocar o vídeo.
- **Tela de bloqueio/SDDM/Plymouth/GRUB** combinando com o tema (já existem duas sessões irmãs cuidando de GRUB e Plymouth: `grub-adaptar-resolu-o-da` e `plymouth-adaptar-resolu`).

**Biblioteca**
- **Organizar em lote por artista ou álbum** (criar playlists automaticamente a partir das tags) e detectar duplicatas.
- **Importar música** arrastando arquivos para o painel; **baixar** com `yt-dlp` (ler o código antes de instalar; só com aprovação e respeitando direitos autorais).
- **Letras:** editor de `.lrc` simples, ajuste de atraso (+/- 0,5 s) por faixa.
- **Estatísticas locais** (mais tocadas, minutos ouvidos) sem enviar nada.

**Engenharia e qualidade**
- **Testes automatizados** para `organizar.py` (seleção de lançamento, nomes sujos, sanitização) e `corrigir_video.py`; um `Makefile` com `aplicar`, `previa`, `testes`.
- **Instalador/empacotamento:** `.plasmoid`/PKGBUILD/ebuild para Gentoo; CI no GitHub (lint de QML com `qmllint`, testes Python).
- **Telemetria zero, mas medição contínua:** script que gera o relatório de CPU/GPU depois de cada mudança grande (já existe `tools/medir-ab.sh`).
- **Segurança:** a página de áudio já tem CSP e só navega para `file://`; revisar o uso de `sh -c`/`find` (hoje quase tudo passa por `shellQuote` e `python -I`).
- **Multi-monitor:** aplicar o plugin e os widgets por tela, com posições independentes.

## 10. Pesquisa já feita

`docs/pesquisa-player.md` reúne os recursos de players modernos, relatos de usuários e fontes (Spotify sobre normalização de volume, fóruns do Plex sobre crossfade/Sweet Fades, comunidades da Apple e Spotify sobre timer de sono e retomar posição, MPRIS no KDE, LRCLIB). Resumo: volume uniforme, crossfade vs. gapless, timer de sono e retomar são os mais pedidos; o que **falta** do que a pesquisa citou: **MPRIS, equalizador e notas gravadas na tag**.

## 11. Como o dono gosta de trabalhar (aprendido ao longo da sessão)

- Pede ajustes **visuais finos** e testa na tela; reclama de texto cortado, elementos apertados, cores fortes demais, "coisa feia" e animação ausente. Prefere **menos poluição**: a pesquisa dele costuma terminar em "deixa limpo".
- Gosta de **dicas curtas e bonitas** (não texto longo), **animações suaves** (mola, fade) e **personalização em seções organizadas**.
- Quer saber **o que foi medido e o que não foi**. Seja explícito: "conferi só na prévia" quando for o caso.
- Não quer que mexam em janelas dele enquanto usa o PC; use prévia offscreen e números em vez de alternar janelas.
- Confirma coisas externas por pergunta curta: busca de capas/letras na internet foi aprovada (MusicBrainz/LRCLIB), repositório privado no GitHub foi pedido por ele. **Nada novo na nuvem sem perguntar.**
- Cada pedido costuma terminar com "atualiza no GitHub": faça commit com mensagem em pt-BR e `git push`.

## 12. Histórico de commits

```
9ed975b Player: linha do tempo mais abaixo e painel de volume limpo, com clique e arrasto
3bcaebe Player: barras sempre na cor de destaque e tempos mais afastados da linha
9dc971c Player: barras ao vivo sobre a linha do tempo, arrastar o tempo e visualizador refeito
0cac357 Arrasto dos widgets com movimento: afunda, levanta, inclina e assenta
9326d1f Player: dicas flutuantes ao passar o mouse nos botões
107149a Player: recursos de player moderno e selo do infinito desenhado
c24255a Centraliza o número do selo de repetição no player
1ae8740 Papel de parede interativo para KDE Plasma 6
```

## 13. Para o próximo agente: sugestão de primeira conversa com o dono

1. Perguntar se os campos de texto (playlist e editor de faixa) aceitam digitação na tela dele (risco 1 acima).
2. Pedir que ele **ouça** crossfade, pausa suave, volume uniforme, timer de sono e retomar (risco 2).
3. Propor, nesta ordem: **MPRIS**, **fila**, **equalizador**, **vídeo reagindo à música**, **testes + empacotamento**.
4. Antes de qualquer `./aplicar.sh`, avisar que a tela pisca por alguns segundos.
