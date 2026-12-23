#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d)"
trap 'rm -rf -- "$test_dir"' EXIT

mkdir "$test_dir/Applications" "$test_dir/first" "$test_dir/second" "$test_dir/commands"
cat > "$test_dir/commands/launchctl" <<'SCRIPT'
#!/bin/sh
printf '%s\n' "$*" >> "$RIFT_TEST_LAUNCH_LOG"
if [ "$1" = bootstrap ]; then
    if [ -n "${RIFT_TEST_UNMANAGED:-}" ] && [ -e "$RIFT_TEST_UNMANAGED" ]; then
        echo 'A Rift instance is already running' >&2
        exit 1
    fi
    if [ "${RIFT_TEST_BOOTSTRAP_MODE:-}" = transient ] && [ ! -e "$RIFT_TEST_LAUNCH_LOG.retried" ]; then
        touch "$RIFT_TEST_LAUNCH_LOG.retried"
        echo 'Bootstrap failed: 5: Input/output error' >&2
        exit 5
    fi
    if [ "${RIFT_TEST_BOOTSTRAP_MODE:-}" = reject-new ] && plutil -extract AssociatedBundleIdentifiers.0 raw "$3" >/dev/null 2>&1; then
        echo 'Bootstrap failed: permission denied' >&2
        exit 1
    fi
fi
SCRIPT
chmod +x "$test_dir/commands/launchctl"
cat > "$test_dir/commands/brew" <<'SCRIPT'
#!/bin/sh
printf '%s\n' "$*" >> "$RIFT_TEST_LAUNCH_LOG.brew"
if [ "$1" = list ] && [ "${RIFT_TEST_LEGACY_BREW:-0}" = 1 ]; then
    echo acsandmann/tap/rift
fi
SCRIPT
cat > "$test_dir/commands/curl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
while [[ "$1" != -o ]]; do shift; done
printf '%s\n' "$3" >> "$RIFT_TEST_LAUNCH_LOG.downloads"
release="${3%/*}"
cp "$RIFT_TEST_RELEASES/${release##*/}/${3##*/}" "$2"
SCRIPT
chmod +x "$test_dir/commands/brew" "$test_dir/commands/curl"
for version in first second; do
    build_exit=0
    if [[ "$version" == second ]]; then build_exit=1; fi
    clang -DBUILD_EXIT="$build_exit" -x c -o "$test_dir/$version/rift-fork" - <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    const char *running = getenv("RIFT_TEST_UNMANAGED");
    if (running && argc >= 3) {
        if (strcmp(argv[1], "query") == 0) {
            if (access(running, F_OK) != 0) return 1;
            puts("[]");
            return 0;
        }
        if (strcmp(argv[2], "save-and-exit") == 0) {
            unlink(running);
            return 1;
        }
    }
    return BUILD_EXIT;
}
C
    cp "$test_dir/$version/rift-fork" "$test_dir/$version/rift-cli"
done

install_for() (
    local account="$1"
    shift
    source "$repo/rift-install.sh"
    APPLICATIONS_DIR="${RIFT_TEST_APPLICATIONS:-$test_dir/Applications}"
    APP_PATH="$APPLICATIONS_DIR/Rift Fork.app"
    USER_APPLICATIONS_DIR="$test_dir/$account/Applications"
    BIN_DIR="$test_dir/$account/bin"
    AGENT="$test_dir/$account/LaunchAgents/git.acsandmann.rift.plist"
    LOG_DIR="$test_dir/$account/Logs"
    register_app() { :; }
    if [[ -n "${RIFT_TEST_REVISION:-}" ]]; then
        resolve_release() {
            release_revision="$RIFT_TEST_REVISION"
            release_repo="https://example.test/owner/rift"
        }
    fi
    export PATH="$test_dir/commands:$PATH"
    export RIFT_TEST_LAUNCH_LOG="$test_dir/$account/launch.log"
    export RIFT_TEST_RELEASES="$test_dir/releases"
    mkdir -p "$test_dir/$account"
    main "$@"
)

check() {
    local description="$1"
    shift
    "$@" || { echo "FAIL $description" >&2; exit 1; }
    echo "PASS $description"
}

app="$test_dir/Applications/Rift Fork.app"
RIFT_BINARY_DIR="$test_dir/first" install_for work
check 'first account uses the installed app CLI' test "$(readlink "$test_dir/work/bin/rift-cli")" = "$app/Contents/MacOS/rift-cli"
check 'first account launch agent points at the installed app' test "$(plutil -extract ProgramArguments.0 raw "$test_dir/work/LaunchAgents/git.acsandmann.rift.plist")" = "$app/Contents/MacOS/rift"
check 'launch agent is associated with the installed app identity' test "$(plutil -extract AssociatedBundleIdentifiers.0 raw "$test_dir/work/LaunchAgents/git.acsandmann.rift.plist")" = local.rift-fork
first_signature="$(codesign -d --verbose=4 "$app" 2>&1 | sed -n 's/^CDHash=//p')"

RIFT_BINARY_DIR="$test_dir/second" install_for albert
second_signature="$(codesign -d --verbose=4 "$app" 2>&1 | sed -n 's/^CDHash=//p')"
check 'second account preserves the first app identity with a different build available' test "$first_signature" = "$second_signature"
check 'second account uses the same CLI' test "$(readlink "$test_dir/albert/bin/rift-cli")" = "$app/Contents/MacOS/rift-cli"
check 'second account uses the same daemon path' test "$(plutil -extract ProgramArguments.0 raw "$test_dir/albert/LaunchAgents/git.acsandmann.rift.plist")" = "$app/Contents/MacOS/rift"

RIFT_TEST_BOOTSTRAP_MODE=transient RIFT_BINARY_DIR="$test_dir/second" check 'installer recovers from a transient bootstrap failure' install_for transient
check 'installer retries a transient bootstrap failure' test "$(grep -c '^bootstrap ' "$test_dir/transient/launch.log")" = 2

touch "$test_dir/unmanaged-rift"
RIFT_TEST_UNMANAGED="$test_dir/unmanaged-rift" RIFT_BINARY_DIR="$test_dir/first" check 'agent takes over from an already running standalone Rift' install_for takeover
check 'standalone Rift was asked to save and exit' test ! -e "$test_dir/unmanaged-rift"

old_agent="$test_dir/albert/LaunchAgents/git.acsandmann.rift.plist"
plutil -remove AssociatedBundleIdentifiers "$old_agent"
cp "$old_agent" "$test_dir/previous-agent.plist"
if RIFT_TEST_BOOTSTRAP_MODE=reject-new RIFT_BINARY_DIR="$test_dir/first" install_for albert; then
    echo 'FAIL installer accepted a permanent bootstrap failure' >&2
    exit 1
fi
check 'failed reload restores the previous agent definition' cmp -s "$old_agent" "$test_dir/previous-agent.plist"

RIFT_BINARY_DIR="$test_dir/second" install_for work --update-app
updated_signature="$(codesign -d --verbose=4 "$app" 2>&1 | sed -n 's/^CDHash=//p')"
check 'only explicit update replaces the app' test "$first_signature" != "$updated_signature"
check 'updated bundle verifies including the CLI' codesign --verify --deep --strict "$app"
check 'update starts the current session with the replacement' test "$(grep -c '^bootstrap ' "$test_dir/work/launch.log")" = 2

if RIFT_BINARY_DIR="$test_dir/missing" install_for work --update-app; then
    echo 'FAIL update accepted missing input' >&2
    exit 1
fi
check 'failed update leaves the last app installed' test "$updated_signature" = "$(codesign -d --verbose=4 "$app" 2>&1 | sed -n 's/^CDHash=//p')"

first_revision=1111111111111111111111111111111111111111
second_revision=2222222222222222222222222222222222222222
asset=rift-fork-macos-arm64.tar.gz
mkdir -p "$test_dir/ReleaseApps" "$test_dir/releases/build-${first_revision:0:12}" "$test_dir/releases/build-${second_revision:0:12}"
tar -czf "$test_dir/releases/build-${first_revision:0:12}/$asset" -C "$test_dir/first" rift-fork rift-cli
bash "$repo/rift-app/package.sh" "$test_dir/second" "$test_dir/second/Rift Fork.app" "$second_revision"
tar -czf "$test_dir/releases/build-${second_revision:0:12}/$asset" -C "$test_dir/second" 'Rift Fork.app'
for release in "$test_dir"/releases/build-*; do
    (cd "$release" && shasum -a 256 "$asset" > "$asset.sha256")
done

export RIFT_TEST_APPLICATIONS="$test_dir/ReleaseApps"
export RIFT_TEST_REVISION="$first_revision"
release_app="$RIFT_TEST_APPLICATIONS/Rift Fork.app"
RIFT_TEST_LEGACY_BREW=1 install_for release-work
check 'legacy Homebrew Rift is stopped' grep -Fxq 'services stop acsandmann/tap/rift' "$test_dir/release-work/launch.log.brew"
check 'all legacy Homebrew Rift versions are removed' grep -Fxq 'uninstall --force --formula acsandmann/tap/rift' "$test_dir/release-work/launch.log.brew"
check 'legacy archive is installed with the pinned revision' test "$(plutil -extract RiftBuildRevision raw "$release_app/Contents/Info.plist")" = "$first_revision"
install_for release-albert
check 'second account can join the same pinned release without downloading' test ! -e "$test_dir/release-albert/launch.log.downloads"

mkdir -p "$test_dir/release-work/Applications/Rift.app/Contents" "$RIFT_TEST_APPLICATIONS/Rift.app/Contents"
for legacy in "$test_dir/release-work/Applications/Rift.app" "$RIFT_TEST_APPLICATIONS/Rift.app"; do
    cp "$repo/rift-app/Info.plist" "$legacy/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string local.rift.launcher "$legacy/Contents/Info.plist"
done
cp "$test_dir/first/rift-fork" "$test_dir/release-work/bin/rift-fork"

export RIFT_TEST_REVISION="$second_revision"
install_for release-work
check 'normal install upgrades to the new pin without an extra option' test "$(plutil -extract RiftBuildRevision raw "$release_app/Contents/Info.plist")" = "$second_revision"
check 'published bundle retains its original signature' cmp -s "$release_app/Contents/MacOS/rift" "$test_dir/second/Rift Fork.app/Contents/MacOS/rift"
check 'old per-account launcher is removed' test ! -e "$test_dir/release-work/Applications/Rift.app"
check 'old shared launcher is removed' test ! -e "$RIFT_TEST_APPLICATIONS/Rift.app"
check 'old standalone daemon is removed' test ! -e "$test_dir/release-work/bin/rift-fork"
install_for release-albert
check 'second account reloads its agent after the shared upgrade' test "$(grep -c '^bootstrap ' "$test_dir/release-albert/launch.log")" = 2
check 'second account reuses the upgraded release without downloading' test ! -e "$test_dir/release-albert/launch.log.downloads"

export RIFT_TEST_REVISION=3333333333333333333333333333333333333333
cp -R "$test_dir/releases/build-${second_revision:0:12}" "$test_dir/releases/build-${RIFT_TEST_REVISION:0:12}"
if install_for release-work; then
    echo 'FAIL installer accepted a package with the wrong source revision' >&2
    exit 1
fi
check 'wrong revision leaves the installed app intact' test "$(plutil -extract RiftBuildRevision raw "$release_app/Contents/Info.plist")" = "$second_revision"
