#!/bin/zsh
# Compila ArqPad per l'iPad, la installa e la apre. Uso: ./ipad.sh
# La cartella ".noindex" non è vista da Spotlight: sul Mac resta visibile solo l'ArqPad del Mac.
# Il numero di build cambia ogni volta, così iPadOS aggiorna anche l'icona (chiara, scura e vetro).
set -e -o pipefail
cd "${0:A:h}"
[[ -f local.env ]] && source ./local.env
[[ -n "$DEVELOPER_DIR" ]] && export DEVELOPER_DIR
D="${1:-$IPAD_ID}"
[[ -n "$D" && -n "$DEVELOPMENT_TEAM" ]] || { echo "Scrivi DEVELOPMENT_TEAM e IPAD_ID in local.env (vedi local.env.example)." >&2; exit 1; }
OUT="build-ipad.noindex"
APP="$OUT/Build/Products/Release-iphoneos/ArqPad.app"
xcodegen generate -q
xcodebuild -project Quaderno.xcodeproj -scheme QuadernoPad -configuration Release -derivedDataPath "$OUT" \
  -destination "generic/platform=iOS" -allowProvisioningUpdates DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CURRENT_PROJECT_VERSION="$(date +%Y%m%d.%H%M)" build \
  | grep -E "error:|BUILD"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$APP" 2>/dev/null || true
xcrun devicectl device install app --device "$D" "$APP" | grep -iE "installed|error"
xcrun devicectl device process launch --terminate-existing --device "$D" com.personal.quaderno.ipad | tail -1
