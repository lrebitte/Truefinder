#!/bin/bash
# Cria o instalador .dmg do Truefinder: janela com o app, uma seta e o atalho para Aplicativos.
#
#   scripts/make-dmg.sh <Truefinder.app> <saída.dmg> [identidade para assinar o .dmg]
#
# SKIP_LAYOUT=1 pula o ajuste visual da janela (que usa o Finder).
set -euo pipefail
APP="$1"; OUT="$2"; IDENTITY="${3:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VOL="Truefinder"
WORK="$(mktemp -d)"
MOUNT=""
cleanup() { [[ -n "$MOUNT" ]] && hdiutil detach "$MOUNT" -force -quiet 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT

[[ -d "$APP" ]] || { echo "❌ App não encontrado: $APP" >&2; exit 1; }

# 1. Conteúdo: o app, o atalho para Aplicativos e o fundo
STAGE="$WORK/stage"
mkdir -p "$STAGE/.background"
ditto "$APP" "$STAGE/Truefinder.app"
ln -s /Applications "$STAGE/Aplicativos"
BG="$(swift "$ROOT/scripts/dmg-background.swift" "$STAGE/.background/fundo.png")"
BG_NAME="$(basename "$BG")"

# 2. Imagem gravável para arrumar a janela
SIZE=$(( $(du -sm "$STAGE" | cut -f1) + 30 ))
hdiutil create -srcfolder "$STAGE" -volname "$VOL" -fs HFS+ -format UDRW -size "${SIZE}m" "$WORK/rw.dmg" -quiet
MOUNT="$(hdiutil attach "$WORK/rw.dmg" -readwrite -noverify -noautoopen | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"
DISK_NAME="$(basename "$MOUNT")"

if [[ "${SKIP_LAYOUT:-0}" != "1" ]]; then
  osascript <<APPLESCRIPT || echo "   (layout da janela não aplicado — o .dmg funciona do mesmo jeito)"
tell application "Finder"
  tell disk "$DISK_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to file ".background:$BG_NAME"
    set position of item "Truefinder.app" of container window to {170, 190}
    set position of item "Aplicativos" of container window to {490, 190}
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
fi
chflags hidden "$MOUNT/.background" 2>/dev/null || true
rm -rf "$MOUNT/.fseventsd" 2>/dev/null || true
sync
hdiutil detach "$MOUNT" -quiet
MOUNT=""

# 3. Versão final compactada (somente leitura)
rm -f "$OUT"
hdiutil convert "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT" -quiet
if [[ -n "$IDENTITY" ]]; then
  codesign --sign "$IDENTITY" --timestamp "$OUT"
fi
echo "✅ $(basename "$OUT") — $(du -h "$OUT" | cut -f1)"
