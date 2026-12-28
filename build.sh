#!/bin/zsh
set -euo pipefail

cd -- "${0:A:h}"
swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
staging_dir="$(mktemp -d "$PWD/.build/edgeglide-app.XXXXXX")"
app="$staging_dir/EdgeGlide.app"
trap 'rm -rf -- "$staging_dir"' EXIT
mkdir -p "$app/Contents/MacOS"
install -m 755 "$bin_dir/EdgeGlide" "$app/Contents/MacOS/EdgeGlide"
install -m 644 Info.plist "$app/Contents/Info.plist"
codesign --force --sign "${EDGEGLIDE_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
if [[ -d EdgeGlide.app/Contents ]]; then
    # Keep the bundle directory so existing Finder and Login Items references survive an update.
    mv EdgeGlide.app/Contents "$staging_dir/PreviousContents"
    if ! mv "$app/Contents" EdgeGlide.app/Contents || ! codesign --verify --strict EdgeGlide.app; then
        if [[ -d EdgeGlide.app/Contents ]]; then
            mv EdgeGlide.app/Contents "$staging_dir/FailedContents"
        fi
        mv "$staging_dir/PreviousContents" EdgeGlide.app/Contents
        exit 1
    fi
else
    mv "$app" EdgeGlide.app
fi
print -r -- "$PWD/EdgeGlide.app"
