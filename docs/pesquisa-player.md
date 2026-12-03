# Pesquisa: o que players de música modernos oferecem (03/12/2026)

Resumo do que usuários pedem em fóruns e do que os players de referência fazem, e o que entrou no player do papel de parede.

| Recurso | O que dizem | No papel de parede |
|---|---|---|
| Volume uniforme (normalização / ReplayGain) | Citado como "indispensável" por usuários de fóruns de áudio; o Spotify normaliza para -14 LUFS (ITU-R BS.1770), só abaixando faixas altas sem distorção. | Sim: mede cada faixa (EBU R128) ou usa ReplayGain da tag; alvo -14 LUFS, corta até 12 dB, sobe no máx. 4 dB. |
| Transição entre faixas (crossfade) e sem pausa (gapless) | Usuários tratam como coisas diferentes; pedem os dois e pedem poder desligar. O "Sweet Fades" do Plexamp é elogiado por virar "uma rádio no bolso"; reclamam quando corta finais longos. | Sim: "Sem pausa" (emenda de 80 ms) ou 3/6/10 s de crossfade com dois decks; não mistura quando a repetição está ativa. |
| Timer de sono | Pedido antigo nas comunidades da Apple e do Spotify; Musicolet, Oto e Vinylage têm. | Sim: 15/30/45/60/90 min ou fim da faixa, com fade de 12 s. |
| Continuar de onde parou | Pedido recorrente (Spotify, VLC, Rhythmbox). | Sim: guarda faixa e posição; ao reiniciar ela volta pronta, parada. |
| Letras sincronizadas (LRC) | Musicolet, Oto, Vinylage e players livres leem .lrc; o LRCLIB é gratuito e sem chave. | Sim: .lrc ao lado da música, letra embutida, e busca opcional no LRCLIB (desligada por padrão). |
| Cores da capa | Plexamp, YouTube Music, Retro Music são elogiados por isso; há quem queira poder desligar. | Sim, com opção para desligar. |
| Fade ao pausar/pular | Oto e outros oferecem fade in/out. | Sim ("Pausa suave"). |
| Controle pelas teclas de mídia (MPRIS) | Essencial no Linux: é o que faz teclas de mídia e o widget do Plasma funcionarem; reclamações quando o player implementa mal. | Ainda não (próximo passo: ponte D-Bus). |
| Equalizador, notas/favoritos gravadas na tag | Pedidos frequentes em fóruns de áudio. | Ainda não. |

## Fontes
- Spotify, normalização de volume: https://support.spotify.com/artists/article/loudness-normalization/
- Fórum Plex, Sweet Fades e nivelamento: https://forums.plex.tv/t/plexamp-sweet-fades-sensitivity/862064 · https://forums.plex.tv/t/customizable-sweet-fade-db-level/885721 · https://forums.plex.tv/t/crossfade-on-music-librarys/148197
- Pareamento crossfade x normalização: https://f-o-o-g-s.github.io/nokkvi-docs/guides/audio/
- OSNews ("ReplayGain é indispensável"): https://www.osnews.com/story/27686/my-quest-to-build-the-ultimate-music-player/
- Head-Fi (players Android): https://www.head-fi.org/threads/best-android-music-player-app.638387/page-41
- Timer de sono: https://discussions.apple.com/thread/256039341 · https://9to5mac.com/2022/05/03/set-apple-music-sleep-timers/
- Continuar de onde parou: https://community.spotify.com/t5/Live-Ideas/All-Platforms-Remember-Position-in-Playlist-Album/idi-p/55725 · https://gitlab.gnome.org/GNOME/rhythmbox/-/issues/1450
- Letras: https://maketecheasier.com/musicolet-android-music-player · https://lrclib.net/docs
- Cores da capa: https://forums.plex.tv/t/album-art-in-the-background/826136 · https://9to5google.com/2023/12/12/youtube-music-now-playing-gradient/
- MPRIS no KDE: https://community.kde.org/MPRIS · https://wiki.archlinux.org/title/MPRIS
