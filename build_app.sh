#!/bin/bash
# Tresse — construit Tresse.app (AppKit natif) avec les seuls Command Line Tools.
#   bash build_app.sh            → build/Tresse.app
#   bash build_app.sh --install  → copie aussi dans ~/Applications
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/build"
APP="$BUILD/Tresse.app"
VERSION="0.26.0"

echo "▸ compilation release (arm64 + x86_64)"
# Deux compilations puis lipo : pour viser macOS 12, Swift lie une bibliothèque
# de compatibilité (libswiftCompatibility56) que les Command Line Tools récents
# ne livrent plus qu'en arm64. La part Intel s'en passe : Tresse n'utilise ni
# async/await ni la concurrence Swift, que cette bibliothèque rétro-porte surtout.
ARMFLAGS=(--arch arm64 --scratch-path "$HERE/.build/arm64")
ARM="$(swift build -c release --package-path "$HERE" "${ARMFLAGS[@]}" --show-bin-path)/Tresse"
X86FLAGS=(--arch x86_64 --scratch-path "$HERE/.build/x86_64" -Xswiftc -runtime-compatibility-version -Xswiftc none)
# Chacune a son dossier : elles tournent en même temps.
swift build -c release --package-path "$HERE" "${ARMFLAGS[@]}" --product Tresse & ARMPID=$!
swift build -c release --package-path "$HERE" "${X86FLAGS[@]}" --product Tresse
wait $ARMPID
X86="$(swift build -c release --package-path "$HERE" "${X86FLAGS[@]}" --show-bin-path)/Tresse"
BIN="$BUILD/Tresse-universel"
mkdir -p "$BUILD"
lipo -create "$ARM" "$X86" -output "$BIN"
strip -S "$BIN" 2>/dev/null      # sans les symboles de débogage, qui portent les chemins du Mac de construction

echo "▸ bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Licences" "$APP/Contents/Resources/Sons"
cp "$HERE"/Sons/*.wav "$APP/Contents/Resources/Sons/"
UP="$HERE/Sources/CTresse/upstream"
cp "$HERE/LICENSE" "$APP/Contents/Resources/Licences/LICENSE-Tresse.txt"
cp "$UP/stmlib/LICENSE" "$APP/Contents/Resources/Licences/LICENSE-Mutable-Instruments.txt"
cp "$UP/ORIGINE.txt" "$APP/Contents/Resources/Licences/"
LK="$HERE/Sources/CLink/upstream"
cp "$LK/link/LICENSE.md" "$APP/Contents/Resources/Licences/LICENSE-Ableton-Link.txt"
cp "$LK/link/GNU-GPL-v2.0.md" "$APP/Contents/Resources/Licences/GNU-GPL-v2.0.txt"
cp "$LK/asio/LICENSE_1_0.txt" "$APP/Contents/Resources/Licences/LICENSE-asio.txt"
cp "$LK/ORIGINE.txt" "$APP/Contents/Resources/Licences/ORIGINE-Link.txt"
cp "$BIN" "$APP/Contents/MacOS/Tresse"

echo "▸ icône"
ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
swiftc -O "$HERE/scripts/make_icon.swift" -o "$BUILD/make_icon" 2>/dev/null
"$BUILD/make_icon" "$BUILD/icon_1024.png" >/dev/null
for s in 16 32 128 256 512; do
    sips -z $s $s "$BUILD/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d "$BUILD/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Tresse</string>
    <key>CFBundleDisplayName</key><string>Tresse</string>
    <key>CFBundleExecutable</key><string>Tresse</string>
    <key>CFBundleIdentifier</key><string>com.robotariis.tresse</string>
    <key>CFBundleVersion</key><string>31</string>
    <key>NSMicrophoneUsageDescription</key><string>Pour enregistrer un instrument ou un micro sur une piste, quand tu cliques ÉCOUTER ou PRENDRE.</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>12.3</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleDevelopmentRegion</key><string>fr</string>
    <key>NSHumanReadableCopyright</key><string>App sous GPL v2 ou plus récente, code de Tresse sous MIT. Oscillateurs Plaits : Emilie Gillet. Tresse : Olivier Bareau, Robōtariis.</string>
    <key>NSLocalNetworkUsageDescription</key><string>Ableton Link partage le tempo et la mesure avec les autres apps musicales de ton réseau.</string>
    <key>CFBundleDocumentTypes</key><array><dict>
        <key>CFBundleTypeName</key><string>Projet Tresse</string>
        <key>CFBundleTypeRole</key><string>Editor</string>
        <key>LSItemContentTypes</key><array><string>com.robotariis.tresse.projet</string></array>
    </dict></array>
    <key>UTExportedTypeDeclarations</key><array><dict>
        <key>UTTypeIdentifier</key><string>com.robotariis.tresse.projet</string>
        <key>UTTypeDescription</key><string>Projet Tresse</string>
        <key>UTTypeConformsTo</key><array><string>public.data</string></array>
        <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>tresse</string></array></dict>
    </dict></array>
</dict>
</plist>
PLIST

echo "▸ signature ad-hoc"
codesign --force --deep --sign - "$APP" >/dev/null

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Tresse.app"
    cp -R "$APP" "$HOME/Applications/"
    echo "✓ installé : ~/Applications/Tresse.app"
fi
echo "✓ $APP"
