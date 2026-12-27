#!/bin/bash
# Development helper for our Rift fork, the submodule vendor/rift (branch `dotfiles`: ONE commit on top of upstream).
#
#   rift-dev.sh build     build the executables, update the shared installation, and restart Rift in this session
#   rift-dev.sh test      run the fork's tests
#   rift-dev.sh update    rebase the fork's commit onto the latest upstream main and run the tests
#   rift-dev.sh publish   build and upload the binaries as the release `build-<sha>` of the fork (what rift-install.sh
#                         downloads); the fork's branch has to be pushed first
#   rift-dev.sh ship      push the branch, publish, and stage the new submodule pointer (you commit it)
#
# Keep the fork a single commit: `git -C vendor/rift commit --amend` after a change, never a second commit. That makes
# the rebase in `update` one conflict resolution at most.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FORK_DIR="$DOTFILES_DIR/vendor/rift"
BRANCH="dotfiles"
build_stage=""
trap 'if [[ -n "$build_stage" ]]; then rm -rf -- "$build_stage"; fi' EXIT

fork() { git -C "$FORK_DIR" "$@"; }

need_branch() {
    [[ "$(fork branch --show-current)" == "$BRANCH" ]] || { echo "vendor/rift is not on the $BRANCH branch (git -C vendor/rift checkout $BRANCH)" >&2; exit 1; }
}

build_into() {
    local out="$1" revision="${2:-}"
    (cd "$FORK_DIR" && RIFT_BUILD_REVISION="$revision" cargo build --locked --release --bin rift --bin rift-cli)
    cp "$FORK_DIR/target/release/rift" "$out/rift"
    cp "$FORK_DIR/target/release/rift-cli" "$out/rift-cli"
    local signer="${RIFT_SIGN_IDENTITY:--}" binary
    local sign_options=(--timestamp=none)
    if [[ "$signer" != - ]]; then sign_options=(--options runtime --timestamp); fi
    for binary in rift rift-cli; do
        /usr/bin/codesign --force --sign "$signer" --identifier "local.rift-fork.$binary" "${sign_options[@]}" "$out/$binary"
        /usr/bin/codesign --verify --strict "$out/$binary"
    done
}

cmd_build() {
    build_stage="$(mktemp -d)"
    build_into "$build_stage"
    RIFT_BINARY_DIR="$build_stage" "$DOTFILES_DIR/rift-install.sh" --update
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
    release_state="$(gh release view "build-$sha" --repo "$repo" --json isDraft,targetCommitish \
        --jq 'if .isDraft then .targetCommitish else "published" end' 2>/dev/null || true)"
    if [[ "$release_state" == published ]]; then
        verify_release "$url" "$sha" "$asset"
        if [[ "$mode" == ship ]]; then fork push --force-with-lease origin "$full:refs/heads/$BRANCH"; fi
        published_revision="$full"
        echo "Rift build-$sha is already published."
        return
    fi
    if [[ -n "$release_state" && "$release_state" != "$full" ]]; then
        echo "The draft for build-$sha points at $release_state instead of $full." >&2
        exit 1
    fi
    build_stage="$(mktemp -d)"
    build_into "$build_stage" "$full"
    printf '%s\n' "$full" > "$build_stage/revision"
    (cd "$build_stage" && tar -czf "$asset" rift rift-cli revision && shasum -a 256 "$asset" > "$asset.sha256")
    [[ "$(fork rev-parse HEAD)" == "$full" && -z "$(fork status --porcelain)" ]] || {
        echo 'vendor/rift changed during the release build. Run ship again.' >&2
        exit 1
    }
    if [[ "$mode" == ship ]]; then fork push --force-with-lease origin "$full:refs/heads/$BRANCH"; fi
    if [[ "$release_state" == "$full" ]]; then
        gh release upload "build-$sha" "$build_stage/$asset" "$build_stage/$asset.sha256" --repo "$repo" --clobber
        gh release edit "build-$sha" --repo "$repo" --draft=false
    else
        gh release create "build-$sha" "$build_stage/$asset" "$build_stage/$asset.sha256" --repo "$repo" --target "$full" \
            --title "build-$sha" --notes "Rift executables built on the developer's Mac from $full."
    fi
    verify_release "$url" "$sha" "$asset"
    published_revision="$full"
    echo "Published build-$sha."
}

verify_release() {
    local base="$1/releases/download/build-$2" filename
    for filename in "$3" "$3.sha256"; do
        curl --fail --silent --show-error --location --head --output /dev/null \
            --proto '=https' --proto-redir '=https' --connect-timeout 5 --max-time 20 "$base/$filename"
    done
}

cmd_ship() {
    local published_revision
    publish_build ship
    git -C "$DOTFILES_DIR" update-index --cacheinfo "160000,$published_revision,vendor/rift"
    echo "Staged the new vendor/rift pointer in the dotfiles. Commit it: git commit -m 'chore(rift): update the fork'"
}

case "${1:-help}" in
    build) cmd_build ;;
    test) cmd_test ;;
    update) cmd_update ;;
    publish) publish_build publish ;;
    ship) cmd_ship ;;
    *) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
