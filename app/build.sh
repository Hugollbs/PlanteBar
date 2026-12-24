#!/usr/bin/env bash
# Compile PlanteBar et assemble PlanteBar.app (barre de menus, sans icône dans le Dock).
set -euo pipefail
cd "$(dirname "$0")"

# Un schéma faux ou en retard ne doit pas partir dans l'app. Ce contrôle et le script de
# déploiement vivent dans le dépôt de la configuration du serveur : absents ici, on s'en passe.
if [ -x ../../verifie-architecture ]; then ../../verifie-architecture; fi

swift build -c release
APP="build/PlanteBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/PlanteBar" "$APP/Contents/MacOS/PlanteBar"
if [ -f ../../deploie-plante ]; then cp ../../deploie-plante "$APP/Contents/Resources/"; fi
cp ../architecture.json "$APP/Contents/Resources/architecture.json"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>CFBundleLocalizations</key><array><string>fr</string></array>
  <key>CFBundleName</key><string>PlanteBar</string>
  <key>CFBundleIdentifier</key><string>local.plantebar</string>
  <key>CFBundleExecutable</key><string>PlanteBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
xattr -cr "$APP"
codesign --force --sign - "$APP"
echo "$APP"
