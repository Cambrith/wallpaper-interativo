#!/usr/bin/env bash
# Instala (ou atualiza) o plugin e o aplica como papel de parede na tela 0.
set -euo pipefail
cd "$(dirname "$0")"
if kpackagetool6 -t Plasma/Wallpaper -s cambrith.wallpaper.interativo >/dev/null 2>&1; then
  kpackagetool6 -t Plasma/Wallpaper -u package
  # o Plasma guarda o QML em cache: só uma reinicialização do plasmashell carrega a versão nova
  systemctl --user restart plasma-plasmashell
  sleep 6
else
  kpackagetool6 -t Plasma/Wallpaper -i package
fi
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript '
var d = desktopForScreen(0);
d.wallpaperPlugin = "cambrith.wallpaper.interativo";
d.currentConfigGroup = ["Wallpaper", "cambrith.wallpaper.interativo", "General"];
d.reloadConfig();'
echo "Aplicado. Para voltar ao anterior: ./voltar.sh"
