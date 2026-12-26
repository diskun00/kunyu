#!/bin/zsh
# Publish Kunyu as a GitHub release (tag v<version from Info.plist>, notes from RELEASE_NOTES.md).
#   ./release.sh                build first, then publish
#   ./release.sh Kunyu.zip      publish an app that is already built and zipped (used by CI)
set -euo pipefail
cd "${0:A:h}"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
ZIP="${1:-}"
if [[ -z "$ZIP" ]]; then
  ZIP=build/Kunyu.zip
  ./build.sh --build-only
  rm -f "$ZIP"
  ditto -c -k --keepParent build/Kunyu.app "$ZIP"
fi
gh release create "v$VERSION" "$ZIP" --target "$(git rev-parse HEAD)" --title "Kunyu $VERSION" --notes-file RELEASE_NOTES.md
