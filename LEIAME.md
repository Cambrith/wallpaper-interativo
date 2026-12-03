# Papel de parede interativo

Plugin de papel de parede para o KDE Plasma 6.

- **Fundo** (`main.qml`, `Effects.qml`): o vídeo em loop, tocado pelo Qt com decodificação por hardware (VAAPI). Brilho, saturação e desfoque são feitos na GPU (MultiEffect) e só ligam quando algum deles não está no zero. Os efeitos (vinheta, cor por hora do dia, chuva, grão) usam texturas pequenas e partículas na GPU.
- **Widgets** (`DesktopLayer.qml`): o relógio, o player e o canto de controles. O Plasma não entrega o mouse ao papel de parede, então essa camada é criada dentro da janela da área de trabalho, acima dos ícones, onde recebe cliques e arrastos.
- **Áudio** (`audio/`): uma mini página web dentro do player toca as músicas e desenha o visualizador real (Web Audio). Ela só aparece na tela enquanto a música toca. Tudo é local: a página bloqueia rede e links externos.

## Usar
- **Mover widgets:** segure o relógio ou o player por um instante e arraste. O widget levanta, segue o mouse com uma mola suave e é puxado para o centro e para as margens (com linha-guia). Em **Aparência → Organizar** dá para arrastar sem segurar.
- **Canto inferior direito:** passe o mouse e sobem 3 botões: **animação** (pausar/retomar), **música** (tocar/pausar) e **ajustes**. O selo pequeno em cada botão mostra se está tocando.
- **Painel de ajustes**, com 6 seções:
  - **Animação:** pausa manual, pausa com janela maximizada, velocidade, brilho, saturação, desfoque e troca de vídeo.
  - **Efeitos:** vinheta, cor por hora, chuva e grão, cada um com sua intensidade.
  - **Relógio:** mostrar, segundos, formato 12 h, saudação, data (completa, curta ou com ano; dia da semana com inicial maiúscula, minúsculo ou maiúsculo), posição (grade 3×3 ou livre), tamanho, peso da fonte, cor, sombra e opacidade.
  - **Player:** mostrar, estilo completo ou compacto, visualizador (barras ao vivo na cor de destaque, em pé sobre a linha do tempo; arraste em qualquer ponto das barras ou da linha para mudar o tempo, com etiqueta do tempo e bolinha; clique na duração para ver quanto falta), esconder quando parado, posição. Recursos de player moderno (pesquisa em `docs/pesquisa-player.md`): volume uniforme (-14 LUFS), transição entre faixas (sem pausa ou crossfade de 3/6/10 s), pausa suave, continuar de onde parou, timer de sono (lua), volume pela rolagem do mouse ou pelo botão de volume (abre um painel limpo no lugar das barras: clique ou arraste no trilho; o alto-falante silencia), tempo ao passar o mouse na barra, cores da capa e letra sincronizada (.lrc ao lado da música ou LRCLIB, opcional). Ao parar o mouse sobre um botão do player aparece uma dica curta dizendo o que ele faz. O botão de repetir conta as voltas: cada clique repete a faixa mais uma vez (1×, 2×, 3×, 5×, ∞) e o número aparece num selo. Mostra a capa do álbum e as tags (título, artista, álbum) lidas do arquivo pelo `contents/code/capa.sh` (ffmpeg local, cache em `~/.cache/cambrith-wallpaper/capas`); aceita capa embutida ou uma imagem com o mesmo nome da música ao lado dela. Sem capa, mostra uma arte gerada a partir do nome.
  - **Biblioteca → Dados das músicas → Buscar dados:** `contents/code/organizar.py` (subcomandos `listar`, `organizar`, `editar`, `criar`) busca no MusicBrainz o primeiro álbum de estúdio oficial da música e grava a capa oficial (até 1200 px), o álbum e o ano dentro do arquivo (FLAC, MP3, M4A; OGG/OPUS ficam com a capa em `.capas/`). Antes guarda o original em `<pasta>/.originais/`; o áudio não é recodificado. Só artista, título e álbum são enviados. Faixas com dados faltando ganham o aviso "Incompleta"; o lápis em cada faixa abre o editor (título, artista, álbum, playlist) e busca a capa de novo. O que você digita fica marcado (`WP_MANUAL`) e a busca automática nunca sobrescreve.
  - **Músicas:** pasta (abrir/trocar), volume, aleatório, repetir, tocar ao iniciar e lista de faixas clicável.
  - **Aparência:** organizar widgets, posições originais e cor de destaque.
- **Músicas novas:** salve na pasta configurada (padrão `~/Músicas/Papel de Parede`) e elas aparecem sozinhas. Formatos: mp3, flac, ogg, opus, m4a, aac, wav, webm. Nomes no formato `Artista - Música` mostram o artista separado.
- **Playlists:** cada subpasta da pasta de músicas é uma playlist (ex.: `Papel de Parede/Foco`, `Papel de Parede/Treino`); "Todas" toca tudo. Troque pelo botão no canto do player (clique para ir para a próxima) ou em Ajustes → Biblioteca → Playlists, onde também dá para criar uma nova (ou crie a pasta no gerenciador de arquivos, funciona igual). Lê um nível de subpastas e ignora as ocultas (`.originais`, `.capas`).
- **Botão direito na área de trabalho:** Tocar/Pausar música, Próxima, Pausar animação, Ajustes.
- A animação pausa com janela maximizada e volta a tocar com "Mostrar área de trabalho".

## Scripts
| Script | O que faz |
|---|---|
| `./aplicar.sh` | Instala ou atualiza o plugin e o aplica na tela principal (ao atualizar, reinicia o plasmashell, porque o Plasma guarda o QML em cache) |
| `./voltar.sh` | Volta para o Smart Video Wallpaper anterior, com as configurações dele intactas |
| `./devolver-relogio-painel.sh` | Põe de volta o relógio do painel superior (tirado em 03/12/2026) |
| `./medir.sh [s]` | Mede CPU, GPU e memória do plasmashell e da camada web |
| `tools/visualizador-teste.html` | Testa o visualizador num navegador, sem som (sirva a pasta com um servidor local e passe `?musica=arquivo`). |
| `tools/preview.qml` | Prévia fora da tela dos widgets sobre um quadro do vídeo: `QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=kde /usr/lib64/qt6/bin/qml tools/preview.qml -- /pasta/de/saida` (sem `QT_QUICK_BACKEND=rhi` os efeitos de GPU, como os cantos da capa, não aparecem) |
| `tools/gerar_texturas.py` | Gera as texturas de vinheta, grão e gota de chuva |

As cópias da configuração do Plasma (antes da troca e antes de tirar o relógio do painel) estão em `backup/`. Para usar em último caso:
`cp backup/<arquivo> ~/.config/plasma-org.kde.plasma.desktop-appletsrc && systemctl --user restart plasma-plasmashell`

## Medições (Intel UHD 620, vídeo 1080p 24 fps)
Os dois papéis de parede foram forçados a tocar, no mesmo estado de janelas, com 15 s por medida e duas rodadas (`tools/medir-ab.sh`). O contador de GPU soma todas as janelas do plasmashell (incluindo os painéis), então mexer no painel durante a medida gera picos.

| | CPU | GPU desenho | GPU vídeo | Memória gráfica |
|---|---|---|---|---|
| Smart Video (antigo), tocando | 3,7% | 3–5% | 6,5–10% | 163 MB |
| Novo, tocando, tudo padrão | 5–6% | 10–14% | 6–7,5% | 185–285 MB |
| Novo, só vídeo (sem relógio, player e efeitos) | 5% | 7% | 6% | 184 MB |
| Novo, fundo coberto (pausa automática) | 0% | 0% | 0% | 183 MB |

A RAM do novo fica uns 90 MB acima por causa da mini página web do player.

## Vídeo: correção da tremedeira (03/12/2026, revisão 3)
**Fonte:** sempre o original `~/Vídeos/wallpaper_final_1080p.mp4` (240 quadros). A primeira correção partiu de `_sem_tremida.mp4`, que já tinha o peito e a mão congelados e menos nitidez; por isso o resultado `_limpo.mp4` ficou sem respiração e borrado.

O que o original tem:
- **Respiração real:** a gola e o peito sobem e descem num ciclo de ~3,3 s (até 5 px). Precisa continuar.
- **Luz do monitor piscando** em tudo (o rosto varia de ~150 a ~180 de brilho). Precisa continuar.
- **Defeito da IA:** a cabeça fica parada, mas cabelo, contorno e óculos se redesenham, com surtos de tremor de até 21 px nos quadros 125–130, 143–144, 201–211 e na emenda do loop.
- **Piscadas reais:** quadros 99–108, 189–197 e 216–223.

- **Mão:** parada, mas dedos e juntas se redesenham (surtos nos quadros ~100–108, 195–202 e 218).
- **Corpo:** leve tremor de detalhe por cima da respiração.

Correção (`video/corrigir_video.py`):
- cabelo, rosto e óculos (a gola fica de fora) e a mão usam o quadro mais nítido (12), fixo, recebendo a luz de cada quadro (ganho suave de baixa frequência, mediana de 5 quadros);
- gola, peito, jaqueta e pernas: mediana temporal de 5 quadros só no detalhe (a luz é separada antes e devolvida depois). Tira o tremor curto e preserva o movimento contínuo da respiração;
- nas piscadas entra só o miolo das lentes do quadro original, alinhado com precisão subpixel;
- o resto do quadro fica idêntico ao original;
- a emenda do loop tem transição cruzada de 12 quadros (9,5 s no total).

Resultado: `~/Vídeos/wallpaper_final_1080p_respirando_v2.mp4`. Tremor na cabeça e na mão: 0 px (fervura da mão de 12 para 1,9); peito com fervura máxima de 4,4 para 3,5, que é a luz do monitor; respiração preservada (gola −4,2 a +2,2 px); nitidez geral 214 contra 190 no original. Os vídeos antigos não foram alterados. Para auditar de novo: `python3 -I video/auditar.py <video> <pasta>` e `python3 -I video/emenda.py <video>`.

## Repositório e como refazer tudo
- `videos/final-respirando_v2.mp4` é o vídeo em uso; `videos/original-com-defeitos.mp4` é o original gerado por IA, de onde ele é refeito: `python3 -I video/corrigir_video.py videos/original-com-defeitos.mp4 saida.mp4`.
- Para instalar em outra máquina (KDE Plasma 6): copie o vídeo para `~/Vídeos`, rode `./aplicar.sh`, e ajuste o caminho do vídeo em Ajustes → Animação.
- As saídas pesadas das auditorias (`video/auditoria*/`) não vão para o repositório; refaça com `python3 -I video/auditar.py <video> <pasta>`.
- As músicas e as capas ficam só no seu computador (`~/Músicas/Papel de Parede`), fora do repositório.
