#!/bin/zsh
# Compila ArqPad per il Mac e crea il DMG accanto alla cartella del codice.
#   ./dmg.sh            ArqPad.dmg firmato con il certificato di local.env (se c'è)
#   ./dmg.sh --anonimo  ArqPad-pubblico.dmg con firma generica; si ferma se trova dati personali
set -e -o pipefail
cd "${0:A:h}"
[[ -f local.env ]] && source ./local.env
[[ -n "$DEVELOPER_DIR" ]] && export DEVELOPER_DIR
SIGN="${MAC_SIGN_IDENTITY:--}"; TEAM="$DEVELOPMENT_TEAM"; OUT="${0:A:h:h}/ArqPad.dmg"
if [[ "$1" == --anonimo ]]; then SIGN="-"; TEAM=""; OUT="${0:A:h:h}/ArqPad-pubblico.dmg"; fi
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
xcodegen generate -q
xcodebuild -project Quaderno.xcodeproj -scheme Quaderno -configuration Release -derivedDataPath "$TMP/build" \
  -destination 'generic/platform=macOS' CODE_SIGN_IDENTITY="$SIGN" DEVELOPMENT_TEAM="$TEAM" build | grep -E "error:|BUILD"
BUILT="$TMP/build/Build/Products/Release/ArqPad.app"
mkdir "$TMP/dmg"; APP="$TMP/dmg/ArqPad.app"
ditto --noextattr --noacl "$BUILT" "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$BUILT" 2>/dev/null || true

# Nome utente, disco, Team ID, certificato ed email non devono comparire in nessun file.
check() {
  local w found=0
  for w in "/Users/" "/Volumes/" "/private/var/folders" "$USER" "$(id -F)" "$DEVELOPMENT_TEAM" "$MAC_SIGN_IDENTITY" "$IPAD_ID" \
           "Apple Development" "$(git config --global user.email || true)"; do
    [[ -n "$w" ]] || continue
    if grep -rlaiF -- "$w" "$1" > "$TMP/hits"; then
      found=1; echo "Dato personale trovato in:" >&2; sed "s|$TMP/dmg/||" "$TMP/hits" >&2
    fi
  done
  return $found
}
if [[ "$1" == --anonimo ]]; then
  strip -S -x "$APP/Contents/MacOS/ArqPad" 2>/dev/null
  # Prima le estensioni (Condividi e widget), poi l'app che le contiene.
  for EXT in "$APP"/Contents/PlugIns/*.appex; do
    strip -S -x "$EXT"/Contents/MacOS/* 2>/dev/null
    codesign --force --options runtime --timestamp=none --entitlements Support/Estensione.entitlements --sign - "$EXT" 2>/dev/null
  done
  codesign --force --options runtime --timestamp=none --entitlements Support/Quaderno.entitlements --sign - "$APP" 2>/dev/null
  check "$APP" || { echo "DMG non creato." >&2; exit 1; }
fi
codesign --verify --deep --strict "$APP"
ln -s /Applications "$TMP/dmg/Applicazioni"
hdiutil create -volname ArqPad -srcfolder "$TMP/dmg" -ov -format UDZO "$OUT" >/dev/null
echo "DMG: $OUT"
