#!/usr/bin/env bash
# Compila o Downtify para o simulador de iPhone e abre o app lá.
# Uso: ./scripts/run-simulator.sh            (usa um iPhone disponível)
#      ./scripts/run-simulator.sh "iPhone 16 Pro"
set -euo pipefail
cd "$(dirname "$0")/.."

# O simulador só existe no Xcode completo (as "Command Line Tools" sozinhas não bastam).
if [ -d "/Applications/Xcode.app" ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
elif ! xcode-select -p 2>/dev/null | grep -q "Xcode"; then
  echo "Xcode não encontrado. Instale o Xcode pela App Store (gratuito, ~10 GB), abra-o uma vez"
  echo "para aceitar a licença e baixar o iOS Simulator, e rode este script de novo."
  exit 1
fi
xcrun --find simctl >/dev/null 2>&1 || { echo "Abra o Xcode > Settings > Components/Platforms e baixe o iOS Simulator."; exit 1; }
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate

WANT="${1:-iPhone 18 Pro}"
pick() { xcrun simctl list devices available | grep -m1 -E "$1" | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/'; }
UDID="$(pick "^ *$WANT \\(" || true)"
[ -n "$UDID" ] || UDID="$(pick "iPhone [0-9]+ Pro \\(" || true)"
[ -n "$UDID" ] || UDID="$(pick "iPhone [0-9]+ \\(" || true)"
[ -n "$UDID" ] || UDID="$(pick "iPhone" || true)"
[ -n "$UDID" ] || { echo "Nenhum simulador de iPhone encontrado. Xcode > Settings > Platforms: baixe o iOS."; exit 1; }
echo "Simulador: $UDID"

xcrun simctl shutdown all 2>/dev/null || true
xcrun simctl boot "$UDID" 2>/dev/null || true
DEV="${DEVELOPER_DIR:-$(xcode-select -p)}"
# O Simulator muda de lugar entre versões do Xcode: procura dentro do Xcode, depois pelo identificador do app.
SIM_APP="$(find "$DEV/.." "$DEV/Applications" /Applications/Xcode*.app -maxdepth 6 -name Simulator.app 2>/dev/null | head -1 || true)"
if [ -n "$SIM_APP" ]; then
  open "$SIM_APP"
elif open -b com.apple.iphonesimulator 2>/dev/null || open -a "Device Hub" 2>/dev/null; then
  :
else
  echo "Aviso: não achei o app Simulator para abrir. O app será instalado no simulador mesmo assim;"
  echo "abra o Simulator pelo Xcode (menu Xcode > Open Developer Tool > Simulator) para ver."
fi

mkdir -p build
if ! xcodebuild -project Downtify.xcodeproj -scheme Downtify -configuration Debug \
  -sdk iphonesimulator -destination "id=$UDID" -derivedDataPath build/sim build > build/build.log 2>&1; then
  echo ""
  echo "=== A COMPILAÇÃO FALHOU. Erros (copie e cole isto no chat): ==="
  grep -E "error:" build/build.log | sed -E 's#/.*/downtify-ios/##' | sort -u
  echo "=== (log completo em build/build.log) ==="
  exit 1
fi

APP="build/sim/Build/Products/Debug-iphonesimulator/Downtify.app"
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" com.lorena.downtify
echo "App aberto no simulador."
