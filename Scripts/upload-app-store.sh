#!/bin/bash
# Valide puis envoie dist/Setal-<version>.pkg (build-app.sh --store) à App Store Connect.
# L'envoi ne soumet rien à la review : la build apparaît dans App Store Connect.
#
# Clé API App Store Connect (.p8) :
#   ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(plutil -extract CFBundleShortVersionString raw build/Setal.app/Contents/Info.plist)}"
PKG="dist/Setal-${VERSION}.pkg"
[ -f "$PKG" ] || { echo "✗ $PKG introuvable : lancer build-app.sh --store avec STORE_INSTALLER"; exit 1; }

# altool cherche la clé AuthKey_<id>.p8 dans API_PRIVATE_KEYS_DIR.
export API_PRIVATE_KEYS_DIR="$(dirname "$ASC_KEY_PATH")"
AUTH=(--apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID")
xcrun altool --validate-app -f "$PKG" -t macos "${AUTH[@]}"
xcrun altool --upload-app -f "$PKG" -t macos "${AUTH[@]}"
echo "✓ $PKG envoyé : la build apparaît dans App Store Connect après traitement."
