#!/bin/bash
# Publica uma nova versão do Truefinder.
#
#   ./scripts/release.sh 1.0.1 "Novidades desta versão"
#
# O que faz:
#   1. Compila em Release com a versão informada.
#   2. Assina com o certificado Developer ID (conta CARRO APP).
#   3. Envia para a notarização da Apple e grampeia o ticket.
#   4. Gera o .zip e o appcast.xml assinados com a chave do Sparkle.
#   5. Publica os instaladores no repositório público lrebitte/Truefinder-releases (só arquivos:
#      downloads/*.dmg, updates/appcast.xml + .zip, latest.json). O site e os apps leem de lá.
#      Em até 1 hora, os Macs com o app recebem o aviso de atualização. Não precisa mexer no Replit.
#
#   BRIDGE_GITHUB=1 também publica no GitHub Releases (só para levar quem tem 1.0.0/1.0.1 ao novo endereço).
set -euo pipefail

VERSION="${1:-}"
NOTES="${2:-Melhorias e correções.}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Uso: ./scripts/release.sh <versão no formato 1.2.3> [\"notas da versão\"]" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source Config/release.env

BUILD_NUMBER="$(date +%Y%m%d%H%M)"   # sempre crescente: o Sparkle compara este número
WORK="$ROOT/build/release"
ARCHIVE="$WORK/Truefinder.xcarchive"
EXPORT="$WORK/export"
DIST="$ROOT/releases"                 # guarda os .zip e o appcast.xml (não vai para o Git)
ZIP_NAME="Truefinder-$VERSION.zip"
SITE="$ROOT/site"                      # site para subir no Replit (truefinder.app)
SITE_URL="https://truefinder.app"
TAG="v$VERSION"

fail() { echo "❌ $*" >&2; exit 1; }
step() { echo; echo "▶ $*"; }

# ---------- Verificações ----------
step "Verificando pré-requisitos"
# Sem TEAM_ID configurado, usa o time "CARRO APP" da conta adicionada no Xcode.
if [[ "$TEAM_ID" == "PREENCHER" || -z "$TEAM_ID" ]]; then
  TEAM_ID="$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null \
    | awk '/teamID/ {gsub(/[";]/,"",$3); id=$3} /teamName/ && tolower($0) ~ /carro/ {print id; exit}')"
  # (o teamID vem antes do teamName em cada bloco)
fi
[[ -n "$TEAM_ID" ]] || fail "Time da CARRO APP não encontrado. Adicione a conta Apple do time em Xcode → Settings → Accounts (veja RELEASE.md)."
echo "   Time: $TEAM_ID"
# Assinatura: certificado Developer ID local, se existir; senão, assinatura gerenciada pelo Xcode (nuvem).
if security find-identity -v -p codesigning | grep -q "Developer ID Application.*($TEAM_ID)"; then
  SIGNING_STYLE="manual"
else
  SIGNING_STYLE="automatic"
fi
# Notarização: perfil do notarytool, se existir; senão, pelo próprio Xcode com a conta logada.
if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  NOTARIZE_WITH="notarytool"
else
  NOTARIZE_WITH="xcode"
fi
echo "   Assinatura: $SIGNING_STYLE — Notarização: $NOTARIZE_WITH"
if [[ "${BRIDGE_GITHUB:-0}" == "1" ]]; then
  gh auth status >/dev/null 2>&1 || fail "GitHub CLI não está logado (gh auth login)."
  gh release view "$TAG" --repo "$RELEASES_REPO" >/dev/null 2>&1 && fail "A versão $TAG já foi publicada no GitHub."
fi
DL_REPO_DIR="${DL_REPO_DIR:-$HOME/Developer/Truefinder-releases}"
DL_BASE="${DL_BASE:-https://raw.githubusercontent.com/$RELEASES_REPO/main}"
[[ -d "$DL_REPO_DIR/.git" ]] || git clone -q "https://github.com/$RELEASES_REPO.git" "$DL_REPO_DIR"
git -C "$DL_REPO_DIR" pull -q --rebase
[[ -f "$DL_REPO_DIR/updates/Truefinder-$VERSION.zip" ]] && fail "A versão $VERSION já foi publicada."
mkdir -p "$DL_REPO_DIR/downloads" "$DL_REPO_DIR/updates"

SPARKLE_BIN="$(find "$ROOT/build/SourcePackages/artifacts" -path '*Sparkle/bin' -type d 2>/dev/null | head -1)"
if [[ -z "$SPARKLE_BIN" ]]; then
  xcodebuild -resolvePackageDependencies -project "Truefinder.xcodeproj" -scheme "Truefinder" -derivedDataPath build >/dev/null
  SPARKLE_BIN="$(find "$ROOT/build/SourcePackages/artifacts" -path '*Sparkle/bin' -type d | head -1)"
fi
"$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -p >/dev/null 2>&1 \
  || fail "Chave do Sparkle ('$SPARKLE_ACCOUNT') não encontrada no Keychain."

APP="$EXPORT/Truefinder.app"
# RESUME=1: reaproveita o app já assinado e notarizado (ex.: se algo falhou depois da notarização).
if [[ "${RESUME:-0}" == "1" && -d "$APP" ]] && xcrun stapler validate "$APP" >/dev/null 2>&1; then
  BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
  BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
  [[ "$BUILT_VERSION" == "$VERSION" ]] || fail "O app pronto é a versão $BUILT_VERSION, não $VERSION."
  step "Retomando com o app já notarizado ($VERSION, build $BUILD_NUMBER)"
  mkdir -p "$DIST"
else
# ---------- 1. Compilar ----------
step "Compilando Truefinder $VERSION (build $BUILD_NUMBER)"
rm -rf "$WORK" && mkdir -p "$WORK" "$DIST"
xcodebuild archive \
  -project "Truefinder.xcodeproj" -scheme "Truefinder" -configuration Release \
  -derivedDataPath build -archivePath "$ARCHIVE" -destination 'generic/platform=macOS' \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" \
  OTHER_CODE_SIGN_FLAGS="--timestamp" -allowProvisioningUpdates \
  | grep -E "error:|ARCHIVE (SUCCEEDED|FAILED)" || true
[[ -d "$ARCHIVE" ]] || fail "Falha ao compilar."

# ---------- 2 e 3. Assinar com Developer ID e notarizar ----------
APP="$EXPORT/Truefinder.app"
export_options() {  # $1 = destination (export | upload)
  cat > "$WORK/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>$SIGNING_STYLE</string>
  <key>destination</key><string>$1</string>
$( [[ "$SIGNING_STYLE" == "manual" ]] && echo "  <key>signingCertificate</key><string>Developer ID Application</string>" )
</dict></plist>
PLIST
}

if [[ "$NOTARIZE_WITH" == "xcode" ]]; then
  step "Assinando com Developer ID e enviando para a notarização da Apple (pelo Xcode)"
  export_options upload
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
    -exportOptionsPlist "$WORK/ExportOptions.plist" -allowProvisioningUpdates \
    | grep -E "error:|EXPORT (SUCCEEDED|FAILED)|Upload" || true
  step "Aguardando a Apple aprovar (costuma levar de 2 a 15 minutos)"
  for i in $(seq 1 90); do
    if xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$EXPORT" >/dev/null 2>&1 && [[ -d "$APP" ]]; then
      break
    fi
    sleep 20
    printf "."
  done
  echo
  [[ -d "$APP" ]] || fail "A notarização não terminou a tempo. Veja o status no Xcode → Organizer → Truefinder."
else
  step "Assinando com Developer ID"
  export_options export
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
    -exportOptionsPlist "$WORK/ExportOptions.plist" -allowProvisioningUpdates \
    | grep -E "error:|EXPORT (SUCCEEDED|FAILED)" || true
  [[ -d "$APP" ]] || fail "Falha ao assinar/exportar."
  step "Enviando para a notarização da Apple (leva alguns minutos)"
  ditto -c -k --keepParent "$APP" "$WORK/notarize.zip"
  xcrun notarytool submit "$WORK/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$WORK/notary.log"
  grep -q "status: Accepted" "$WORK/notary.log" || fail "A Apple recusou a notarização. Veja: xcrun notarytool log <id> --keychain-profile $NOTARY_PROFILE"
  xcrun stapler staple "$APP"
fi
fi # fim do bloco compilar/assinar/notarizar
codesign --verify --deep --strict "$APP" || fail "Assinatura inválida."
SIGN_INFO="$(codesign -dv --verbose=2 "$APP" 2>&1 || true)"
[[ "$SIGN_INFO" == *"Authority=Developer ID Application"* ]] || fail "O app não foi assinado com Developer ID."
spctl --assess --type execute "$APP" || fail "O Gatekeeper não aceitou o app."

# ---------- 4a. Instalador .dmg (para as pessoas baixarem) ----------
step "Gerando o instalador .dmg"
DMG="$WORK/Truefinder-$VERSION.dmg"   # fora de releases/ para não entrar no appcast
DMG_IDENTITY=""
[[ "$SIGNING_STYLE" == "manual" ]] && DMG_IDENTITY="Developer ID Application"
"$ROOT/scripts/make-dmg.sh" "$APP" "$DMG" "$DMG_IDENTITY"
if [[ "$NOTARIZE_WITH" == "notarytool" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$WORK/notary-dmg.log"
  grep -q "status: Accepted" "$WORK/notary-dmg.log" && xcrun stapler staple "$DMG" \
    || echo "   ⚠️ O .dmg não foi notarizado (o app dentro dele está notarizado e abre normalmente)."
else
  echo "   O app dentro do .dmg está assinado e notarizado; o macOS o aceita ao abrir."
fi

# ---------- 4b. Pacote de atualização + appcast ----------
step "Gerando pacote e appcast"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/$ZIP_NAME"
# Notas da versão (aparecem no aviso de atualização)
NOTES_HTML="$(
  echo "<h2>Truefinder $VERSION</h2>"
  echo "<ul>"
  printf '%s\n' "$NOTES" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/^/<li>/' -e 's/$/<\/li>/'
  echo "</ul>"
)"

# ---------- 5. Repositório público de downloads (lido pelo site e pelos apps) ----------
step "Publicando os instaladores em github.com/$RELEASES_REPO"
cp "$DMG" "$DL_REPO_DIR/downloads/Truefinder-$VERSION.dmg"
cp "$DMG" "$DL_REPO_DIR/downloads/Truefinder.dmg"           # link fixo: sempre a última versão
cp "$DIST/$ZIP_NAME" "$DL_REPO_DIR/updates/$ZIP_NAME"
printf '%s\n' "$NOTES_HTML" > "$DL_REPO_DIR/updates/Truefinder-$VERSION.html"
"$SPARKLE_BIN/generate_appcast" "$DL_REPO_DIR/updates" \
  --account "$SPARKLE_ACCOUNT" \
  --download-url-prefix "$DL_BASE/updates/" \
  --embed-release-notes
grep -q "$BUILD_NUMBER" "$DL_REPO_DIR/updates/appcast.xml" || fail "appcast.xml não contém a versão nova."
cat > "$DL_REPO_DIR/latest.json" <<JSON
{
 "version": "$VERSION",
 "build": "$BUILD_NUMBER",
 "date": "$(date +%Y-%m-%d)",
 "dmg": "$DL_BASE/downloads/Truefinder-$VERSION.dmg",
 "latest": "$DL_BASE/downloads/Truefinder.dmg"
}
JSON
( cd "$DL_REPO_DIR" && git add -A && git commit -q -m "Truefinder $VERSION" && git push -q )

# ---------- 6. (opcional) ponte pelo GitHub para quem tem 1.0.0/1.0.1 ----------
if [[ "${BRIDGE_GITHUB:-0}" == "1" ]]; then
  step "Publicando $TAG também no GitHub (ponte para versões antigas)"
  printf '%s\n' "$NOTES_HTML" > "$DIST/Truefinder-$VERSION.html"
  gh release download --repo "$RELEASES_REPO" --pattern appcast.xml --dir "$DIST" --clobber 2>/dev/null || true
  "$SPARKLE_BIN/generate_appcast" "$DIST" --account "$SPARKLE_ACCOUNT" \
    --download-url-prefix "https://github.com/$RELEASES_REPO/releases/download/$TAG/" --embed-release-notes
  gh release create "$TAG" "$DMG" "$DIST/$ZIP_NAME" "$DIST/appcast.xml" \
    --repo "$RELEASES_REPO" --title "Truefinder $VERSION" --notes "$NOTES" --latest
fi
git tag -f "$TAG" >/dev/null 2>&1 || true

echo
echo "✅ Truefinder $VERSION pronto."
echo "   Download: $DL_BASE/downloads/Truefinder.dmg"
echo "   O site (truefinder.app) já mostra a versão nova sozinho — não precisa mexer no Replit."
echo "   Em até 1 hora, os apps instalados recebem o aviso de atualização."
