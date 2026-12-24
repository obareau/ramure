#!/bin/bash
# Ramure — construit Ramure.app avec les seuls Command Line Tools.
#   bash build_app.sh            → build/Ramure.app
#   bash build_app.sh --install  → copie aussi dans ~/Applications
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/build"; APP="$BUILD/Ramure.app"; VERSION="1.12.1"
mkdir -p "$BUILD"

echo "▸ compilation (arm64 + x86_64)"
# Deux compilations en parallèle puis lipo : une passe universelle demanderait Xcode.
# Les bibliothèques de compatibilité Swift ne sont livrées qu'en arm64 ; la part Intel s'en passe.
ARM=(-c release --package-path "$HERE" --arch arm64 --scratch-path "$HERE/.build/arm64")
X86=(-c release --package-path "$HERE" --arch x86_64 --scratch-path "$HERE/.build/x86_64" -Xswiftc -runtime-compatibility-version -Xswiftc none)
swift build "${ARM[@]}" > "$BUILD/arm64.log" 2>&1 & P1=$!
swift build "${X86[@]}" > "$BUILD/x86_64.log" 2>&1 & P2=$!
wait $P1 || { cat "$BUILD/arm64.log"; exit 1; }
wait $P2 || { cat "$BUILD/x86_64.log"; exit 1; }
ARMBIN="$(swift build "${ARM[@]}" --show-bin-path)/Ramure"
X86BIN="$(swift build "${X86[@]}" --show-bin-path)/Ramure"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$ARMBIN" "$X86BIN" -output "$APP/Contents/MacOS/Ramure"
# Les symboles de débogage portent les chemins du Mac qui compile.
strip -S "$APP/Contents/MacOS/Ramure"

echo "▸ icône"
ICONSET="$BUILD/AppIcon.iconset"; rm -rf "$ICONSET"; mkdir -p "$ICONSET"
swiftc -O "$HERE/scripts/make_icon.swift" -o "$BUILD/make_icon"
"$BUILD/make_icon" "$BUILD/icon.png"
for s in 16 32 128 256 512; do
    sips -z $s $s "$BUILD/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$BUILD/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "▸ guide"
python3 "$HERE/scripts/make_guide.py" "$HERE/docs/GUIDE.md" "$APP/Contents/Resources/Guide"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleName</key><string>Ramure</string>
    <key>CFBundleExecutable</key><string>Ramure</string>
    <key>CFBundleIdentifier</key><string>com.robotariis.ramure</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleDevelopmentRegion</key><string>fr</string>
    <key>LSMinimumSystemVersion</key><string>12.3</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>UTExportedTypeDeclarations</key><array><dict>
        <key>UTTypeIdentifier</key><string>com.robotariis.ramure.carte</string>
        <key>UTTypeDescription</key><string>Carte Ramure</string>
        <key>UTTypeConformsTo</key><array><string>public.json</string></array>
        <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>ramure</string></array></dict>
    </dict></array>
    <key>CFBundleDocumentTypes</key><array>
        <dict>
            <key>CFBundleTypeName</key><string>Carte Ramure</string>
            <key>CFBundleTypeRole</key><string>Editor</string>
            <key>LSHandlerRank</key><string>Owner</string>
            <key>NSDocumentClass</key><string>MapDocument</string>
            <key>LSItemContentTypes</key><array><string>com.robotariis.ramure.carte</string></array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key><string>Carte ou plan à importer</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>CFBundleTypeExtensions</key><array><string>mm</string><string>opml</string><string>md</string><string>markdown</string><string>txt</string></array>
        </dict>
    </array>
</dict></plist>
PLIST
codesign --force --sign - "$APP"

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"; rm -rf "$HOME/Applications/Ramure.app"
    cp -R "$APP" "$HOME/Applications/"; echo "✓ installé : ~/Applications/Ramure.app"
fi
echo "✓ $APP"
