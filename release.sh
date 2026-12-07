#!/bin/zsh
# Builds a Developer ID-signed, notarized MultiClaudeBar.app and publishes it as a GitHub release.
# Usage: ./release.sh 1.0
# One-time setup: a "Developer ID Application" certificate in the keychain, and
#   xcrun notarytool store-credentials multiclaudebar-notary --apple-id <id> --team-id <team>
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:?usage: ./release.sh <version>}"
PROFILE="${NOTARY_PROFILE:-multiclaudebar-notary}"
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
[[ -n "$SIGN_IDENTITY" ]] || { echo "No Developer ID Application certificate found" >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Working tree not clean" >&2; exit 1; }

echo "Signing with: $SIGN_IDENTITY"
SIGN_IDENTITY="$SIGN_IDENTITY" VERSION="$VERSION" ./build.sh --no-install

APP="build/MultiClaudeBar.app"
ZIP="build/MultiClaudeBar-$VERSION.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
rm "$ZIP" && ditto -c -k --keepParent "$APP" "$ZIP"
spctl --assess --type execute --verbose "$APP"

git tag "v$VERSION"
git push origin "v$VERSION"
gh release create "v$VERSION" "$ZIP" --title "MultiClaudeBar $VERSION" --generate-notes

# Point the Homebrew cask at the new release.
TAP_REPO="skoroapps-hq/homebrew-tap"
CASK="Casks/multiclaudebar.rb"
SHA256="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
FILE_SHA="$(gh api "repos/$TAP_REPO/contents/$CASK" --jq .sha)"
NEW_CONTENT="$(gh api "repos/$TAP_REPO/contents/$CASK" --jq .content | base64 -d \
  | sed -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA256\"/" | base64)"
gh api -X PUT "repos/$TAP_REPO/contents/$CASK" -f message="multiclaudebar $VERSION" \
  -f content="$NEW_CONTENT" -f sha="$FILE_SHA" --jq .commit.html_url
