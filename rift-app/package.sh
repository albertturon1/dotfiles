#!/bin/bash
set -euo pipefail

[[ $# == 2 || $# == 3 ]] || { echo 'Usage: package.sh <binary-directory> <new-app-path> [revision]' >&2; exit 2; }
source_dir="$1"
app="$2"
revision="${3:-}"
signer="${RIFT_SIGN_IDENTITY:--}"
template="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/Info.plist"

[[ ! -e "$app" && ! -L "$app" ]] || { echo "App already exists at $app" >&2; exit 1; }
for binary in rift-fork rift-cli; do
    [[ -s "$source_dir/$binary" && -x "$source_dir/$binary" ]] || {
        echo "Missing executable: $source_dir/$binary" >&2
        exit 1
    }
done

mkdir -p "$app/Contents/MacOS"
install -m 755 "$source_dir/rift-fork" "$app/Contents/MacOS/rift"
install -m 755 "$source_dir/rift-cli" "$app/Contents/MacOS/rift-cli"
cp "$template" "$app/Contents/Info.plist"
if [[ -n "$revision" ]]; then
    [[ "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || { echo 'Invalid Rift source revision' >&2; exit 1; }
    /usr/libexec/PlistBuddy -c "Add :RiftBuildRevision string $revision" "$app/Contents/Info.plist"
fi

sign_options=(--timestamp=none)
if [[ "$signer" != - ]]; then sign_options=(--options runtime --timestamp); fi
/usr/bin/codesign --force --sign "$signer" "${sign_options[@]}" "$app/Contents/MacOS/rift-cli"
/usr/bin/codesign --force --sign "$signer" "${sign_options[@]}" "$app"
/usr/bin/codesign --verify --deep --strict "$app"
