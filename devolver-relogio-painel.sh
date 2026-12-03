#!/usr/bin/env bash
# Devolve o relógio digital ao painel superior (que foi tirado porque o papel de parede já mostra a hora).
set -euo pipefail
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript '
panels().forEach(function (p) {
  if (p.location === "top" && p.widgets("org.kde.plasma.digitalclock").length === 0) {
    p.addWidget("org.kde.plasma.digitalclock");
  }
});'
echo "Relógio devolvido ao painel superior (fica no fim do painel; arraste no modo de edição do painel se quiser)."
