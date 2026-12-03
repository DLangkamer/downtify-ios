#!/usr/bin/env bash
# Compila o app SEM assinatura e empacota em build/Downtify.ipa.
# O SideStore / AltStore / Feather assinam o .ipa com o seu Apple ID na hora de instalar.
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null || { echo "Instale o XcodeGen: brew install xcodegen"; exit 1; }
xcodegen generate

rm -rf build
xcodebuild \
  -project Downtify.xcodeproj \
  -scheme Downtify \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/derived \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build

APP="build/derived/Build/Products/Release-iphoneos/Downtify.app"
[ -d "$APP" ] || { echo "Não achei $APP"; exit 1; }

mkdir -p build/Payload
cp -R "$APP" build/Payload/
(cd build && zip -qry Downtify.ipa Payload)
rm -rf build/Payload
echo "Pronto: build/Downtify.ipa"
