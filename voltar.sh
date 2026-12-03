#!/usr/bin/env bash
# Volta para o papel de parede de vídeo anterior (Smart Video Wallpaper Reborn).
# As configurações dele continuam guardadas no Plasma; só trocamos o plugin de volta.
# Se o Plasma não responder, há uma cópia da configuração em backup/.
set -euo pipefail
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript '
desktops().forEach(function (d) {
  if (d.wallpaperPlugin === "cambrith.wallpaper.interativo") {
    d.wallpaperPlugin = "luisbocanegra.smart.video.wallpaper.reborn";
    d.currentConfigGroup = ["Wallpaper", "luisbocanegra.smart.video.wallpaper.reborn", "General"];
    d.reloadConfig();
  }
});'
echo "Papel de parede de vídeo anterior restaurado."
