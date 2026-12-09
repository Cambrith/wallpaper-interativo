# Papel de Parede Interativo (`cambrith.wallpaper.interativo`)

Plugin de papel de parede vivo para **KDE Plasma 6** que combina um vídeo em loop acelerado por hardware (VAAPI) com widgets interativos direto na área de trabalho: **relógio com clima e previsão de chuva**, **player de música completo**, **cartão de desempenho do hardware**, **estúdio pixel-art dos agentes de IA** e **painel de ajustes embutido**.

![Área de trabalho completa com relógio/clima, player, desempenho e estúdio pixel-art de agentes de IA](previa/desktop-atual.png)

---

## Funcionalidades

### 1. Fundo em Vídeo, Atmosfera e Pausa Inteligente
- **Decodificação VAAPI:** toca vídeo em loop (`1080p`, 24 fps) com pausa automática quando há janela maximizada/em tela cheia (`WindowWatcher.qml`) ou quando a área de trabalho está oculta. Pausado, o consumo cai para **0% de CPU e GPU**.
- **Modos de vídeo:** vídeo único, troca automática por período do dia (manhã, tarde, noite) ou vídeo vinculado à playlist de música atual.
- **Efeitos em GPU (`Effects.qml`):** brilho, saturação, desfoque (`MultiEffect`, ligado apenas quando diferente de zero), vinheta, tonalidade por hora do dia, chuva em partículas e grão cinematográfico.
- **Luz reativa à música:** reage aos graves do áudio em tempo real (modo mesa/teclado ou ambiente).

### 2. Relógio, Clima e Previsão de Chuva (`Open-Meteo ECMWF`)
- **Na tela:** relógio limpo com data em português e uma pílula clicável discreta exibindo **ícone + temperatura + condição atual** (ex.: `17°C · Chuva` ou `23°C · Parcialmente nublado`). Quando está chovendo ou há risco próximo, exibe destaque em azul (`· Agora` ou `· Chuva às 17h (70%)`).
- **Cartão detalhado (ao clicar na pílula):**
  - **Sem chaves de API:** usa **Open-Meteo (ECMWF)** com cache local de 20 minutos, prioridade para cidades brasileiras e fallback offline.
  - **Cabeçalho:** temperatura atual, mínima (`↓` azul) e máxima (`↑` vermelho-coral) de hoje, condição, cidade e nascer/pôr do sol.
  - **Faixa de chuva:** rótulo de estado (`CHOVENDO AGORA`, `TEMPESTADE AGORA`, `ALERTA DE CHUVA` ou `TEMPO FIRME`), acumulado do dia (`Hoje: X mm`) e intensidade/horário de pico.
  - **Métricas rápidas:** Sensação térmica, Umidade, Vento e Índice UV.
  - **Previsão:** próximas horas (5 blocos espaçados) e próximos 3 dias com mín/máx coloridas.

![Cartão detalhado de clima aberto com alerta de chuva, métricas e próximos dias](previa/clima-detalhes.png)

### 3. Player de Música e Biblioteca Local
- **Motor Web Audio (`audio/`):** dois decks com transição contínua, **crossfade** configurável (0/3/6/10 s), pausa suave, **normalização de volume (-14 LUFS via EBU R128)**, **equalizador gráfico de 5 bandas** com presets e **visualizador de espectro** ao vivo.
- **Controles:** capa embutida (ou `.capas/`) com extração automática de cor de destaque, fila de reprodução, **favoritos** com filtro na biblioteca, **Pomodoro** integrado ao cartão e ao relógio, **timer de sono** (fade de 12 s), **letras sincronizadas `.lrc`** com ajuste de atraso/avanço salvo na faixa e integração **MPRIS2 D-Bus**.
- **Organizador em lote (`organizar.py`):** busca metadados e capas oficiais no MusicBrainz / Cover Art Archive (protegendo edições manuais com `WP_MANUAL`), organiza pastas por artista/álbum e converte faixas pesadas (ex.: FLAC/WAV) para **Opus 192 kbps** preservando capas, tags e letras.

### 4. Cartão de Desempenho (`StatsWidget.qml`)
- Monitora localmente via `/proc` e `/sys`: **CPU** (% + GHz + °C), **GPU** (% + MHz), **Memória RAM**, **Swap/ZRAM**, **Disco** (GB livres + °C), **tempo ligado** e **bateria**.
- Clicar no cabeçalho/ícone do cartão abre diretamente o **Monitor do Sistema** do KDE (`plasma-systemmonitor`).

### 5. Estúdio Pixel-Art dos Agentes de IA (`AgentsWidget.qml`)
- **Cenário retrô 16-bit:** sprites em pixel-art desenhados sob medida para **Claude (Clawd)**, **Antigravity**, **Nod**, **Minerva** (uma só: Dev, chat e voz), **Codex**, **Gemini CLI** e outros CLIs ativos.
- **Somente agentes em uso agora:** monitora processos ativos e logs locais, ignorando daemons parados em segundo plano.
- **Animações por estado:** mascote digitando na mesa com brilho colorido no monitor conforme a ferramenta ativa (+ mini-ajudante quando há subagentes), balãozinho `!` pulsando quando aguarda resposta sua e caminhada pelo estúdio até o cantinho do café quando ocioso.

### 6. Controles no Canto, Modo Organizar e Modo Foco
- **Canto inferior direito:** 4 botões rápidos ao passar o mouse (**Modo Foco**, **Ajustes**, **Música**, **Vídeo**).
- **Modo Organizar:** segure qualquer widget por ~170 ms (ou ative "Organizar") para arrastar livremente com efeito mola, inclinação sutil e linhas-guia com ímã.
- **Painel de Ajustes:** 7 seções (*Fundo*, *Atmosfera*, *Relógio*, *Player*, *Biblioteca*, *Desempenho*, *Aparência*), fechando ao clicar fora.

---

## Instalação, Uso e Scripts

### Requisitos
- **KDE Plasma 6** (Wayland/X11, Qt 6)
- `python3`, `ffmpeg`/`ffprobe`, `qt6-webengine`, `kpackagetool6`

### Scripts na raiz do projeto

| Script / Pasta | Função |
|---|---|
| `./aplicar.sh` | Instala/atualiza o pacote em `~/.local/share/plasma/wallpapers/cambrith.wallpaper.interativo/` e reinicia o `plasma-plasmashell`. |
| `./voltar.sh` | Restaura o papel de parede anterior (`Smart Video`) mantendo as configurações antigas. |
| `./devolver-relogio-painel.sh` | Reinstaura o relógio no painel superior do Plasma, caso desejado. |
| `./medir.sh [s]` | Mede CPU, GPU e VRAM do `plasmashell` e do WebEngine. |
| `backup/` | Cópias de segurança do `plasma-org.kde.plasma.desktop-appletsrc`. |
| `video/` | Auditoria e correção de cintilação/loop do vídeo original (`corrigir_video.py`, `auditar.py`, `emenda.py`). |

Para instalar em outro computador com Plasma 6: copie seu vídeo para `~/Vídeos`, execute `./aplicar.sh` e configure vídeo e pasta de músicas pelo próprio painel na área de trabalho.

---

## Licença

Distribuído sob a licença **MIT**. Veja [LICENSE](LICENSE) para mais detalhes.
