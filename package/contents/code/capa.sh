#!/bin/sh
# capa.sh <arquivo de áudio> <saída.jpg>
# Lê a capa da música e imprime as tags (título, artista, álbum, ano) em JSON. Tudo local.
# Ordem: <pasta>/.capas/<nome>.jpg (gravada pelo organizador) > capa embutida no arquivo >
# imagem com o mesmo nome ao lado da música. O cache é refeito quando a música muda.
f="$1"
o="$2"
mkdir -p "$(dirname "$o")"
dir="$(dirname "$f")"
base="$(basename "$f")"
stem="${base%.*}"
side="$dir/.capas/$stem.jpg"

if [ ! -s "$o" ] || [ "$f" -nt "$o" ] || { [ -f "$side" ] && [ "$side" -nt "$o" ]; }; then
    rm -f "$o"
    here="$(dirname "$0")"
    src="$o.src.jpg"
    if [ -f "$side" ]; then
        cp "$side" "$src"
    else
        ffmpeg -v error -nostdin -y -i "$f" -an -map 0:v:0 -frames:v 1 "$src" 2>/dev/null
    fi
    if [ ! -s "$src" ]; then
        rm -f "$src"
        for e in jpg jpeg png webp JPG JPEG PNG WEBP; do
            if [ -f "$dir/$stem.$e" ]; then
                ffmpeg -v error -nostdin -y -i "$dir/$stem.$e" -frames:v 1 "$src" 2>/dev/null
                break
            fi
        done
    fi
    if [ -s "$src" ]; then
        python3 -I "$here/capa_ajusta.py" "$src" "$o" 2>/dev/null
        rm -f "$src"
    fi
fi
[ -s "$o" ] && echo "CAPA:$o?$(stat -c %Y "$o")"
ffprobe -v error -show_entries format_tags=title,artist,album,date -of json "$f"
