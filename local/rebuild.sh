#!/bin/zsh
# Build VoiceInk, sign it with the fixed local certificate and install it.
#   local/rebuild.sh              build, sign, install
#   local/rebuild.sh --sign-only  sign and install the last build without rebuilding
set -e
IDENTITY="VoiceInk Local Signing"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
BUILT="$HOME/Downloads/VoiceInk.app"

"$REPO/local/make-signing-cert.sh"
"$REPO/local/test.sh"
if [[ "$1" != "--sign-only" ]]; then
  (cd "$REPO" && make local)
fi
codesign --force --deep --preserve-metadata=entitlements,identifier,flags -s "$IDENTITY" "$BUILT"
codesign --verify --deep --strict "$BUILT"
osascript -e 'quit app "VoiceInk"' || true
sleep 2
rm -rf /Applications/VoiceInk.app
ditto "$BUILT" /Applications/VoiceInk.app
open /Applications/VoiceInk.app
echo "Installed. Signed by: $(codesign -dvv /Applications/VoiceInk.app 2>&1 | sed -n 's/^Authority=//p')"
