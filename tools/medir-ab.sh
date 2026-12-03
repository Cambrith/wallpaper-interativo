#!/usr/bin/env bash
# Compara o papel de parede antigo (Smart Video) e o novo, os dois forçados a tocar,
# no mesmo estado de janelas. Com "isolar", mede o novo desligando uma peça por vez.
# No fim devolve as configurações como estavam.
set -uo pipefail
cd "$(dirname "$0")/.."
S=${1:-15}
OLD=luisbocanegra.smart.video.wallpaper.reborn
NEW=cambrith.wallpaper.interativo
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1" >/dev/null; }
sw() { js "var d=desktopForScreen(0); d.wallpaperPlugin='$1'; d.currentConfigGroup=['Wallpaper','$1','General']; d.reloadConfig();"; }
setc() { js "var d=desktopForScreen(0); d.currentConfigGroup=['Wallpaper','$1','General']; d.writeConfig('$2',$3); d.reloadConfig();"; }
m() { sleep 5; echo "== $1"; ./medir.sh "$S" | grep -E 'CPU|desenho|vídeo|gráfica'; }

setc $OLD PauseMode 3
setc $NEW PauseWhenMaximized false
for r in 1 2; do
  sw $OLD; m "Smart Video ($r)"
  sw $NEW; m "Novo, padrão ($r)"
done
if [ "${2:-}" = "isolar" ]; then
  setc $NEW Vignette false; setc $NEW TimeTint false; m "Novo, sem vinheta e cor"
  setc $NEW ShowClock false; m "Novo, + sem relógio"
  setc $NEW ShowPlayer false; m "Novo, + sem player"
  setc $NEW Vignette true; setc $NEW TimeTint true; setc $NEW ShowClock true; setc $NEW ShowPlayer true
fi
setc $OLD PauseMode 0
setc $NEW PauseWhenMaximized true
echo "restaurado"
