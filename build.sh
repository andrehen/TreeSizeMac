#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
output="$PWD/build/Release"
app="$output/TreeSizeMac.app"

if ! xcodebuild -version >/dev/null 2>&1; then
    echo "É necessário instalar o Xcode completo e selecioná-lo em Xcode > Settings > Locations > Command Line Tools." >&2
    exit 1
fi

echo "Compilando TreeSizeMac em Release para uso local…"
xcodebuild \
    -project TreeSizeMac.xcodeproj \
    -scheme TreeSizeMac \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$PWD/build/DerivedData" \
    CONFIGURATION_BUILD_DIR="$output" \
    CODE_SIGN_IDENTITY=- \
    build

codesign --verify --strict "$app"
printf '\nAplicativo pronto em %s\n' "$app"
