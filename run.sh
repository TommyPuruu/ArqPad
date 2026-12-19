#!/bin/zsh
# Compila (Release) e avvia ArqPad sul Mac.
set -e -o pipefail
cd "${0:A:h}"
[[ -f local.env ]] && source ./local.env
[[ -n "$DEVELOPER_DIR" ]] && export DEVELOPER_DIR
xcodegen generate -q
xcodebuild -project Quaderno.xcodeproj -scheme Quaderno -configuration Release -derivedDataPath build \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY="${MAC_SIGN_IDENTITY:--}" DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" build | grep -E "error:|BUILD"
pkill -x ArqPad || true
open build/Build/Products/Release/ArqPad.app
