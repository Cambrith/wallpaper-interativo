#!/usr/bin/env bash
# Mede o custo do papel de parede: CPU, GPU e memória do plasmashell
# e dos processos QtWebEngineProcess filhos dele.
# Uso: ./medir.sh [segundos]   (padrão 30)
set -euo pipefail
DUR=${1:-30}
HZ=$(getconf CLK_TCK)

pids() {
  local shell; shell=$(pgrep -x plasmashell | head -1)
  echo "$shell"
  pgrep -f QtWebEngineProcess | while read -r p; do
    # só os que descendem do plasmashell
    local q=$p
    while [ "$q" -gt 1 ]; do
      q=$(awk '{print $4}' /proc/$q/stat 2>/dev/null || echo 1)
      if [ "$q" = "$shell" ]; then echo "$p"; break; fi
    done
  done
  return 0
}

cpu_ticks() { local t=0; for p in $1; do t=$((t + $(awk '{print $14+$15}' /proc/$p/stat 2>/dev/null || echo 0))); done; echo $t; }

# tempo de GPU (ns) por cliente DRM e motor, uma linha por par (sem duplicar)
gpu_sample() {
  for p in $1; do
    for f in /proc/$p/fdinfo/*; do
      awk '/^drm-client-id:/{id=$2} /^drm-engine-(render|video):/{print id"/"$1, $2}' "$f" 2>/dev/null
    done
  done | sort -u
}
# diferença entre duas amostras, só para clientes presentes nas duas; imprime "render video" em ms
gpu_delta() {
  join "$1" "$2" | awk '{d=$3-$2; if (d<0) d=0; if ($1 ~ /render/) r+=d; else v+=d} END{printf "%d %d\n", r/1e6, v/1e6}'
}

gpu_mem_kib() {
  for p in $1; do
    for f in /proc/$p/fdinfo/*; do
      awk '/^drm-client-id:/{id=$2} /^drm-total-system0:/{print id, $2}' "$f" 2>/dev/null
    done
  done | sort -u | awk '{s+=$2} END{print s+0}'
}

pss_kib() { local t=0; for p in $1; do t=$((t + $(awk '/^Pss:/{print $2}' /proc/$p/smaps_rollup 2>/dev/null || echo 0))); done; echo $t; }

RC6=/sys/class/drm/card1/gt/gt0/rc6_residency_ms
FREQ=/sys/class/drm/card1/gt/gt0/rps_act_freq_mhz

P=$(pids | tr '\n' ' ')
G0=$(mktemp); G1=$(mktemp); trap 'rm -f "$G0" "$G1"' EXIT
c0=$(cpu_ticks "$P"); gpu_sample "$P" > "$G0"; r0=$(cat $RC6); t0=$(date +%s%N)
fsum=0; n=0
for _ in $(seq "$DUR"); do sleep 1; fsum=$((fsum + $(cat $FREQ))); n=$((n+1)); done
c1=$(cpu_ticks "$P"); gpu_sample "$P" > "$G1"; r1=$(cat $RC6); t1=$(date +%s%N)

el_ms=$(( (t1 - t0) / 1000000 ))
read -r gr gv < <(gpu_delta "$G0" "$G1")
awk -v c=$((c1-c0)) -v hz=$HZ -v el=$el_ms -v gr=$gr -v gv=$gv -v r=$((r1-r0)) -v f=$((fsum/n)) \
    -v pss="$(pss_kib "$P")" -v gm="$(gpu_mem_kib "$P")" -v procs="$(echo $P | wc -w)" 'BEGIN{
  printf "processos medidos:        %d (plasmashell + WebEngine)\n", procs
  printf "CPU (%% de 1 núcleo):      %.1f%%\n", 100*c/hz/(el/1000)
  printf "GPU do shell, desenho:    %.1f%%\n", 100*gr/el
  printf "GPU do shell, vídeo:      %.1f%%  (decodificação por hardware)\n", 100*gv/el
  printf "GPU ocupada (total):      %.1f%%  (freq média %d MHz)\n", 100*(1-r/el), f
  printf "RAM (PSS):                %.0f MB\n", pss/1024
  printf "memória gráfica (shell):  %.0f MB\n", gm/1024
}'
