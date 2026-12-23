#!/usr/bin/env bash
# wallcut.sh — generate desktop-clock assets for every wallpaper.
#
# For each image in WALLDIR it writes, into OUTDIR (~/.cache/wallcut):
#   <name>.png        transparent subject cutout (rembg)
#   <name>.json       {"bbox":[x0,y0,x1,y1]} normalized, used for the readability guard
#   <name>-blur.jpg   pre-blurred copy, used as the clock's frost texture
#
# Usage:
#   wallcut.sh                 all wallpapers, skip ones already done
#   wallcut.sh --force         regenerate everything
#   wallcut.sh ~/some/dir      different wallpaper directory
#   wallcut.sh -f ~/wall.jpg   one wallpaper, re-cut it
#
# Env: JOBS=2 MODEL=birefnet-general-lite OUTDIR=... WALLDIR=... WALLCUT_SHARD=i/N
#
# rembg's default model is ~900 MB. This pins birefnet-general-lite
# (~224 MB, proven end-to-end here; the full general build produced no
# cutouts in CI for a pre-download reason still being captured):
# u2netp's edges halo badly where the cutout crosses the digits. The
# download is cached in CI and under ~/.local/share/rembg locally.
# If rembg is not on PATH, a venv at ~/.local/share/wallcut/venv is used.
# Without rembg the script still writes the blur and a zero sidecar — the
# clock keeps its glass, it just has no subject cutout.

set -uo pipefail

WALLDIR="${WALLDIR:-$HOME/dotfiles/wallpapers}"
OUTDIR="${OUTDIR:-$HOME/.cache/wallcut}"
MODEL="${MODEL:-birefnet-general-lite}"
JOBS="${JOBS:-2}"
FORCE=0
ONEFILE=""

for arg in "$@"; do
    case "$arg" in
        -f|--force) FORCE=1 ;;
        -h|--help)  sed -n '2,20p' "$0"; exit 0 ;;
        *)          if [[ -f "$arg" ]]; then ONEFILE="$arg"; else WALLDIR="$arg"; fi ;;
    esac
done

# rembg is optional: without it the script still writes the blur, which is
# what keeps the clock from ever falling back to a flat fill.
if [[ -n "${REMBG:-}" && -x "$REMBG" ]]; then
    :
elif command -v rembg >/dev/null 2>&1; then
    REMBG="$(command -v rembg)"
elif [[ -x "$HOME/.local/share/wallcut/venv/bin/rembg" ]]; then
    REMBG="$HOME/.local/share/wallcut/venv/bin/rembg"
else
    REMBG=""
    echo "rembg not found — writing blurs only, no subject cutouts" >&2
fi

command -v python3 >/dev/null 2>&1 || { echo "python3 with Pillow is required" >&2; exit 1; }
mkdir -p "$OUTDIR"

gen() {
    local src="$1" name png meta blur
    src="$(realpath "$src")"
    name="$(basename "${src%.*}")"
    png="$OUTDIR/$name.png"
    meta="$OUTDIR/$name.json"
    blur="$OUTDIR/$name-blur.jpg"

    # Skip only assets cut by the current model at the current sidecar
    # version. Anything older (the u2netp era) recuts once, here or in CI.
    if [[ "$FORCE" -eq 0 && -f "$blur" && -f "$meta" ]] \
        && grep -q "\"m\": \"$MODEL\"" "$meta" && grep -q '"v": 3' "$meta"; then
        echo "skip $name"
        return 0
    fi

    echo "cut  $name"
    local srcimg="$src" tmp_png="" cut="$png"
    if [[ "${src,,}" == *.gif ]]; then
        srcimg="$OUTDIR/.$name.src.png"
        if ! python3 - "$src" "$srcimg" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1])
im.seek(0)
im.convert("RGBA").save(sys.argv[2])
PY
        then
            echo "FAIL $name"
            return 1
        fi
    fi

    # The blur lands before rembg runs, so a wallpaper with no detectable
    # subject (GIFs, abstract art) still gets clock glass instead of a flat
    # fallback.
    if ! python3 - "$srcimg" "$blur" <<'PY'
import os, sys
from PIL import Image, ImageFilter, ImageEnhance

src, blur = sys.argv[1:3]
wall = Image.open(src).convert("RGB")
if wall.width > 1920:
    wall = wall.resize((1920, round(wall.height * 1920 / wall.width)))
blurred = wall.filter(ImageFilter.GaussianBlur(max(10, wall.width // 64)))
blurred = ImageEnhance.Brightness(blurred).enhance(1.06)
tmp = blur + ".tmp.jpg"
blurred.save(tmp, quality=88)
os.replace(tmp, blur)
PY
    then
        [[ "$srcimg" != "$src" ]] && rm -f "$srcimg"
        echo "FAIL $name"
        return 1
    fi

    if [[ ! -f "$png" || ( "$FORCE" -eq 1 && -n "$REMBG" ) ]]; then
        tmp_png="$OUTDIR/.$name.tmp.png"
        # Capture all rembg output: failures fall back to blur-only, and
        # the reason must be in the log, not swallowed (bit us in CI twice:
        # missing onnxruntime extra, then a pre-download failure whose
        # message went to the discarded stdout).
        errlog="$OUTDIR/.$name.rembg.err"
        if [[ -n "$REMBG" ]] && "$REMBG" i -m "$MODEL" "$srcimg" "$tmp_png" >"$errlog" 2>&1; then
            cut="$tmp_png"
            rm -f "$errlog"
        else
            echo "rembg failed for $name (model $MODEL), output:" >&2
            tail -20 "$errlog" >&2 2>/dev/null
            rm -f "$errlog" "$tmp_png"
            tmp_png=""
            # No subject: write a zero grid so the clock stays centered and
            # this wallpaper is not retried on every run.
            python3 - "$meta" "$MODEL" <<'PY'
import json, os, sys
meta, model = sys.argv[1:3]
tmp = meta + ".tmp"
with open(tmp, "w") as f:
    json.dump({"v": 3, "m": model, "gw": 96, "gh": 54, "grid": [0.0] * (96 * 54), "bbox": None}, f)
os.replace(tmp, meta)
PY
            [[ "$srcimg" != "$src" ]] && rm -f "$srcimg"
            echo "ok   $name (no cutout)"
            return 0
        fi
    fi

    # Feather fresh cutouts only. BiRefNet edges are already clean; a light
    # blur (plus a small erode on very large images) removes any last fringe
    # where the cutout crosses the glass digits. Existing PNGs are never
    # re-feathered: repeating it on every meta rewrite would keep eating
    # the edge.
    if [[ "$cut" == "$tmp_png" ]]; then
        if ! python3 - "$cut" <<'PY'
import sys
from PIL import Image, ImageFilter
p = sys.argv[1]
im = Image.open(p).convert("RGBA")
a = im.getchannel("A")
r = im.width // 2560
if r > 1:
    a = a.filter(ImageFilter.MinFilter(2 * r - 1))
a = a.filter(ImageFilter.GaussianBlur(max(0.6, im.width / 1920.0)))
red, green, blue, _ = im.split()
Image.merge("RGBA", (red, green, blue, a)).save(p)
PY
        then
            echo "FAIL $name"
            rm -f "$tmp_png"
            [[ "$srcimg" != "$src" ]] && rm -f "$srcimg"
            return 1
        fi
    fi

    if ! python3 - "$cut" "$meta" "$MODEL" <<'PY'
import json, os, sys
from PIL import Image

# Sidecar: bbox for the fallback guard, and a fine alpha grid (96x54) for
# true coverage of the clock area. Grid values are mean alpha per cell, 0..1.
# "m" stamps the model that cut this asset so stale cuts recut once.
GW, GH = 96, 54
cut, meta, model = sys.argv[1:4]
im = Image.open(cut)
alpha = im.getchannel("A")
bbox = alpha.getbbox()
w, h = im.size
small = alpha.resize((GW, GH), Image.BILINEAR)
grid = [round(v / 255.0, 3) for v in small.getdata()]
sidecar = {"v": 3, "m": model, "gw": GW, "gh": GH, "grid": grid}
sidecar["bbox"] = [bbox[0] / w, bbox[1] / h, bbox[2] / w, bbox[3] / h] if bbox else None

# Write to a temp name, then rename: the clock watcher must never parse a
# half-written JSON.
tmp = meta + ".tmp"
with open(tmp, "w") as f:
    json.dump(sidecar, f)
os.replace(tmp, meta)
PY
    then
        [[ -n "$tmp_png" ]] && rm -f "$tmp_png"
        [[ "$srcimg" != "$src" ]] && rm -f "$srcimg"
        echo "FAIL $name"
        return 1
    fi

    # Rename the PNG last: its appearance is what tells the clock that the
    # cutout, sidecar, and blur are all complete.
    if [[ "$cut" == "$tmp_png" ]]; then
        mv -f "$tmp_png" "$png"
    fi
    [[ "$srcimg" != "$src" ]] && rm -f "$srcimg"
    echo "ok   $name"
}

export -f gen
export OUTDIR MODEL FORCE REMBG

if [[ -n "$ONEFILE" ]]; then
    if gen "$ONEFILE"; then
        echo "done — $(basename "$ONEFILE")"
        exit 0
    fi
    exit 1
fi

# -L: the wallpaper picker leaves symlinks into ~/.cache/wallshelf here, and a
# plain -type f silently skips those.
mapfile -d '' FILES < <(find -L "$WALLDIR" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \) -print0)

# CI shards the bulk run across runners: WALLCUT_SHARD=i/N keeps only the
# files whose index is i mod N. Unset runs everything (the laptop path,
# one wallpaper at a time via set-wallpaper).
if [[ -n "${WALLCUT_SHARD:-}" ]]; then
    shard_i="${WALLCUT_SHARD%/*}"; shard_n="${WALLCUT_SHARD#*/}"
    kept=()
    idx=0
    for f in "${FILES[@]}"; do
        if (( idx % shard_n == shard_i )); then kept+=("$f"); fi
        idx=$((idx + 1))
    done
    FILES=("${kept[@]}")
fi

count=0
for file in "${FILES[@]}"; do
    gen "$file" &
    count=$((count + 1))
    if (( count % JOBS == 0 )); then wait; fi
done

wait
echo "done — $count wallpapers checked, assets in $OUTDIR"
