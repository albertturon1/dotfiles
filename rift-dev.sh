#!/bin/bash
# Rift fork dev helper for vendor/rift (branch dotfiles: ONE commit on upstream, amend instead of adding commits).
# Commands: build | test | update | publish | ship. Build needs a clean fork; publish verifies the archive and draft.
# Usage details live in home/.config/rift/README.md.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FORK_DIR="$DOTFILES_DIR/vendor/rift"
BRANCH="dotfiles"
build_stage=""
trap 'if [[ -n "$build_stage" ]]; then rm -rf -- "$build_stage"; fi' EXIT

source "$DOTFILES_DIR/rift-app/signing.env"

fork() { git -C "$FORK_DIR" "$@"; }

need_branch() {
    [[ "$(fork branch --show-current)" == "$BRANCH" ]] || { echo "vendor/rift is not on the $BRANCH branch (git -C vendor/rift checkout $BRANCH)" >&2; exit 1; }
}

sign_item() {
    local target="$1" identifier="$2"
    local sign_args=(--force --sign "$RIFT_SIGN_IDENTITY" --identifier "$identifier" --timestamp=none)
    if [[ -n "$RIFT_SIGN_KEYCHAIN" ]]; then sign_args+=(--keychain "$RIFT_SIGN_KEYCHAIN"); fi
    /usr/bin/codesign "${sign_args[@]}" "$target"
}

verify_app_bundle() {
    local app="$1" revision="$2" daemon_version cli_version plist="$1/Contents/Info.plist"
    [[ "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || return 1
    [[ -d "$app" && ! -L "$app" && -d "$app/Contents" && ! -L "$app/Contents" ]] || return 1
    [[ -d "$app/Contents/MacOS" && ! -L "$app/Contents/MacOS" ]] || return 1
    [[ -d "$app/Contents/Resources" && ! -L "$app/Contents/Resources" ]] || return 1
    [[ -f "$plist" && ! -L "$plist" ]] || return 1
    [[ -f "$app/Contents/Resources/Rift.icns" && ! -L "$app/Contents/Resources/Rift.icns" ]] || return 1
    [[ -f "$app/Contents/Resources/Assets.car" && ! -L "$app/Contents/Resources/Assets.car" ]] || return 1
    [[ -f "$app/Contents/MacOS/rift" && ! -L "$app/Contents/MacOS/rift" && -x "$app/Contents/MacOS/rift" ]] || return 1
    [[ -f "$app/Contents/MacOS/rift-cli" && ! -L "$app/Contents/MacOS/rift-cli" && -x "$app/Contents/MacOS/rift-cli" ]] || return 1
    [[ -f "$app/Contents/MacOS/rift-swap" && ! -L "$app/Contents/MacOS/rift-swap" && -x "$app/Contents/MacOS/rift-swap" ]] || return 1
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist" 2>/dev/null)" == "$RIFT_APP_BUNDLE_ID" ]] || return 1
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$plist" 2>/dev/null)" == Rift ]] || return 1
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$plist" 2>/dev/null)" == Rift ]] || return 1
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :RiftBuildRevision' "$plist" 2>/dev/null)" == "$revision" ]] || return 1
    /usr/bin/codesign --verify --deep --strict "$app" >/dev/null 2>&1 || return 1
    /usr/bin/codesign --verify --strict -R="$RIFT_APP_REQUIREMENT" "$app" >/dev/null 2>&1 || return 1
    /usr/bin/codesign --verify --strict -R="$RIFT_DAEMON_REQUIREMENT" "$app/Contents/MacOS/rift" >/dev/null 2>&1 || return 1
    /usr/bin/codesign --verify --strict -R="$RIFT_CLI_REQUIREMENT" "$app/Contents/MacOS/rift-cli" >/dev/null 2>&1 || return 1
    /usr/bin/codesign --verify --strict -R="$RIFT_SWAP_REQUIREMENT" "$app/Contents/MacOS/rift-swap" >/dev/null 2>&1 || return 1
    [[ "$(/usr/bin/lipo -archs "$app/Contents/MacOS/rift" 2>/dev/null)" == arm64 ]] || return 1
    [[ "$(/usr/bin/lipo -archs "$app/Contents/MacOS/rift-cli" 2>/dev/null)" == arm64 ]] || return 1
    [[ "$(/usr/bin/lipo -archs "$app/Contents/MacOS/rift-swap" 2>/dev/null)" == arm64 ]] || return 1
    daemon_version="$("$app/Contents/MacOS/rift" --version 2>/dev/null)" || return 1
    cli_version="$("$app/Contents/MacOS/rift-cli" --version 2>/dev/null)" || return 1
    [[ "$daemon_version" =~ ^rift\ ([0-9]+\.[0-9]+\.[0-9]+)\+([0-9a-f]{12})$ ]] || return 1
    [[ "${BASH_REMATCH[2]}" == "${revision:0:12}" ]] || return 1
    [[ "$cli_version" =~ ^rift-cli\ ([0-9]+\.[0-9]+\.[0-9]+)\+([0-9a-f]{12})$ ]] || return 1
    [[ "${BASH_REMATCH[2]}" == "${revision:0:12}" ]] || return 1
    [[ "$cli_version" == "rift-cli ${daemon_version#rift }" ]]
}

build_into() {
    local out="$1" revision="${2:-}" app="$1/Rift Fork.app" plist
    [[ "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || { echo 'rift-dev: build_into needs a full Rift commit revision' >&2; return 1; }
    [[ -n "$RIFT_SIGN_IDENTITY" && "$RIFT_SIGN_IDENTITY" != - ]] || {
        echo 'rift-dev: a persistent signing identity is required (set RIFT_SIGN_IDENTITY; ad hoc signing is not allowed)' >&2
        return 1
    }
    [[ ! -e "$app" && ! -L "$app" ]] || { echo "rift-dev: app already exists at $app" >&2; return 1; }
    (cd "$FORK_DIR" && RIFT_BUILD_REVISION="$revision" cargo build --locked --release --bin rift --bin rift-cli)
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    /usr/bin/install -m 755 "$FORK_DIR/target/release/rift" "$app/Contents/MacOS/rift"
    /usr/bin/install -m 755 "$FORK_DIR/target/release/rift-cli" "$app/Contents/MacOS/rift-cli"
    /usr/bin/clang -O2 -Wall -Wextra -o "$app/Contents/MacOS/rift-swap" "$DOTFILES_DIR/rift-app/swap.c"
    /bin/chmod 755 "$app/Contents/MacOS/rift-swap"
    /usr/bin/ditto "$DOTFILES_DIR/rift-app/Resources" "$app/Contents/Resources"
    /bin/chmod 644 "$app/Contents/Resources"/*
    plist="$app/Contents/Info.plist"
    /usr/bin/install -m 644 "$DOTFILES_DIR/rift-app/Info.plist" "$plist"
    /usr/bin/plutil -replace CFBundleIdentifier -string "$RIFT_APP_BUNDLE_ID" "$plist"
    /usr/libexec/PlistBuddy -c "Add :RiftBuildRevision string $revision" "$plist"
    sign_item "$app/Contents/MacOS/rift-swap" "$RIFT_SWAP_SIGN_ID"
    sign_item "$app/Contents/MacOS/rift-cli" "$RIFT_CLI_SIGN_ID"
    sign_item "$app" "$RIFT_DAEMON_SIGN_ID"
    verify_app_bundle "$app" "$revision" || {
        echo 'rift-dev: the signed app failed verification' >&2
        return 1
    }
}

cmd_build() {
    local revision
    [[ -z "$(fork status --porcelain)" ]] || { echo 'vendor/rift has uncommitted changes: commit or amend them before build' >&2; exit 1; }
    revision="$(fork rev-parse HEAD)"
    build_stage="$(mktemp -d)"
    build_into "$build_stage" "$revision"
    RIFT_APP_SOURCE="$build_stage/Rift Fork.app" RIFT_SOURCE_REVISION="$revision" RIFT_FORCE_INSTALL=1 \
        "$DOTFILES_DIR/rift-install.sh" --update
}

cmd_test() { (cd "$FORK_DIR" && cargo test --lib); }

cmd_update() {
    need_branch
    [[ -z "$(fork status --porcelain)" ]] || { echo 'vendor/rift has uncommitted changes: amend them into the commit first' >&2; exit 1; }
    fork remote get-url upstream >/dev/null 2>&1 || fork remote add upstream https://github.com/acsandmann/rift.git
    fork fetch upstream
    echo "Upstream main is $(fork rev-list --count HEAD..upstream/main) commits ahead of the fork."
    if ! fork rebase upstream/main; then
        echo 'Rebase stopped on a conflict. Fix it, `git -C vendor/rift add <files> && git -C vendor/rift rebase --continue`, then run this again.' >&2
        exit 1
    fi
    cmd_test
    echo 'Rebased and tested. Next: rift-dev.sh build (try it), then rift-dev.sh ship.'
}

check_release_archive() {
    local archive="$1" work="$2" line member
    tar -tvzf "$archive" > "$work/archive.verbose" || return 1
    tar -tzf "$archive" > "$work/archive.names" || return 1
    [[ -s "$work/archive.names" ]] || return 1
    while IFS= read -r line; do
        case "${line:0:1}" in
            -|d) ;;
            *) return 1 ;;
        esac
    done < "$work/archive.verbose"
    while IFS= read -r member; do
        [[ -n "$member" ]] || return 1
        [[ "$member" != /* ]] || return 1
        [[ "$member" == "Rift Fork.app" || "$member" == "Rift Fork.app/" || "$member" == "Rift Fork.app/"* ]] || return 1
        case "/$member/" in */../*|*/./*) return 1 ;; esac
        [[ "$member" != *//* ]] || return 1
    done < "$work/archive.names"
}

verify_release() {
    local url="$1" revision="$2" asset="$3" dir base expected actual
    dir="$(mktemp -d)" || return 1
    base="$url/releases/download/build-${revision:0:12}"
    if ! curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 120 -fsSL -o "$dir/$asset" "$base/$asset"; then
        rm -rf -- "$dir"
        echo "rift-dev: could not download $base/$asset" >&2
        return 1
    fi
    if ! curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 120 -fsSL -o "$dir/$asset.sha256" "$base/$asset.sha256"; then
        rm -rf -- "$dir"
        echo "rift-dev: could not download $base/$asset.sha256" >&2
        return 1
    fi
    expected="$(awk 'NR == 1 { print $1 } END { if (NR != 1) exit 1 }' "$dir/$asset.sha256")" || {
        rm -rf -- "$dir"
        echo 'rift-dev: the release checksum file is malformed' >&2
        return 1
    }
    actual="$(shasum -a 256 "$dir/$asset" | awk '{print $1}')" || { rm -rf -- "$dir"; return 1; }
    if [[ ! "$expected" =~ ^[0-9a-f]{64}$ || "$expected" != "$actual" ]]; then
        rm -rf -- "$dir"
        echo 'rift-dev: the release archive failed its checksum' >&2
        return 1
    fi
    if ! check_release_archive "$dir/$asset" "$dir" || ! mkdir -p "$dir/extract" || ! tar -xzf "$dir/$asset" -C "$dir/extract"; then
        rm -rf -- "$dir"
        echo 'rift-dev: the release archive is not a safe Rift Fork.app bundle' >&2
        return 1
    fi
    if ! verify_app_bundle "$dir/extract/Rift Fork.app" "$revision"; then
        rm -rf -- "$dir"
        echo "rift-dev: the published release for build-${revision:0:12} failed verification" >&2
        return 1
    fi
    published_sha256="$expected"
    rm -rf -- "$dir"
}

release_tag_exists=0

check_release_tag() {
    local full="$1" sha="$2" tag out oid ref tag_commit=""
    tag="build-$sha"
    release_tag_exists=0
    if ! out="$(fork ls-remote --tags origin "refs/tags/$tag" "refs/tags/$tag^{}" 2>/dev/null)"; then
        echo "rift-dev: could not check the remote tag $tag; refusing to publish" >&2
        return 1
    fi
    [[ -n "$out" ]] || return 0
    while IFS=$'\t' read -r oid ref; do
        [[ -n "$oid" && -n "$ref" ]] || continue
        case "$ref" in
            "refs/tags/$tag")
                release_tag_exists=1
                [[ -n "$tag_commit" ]] || tag_commit="$oid"
                ;;
            "refs/tags/$tag^{}")
                tag_commit="$oid"
                ;;
        esac
    done <<< "$out"
    if [[ "$release_tag_exists" == 1 && -n "$tag_commit" && "$tag_commit" != "$full" ]]; then
        echo "rift-dev: remote tag $tag points at $tag_commit instead of $full" >&2
        return 1
    fi
}

verify_local_archive() {
    local archive="$1" revision="$2" work="$3"
    mkdir -p "$work" || return 1
    check_release_archive "$archive" "$work" || return 1
    mkdir -p "$work/extract" || return 1
    tar -xzf "$archive" -C "$work/extract" || return 1
    verify_app_bundle "$work/extract/Rift Fork.app" "$revision"
}

publish_build() {
    local mode="$1" full sha url repo asset release_state
    need_branch
    [[ -z "$(fork status --porcelain)" ]] || { echo 'vendor/rift has uncommitted changes' >&2; exit 1; }
    full="$(fork rev-parse HEAD)"; sha="${full:0:12}"
    if [[ "$mode" == publish && "$(fork ls-remote origin "refs/heads/$BRANCH" | cut -f1)" != "$full" ]]; then
        echo "The $BRANCH branch is not pushed at $full. Use ./rift-dev.sh ship." >&2
        exit 1
    fi
    url="$(fork remote get-url origin)"; url="${url%.git}"; repo="${url#https://github.com/}"
    asset="rift-fork-macos-arm64.tar.gz"
    check_release_tag "$full" "$sha" || exit 1
    release_state="$(gh release view "build-$sha" --repo "$repo" --json isDraft,targetCommitish \
        --jq 'if .isDraft then .targetCommitish else "published" end' 2>/dev/null || true)"
    if [[ "$release_state" == published ]]; then
        verify_release "$url" "$full" "$asset" || exit 1
        if [[ "$mode" == ship ]]; then fork push --force-with-lease origin "$full:refs/heads/$BRANCH"; fi
        published_revision="$full"
        echo "Rift build-$sha is already published and verified."
        return
    fi
    if [[ -n "$release_state" && "$release_state" != "$full" ]]; then
        echo "The draft for build-$sha points at $release_state instead of $full." >&2
        exit 1
    fi
    build_stage="$(mktemp -d)"
    build_into "$build_stage" "$full"
    (cd "$build_stage" && tar -czf "$asset" 'Rift Fork.app' && shasum -a 256 "$asset" > "$asset.sha256")
    if ! verify_local_archive "$build_stage/$asset" "$full" "$build_stage/verify"; then
        echo 'rift-dev: the local release archive failed verification' >&2
        exit 1
    fi
    [[ "$(fork rev-parse HEAD)" == "$full" && -z "$(fork status --porcelain)" ]] || {
        echo 'vendor/rift changed during the release build. Run ship again.' >&2
        exit 1
    }
    if [[ "$mode" == ship ]]; then fork push --force-with-lease origin "$full:refs/heads/$BRANCH"; fi
    if [[ "$release_state" == "$full" ]]; then
        gh release upload "build-$sha" "$build_stage/$asset" "$build_stage/$asset.sha256" --repo "$repo" --clobber || exit 1
    else
        gh release create "build-$sha" "$build_stage/$asset" "$build_stage/$asset.sha256" --repo "$repo" --target "$full" \
            --title "build-$sha" --notes "Rift Fork.app built on the developer's Mac from $full." --draft || exit 1
    fi
    gh release edit "build-$sha" --repo "$repo" --draft=false || exit 1
    if ! verify_release "$url" "$full" "$asset"; then
        echo "rift-dev: the published release build-$sha failed verification; inspect and remove it manually" >&2
        exit 1
    fi
    published_revision="$full"
    echo "Published and verified build-$sha."
}

cmd_ship() {
    local published_revision="" published_sha256="" pin="$DOTFILES_DIR/rift-release.pin" temp
    publish_build ship
    [[ "$published_revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ && "$published_sha256" =~ ^[0-9a-f]{64}$ ]] || {
        echo 'rift-dev: publish did not produce a verified release' >&2
        exit 1
    }
    temp="$pin.tmp.$$"
    printf 'REVISION=%s\nSHA256=%s\n' "$published_revision" "$published_sha256" > "$temp" || { rm -f -- "$temp"; exit 1; }
    mv -f -- "$temp" "$pin" || { rm -f -- "$temp"; exit 1; }
    git -C "$DOTFILES_DIR" add -- rift-release.pin || exit 1
    git -C "$DOTFILES_DIR" update-index --cacheinfo "160000,$published_revision,vendor/rift" || exit 1
    echo "Wrote rift-release.pin and staged it with the new vendor/rift pointer. Commit them: git commit -m 'chore(rift): update the fork'"
}

case "${1:-help}" in
    build) cmd_build ;;
    test) cmd_test ;;
    update) cmd_update ;;
    publish) publish_build publish ;;
    ship) cmd_ship ;;
    *) sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
