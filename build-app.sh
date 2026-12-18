#!/bin/bash
# Construit build/Setal.app (signature ad hoc).
#   ./build-app.sh            → build/Setal.app
#   ./build-app.sh --install  → copie aussi dans ~/Applications
#   ./build-app.sh --store    → édition Mac App Store (bac à sable), voir plus bas
#
# Signature : ad hoc par défaut. Avec SIGN_IDENTITY (par ex.
# "Developer ID Application: Nom (TEAMID)"), signature Developer ID avec le
# hardened runtime et un horodatage, prête pour Scripts/notarize.sh.
#
# Édition Mac App Store (--store) : signée avec le bac à sable
# (Resources/Setal-AppStore.entitlements). Ad hoc par défaut, pour l'essayer
# en local. Pour l'envoyer à Apple :
#   STORE_IDENTITY="Apple Distribution: Nom (TEAMID)"
#   STORE_PROFILE=chemin/vers/profil.provisionprofile    (type Mac App Store)
#   STORE_INSTALLER="3rd Party Mac Developer Installer: Nom (TEAMID)"
# produisent dist/Setal-<version>.pkg, prêt pour Scripts/upload-app-store.sh.
set -euo pipefail
cd "$(dirname "$0")"

STORE=0
INSTALL=0
for argument in "$@"; do
  case "$argument" in
    --store) STORE=1 ;;
    --install) INSTALL=1 ;;
    *) echo "Option inconnue : $argument"; exit 1 ;;
  esac
done

APP="build/Setal.app"
# Binaire universel : Apple Silicon et Intel.
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/Setal"

if [ ! -f build/AppIcon.icns ]; then
  swift Scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Setal"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$APP/Contents/Resources"
# Le français est la langue source : pas de fichier compilé, mais le dossier
# doit exister pour que macOS le propose.
mkdir -p "$APP/Contents/Resources/fr.lproj"
if [ "$STORE" = 1 ]; then
  ENTITLEMENTS="build/Setal-AppStore.entitlements"
  cp Resources/Setal-AppStore.entitlements "$ENTITLEMENTS"
  if [ -n "${STORE_PROFILE:-}" ]; then
    cp "$STORE_PROFILE" "$APP/Contents/embedded.provisionprofile"
    # Identifiants d'app et d'équipe exigés par le profil.
    security cms -D -i "$STORE_PROFILE" > build/profile.plist
    for key in com.apple.application-identifier com.apple.developer.team-identifier; do
      value="$(/usr/libexec/PlistBuddy -c "Print :Entitlements:$key" build/profile.plist)"
      /usr/libexec/PlistBuddy -c "Add :$key string $value" "$ENTITLEMENTS"
    done
  fi
  codesign --force --options runtime --entitlements "$ENTITLEMENTS" \
    --sign "${STORE_IDENTITY:--}" $([ -n "${STORE_IDENTITY:-}" ] && echo --timestamp) "$APP"
  codesign --verify --strict --verbose=2 "$APP"
  if [ -n "${STORE_INSTALLER:-}" ]; then
    VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
    mkdir -p dist
    productbuild --component "$APP" /Applications --sign "$STORE_INSTALLER" "dist/Setal-$VERSION.pkg"
    echo "✓ dist/Setal-$VERSION.pkg"
  fi
elif [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --strict --verbose=2 "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "✓ $APP"

if [ "$INSTALL" = 1 ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Setal.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "✓ installée dans ~/Applications/Setal.app"
fi
