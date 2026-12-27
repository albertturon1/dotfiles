#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d)"
trap 'rm -rf -- "$test_dir"' EXIT

mkdir "$test_dir/Applications" "$test_dir/first" "$test_dir/second" "$test_dir/third" "$test_dir/fourth" "$test_dir/commands"
first_revision=1111111111111111111111111111111111111111
second_revision=2222222222222222222222222222222222222222
third_revision=3333333333333333333333333333333333333333
fourth_revision=4444444444444444444444444444444444444444
asset=rift-fork-macos-arm64.tar.gz
cat > "$test_dir/commands/launchctl" <<'SCRIPT'
#!/bin/sh
printf '%s\n' "$*" >> "$RIFT_TEST_LAUNCH_LOG"
if [ "$1" = print ] && [ -n "${RIFT_TEST_GATE:-}" ]; then
    touch "$RIFT_TEST_GATE.entered"
    printf '%s\n' "$PPID" > "$RIFT_TEST_GATE.pid"
    while [ ! -e "$RIFT_TEST_GATE.proceed" ]; do sleep 0.02; done
fi
if [ "$1" = bootstrap ]; then
    if [ "${RIFT_TEST_LEGACY_BREW:-0}" = 1 ] && [ "${RIFT_TEST_BREW_LOADED:-true}" = true ] &&
        ! grep -Fxq 'services stop acsandmann/tap/rift' "$RIFT_TEST_LAUNCH_LOG.brew"; then
        echo 'A Homebrew Rift service is still running' >&2
        exit 1
    fi
    daemon="$(plutil -extract ProgramArguments.0 raw "$3" 2>/dev/null || true)"
    if [ -n "$daemon" ] && [ -x "$daemon" ]; then "$daemon" --version >> "$RIFT_TEST_LAUNCH_LOG.versions"; fi
    if [ -n "${RIFT_TEST_UNMANAGED:-}" ] && [ -e "$RIFT_TEST_UNMANAGED" ]; then
        echo 'A Rift instance is already running' >&2
        exit 1
    fi
    if [ "${RIFT_TEST_BOOTSTRAP_MODE:-}" = transient ] && [ ! -e "$RIFT_TEST_LAUNCH_LOG.retried" ]; then
        touch "$RIFT_TEST_LAUNCH_LOG.retried"
        echo 'Bootstrap failed: 5: Input/output error' >&2
        exit 5
    fi
    if [ "${RIFT_TEST_BOOTSTRAP_MODE:-}" = reject-new ]; then
        daemon="$(plutil -extract ProgramArguments.0 raw "$3")"
        version="$("$daemon" --version)"
        if [ -z "${RIFT_TEST_REJECT_REVISION:-}" ] || [ "$version" = "rift 0.8.2+$RIFT_TEST_REJECT_REVISION" ]; then
            echo 'Bootstrap failed: permission denied' >&2
            exit 1
        fi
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
if [ "$1:$2" = services:info ]; then
    printf '[{"loaded":%s,"registered":%s}]\n' "${RIFT_TEST_BREW_LOADED:-true}" "${RIFT_TEST_BREW_REGISTERED:-true}"
fi
SCRIPT
cat > "$test_dir/commands/curl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
while [[ "$1" != -o ]]; do shift; done
printf '%s\n' "$3" >> "$RIFT_TEST_LAUNCH_LOG.downloads"
release="${3%/*}"
case "${RIFT_TEST_NETWORK:-ok}" in
    timeout) exit 28 ;;
    offline) exit 6 ;;
    server-error|unauthorized) exit 22 ;;
esac
cp "$RIFT_TEST_RELEASES/${release##*/}/${3##*/}" "$2"
SCRIPT
chmod +x "$test_dir/commands/brew" "$test_dir/commands/curl"
for version in first second third fourth; do
    revision_var="${version}_revision"
    revision="${!revision_var}"
    clang "-DREVISION=\"${revision:0:12}\"" -x c -o "$test_dir/$version/rift-fork" - <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "--version") == 0) {
        const char *name = strrchr(argv[0], '/');
        puts(name && strcmp(name + 1, "rift-cli") == 0 ? "rift-cli 0.8.2+" REVISION : "rift 0.8.2+" REVISION);
        return 0;
    }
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
    return 1;
}
C
    cp "$test_dir/$version/rift-fork" "$test_dir/$version/rift-cli"
done

install_for() (
    local account="$1"
    shift
    source "$repo/rift-install.sh"
    SHARED_DIR="${RIFT_TEST_SHARED:-$test_dir/shared}"
    USER_APPLICATIONS_DIR="$test_dir/$account/Applications"
    BIN_DIR="$test_dir/$account/bin"
    AGENT="$test_dir/$account/LaunchAgents/git.acsandmann.rift.plist"
    LOG_DIR="$test_dir/$account/Logs"
    in_shared() {
        if [[ "${RIFT_TEST_SWITCH_FAILURE:-0}" == 1 && "$1" == /bin/mv && "$3" == */current-link ]]; then
            echo 'Simulated failure switching the installed executable pair' >&2
            return 1
        fi
        "$@"
    }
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

current="$test_dir/shared/current"
work_agent="$test_dir/work/LaunchAgents/git.acsandmann.rift.plist"
RIFT_BINARY_DIR="$test_dir/first" install_for work
check 'first account uses the shared executable pair' test "$(readlink "$test_dir/work/bin/rift-cli")" = "$current/rift-cli"
check 'first account LaunchAgent runs the shared executable' test "$(plutil -extract ProgramArguments.0 raw "$work_agent")" = "$current/rift"
if plutil -extract ProgramArguments.1 raw "$work_agent" >/dev/null 2>&1; then
    echo 'FAIL LaunchAgent passes an unexpected argument to Rift' >&2
    exit 1
fi
echo 'PASS LaunchAgent runs Rift without arguments'
first_digest="$(cat "$current/digest")"

RIFT_BINARY_DIR="$test_dir/second" install_for albert
check 'both accounts use the same CLI' test "$(readlink "$test_dir/albert/bin/rift-cli")" = "$current/rift-cli"
check 'both accounts use the same daemon path' test "$(plutil -extract ProgramArguments.0 raw "$test_dir/albert/LaunchAgents/git.acsandmann.rift.plist")" = "$current/rift"
check 'second account reuses the installed pair' test "$first_digest" = "$(cat "$current/digest")"

RIFT_TEST_BOOTSTRAP_MODE=transient RIFT_BINARY_DIR="$test_dir/second" check 'installer recovers from a transient bootstrap failure' install_for transient
check 'installer retries a transient bootstrap failure' test "$(grep -c '^bootstrap ' "$test_dir/transient/launch.log")" = 2

touch "$test_dir/unmanaged-rift"
RIFT_TEST_UNMANAGED="$test_dir/unmanaged-rift" RIFT_BINARY_DIR="$test_dir/first" check 'agent takes over from an already running standalone Rift' install_for takeover
check 'standalone Rift was asked to save and exit' test ! -e "$test_dir/unmanaged-rift"

write_legacy_agent() {
    local agent="$test_dir/$1/LaunchAgents/git.acsandmann.rift.plist"
    mkdir -p "$(dirname "$agent")"
    cat > "$agent" <<PLIST
<plist version="1.0"><dict>
<key>Label</key><string>git.acsandmann.rift</string>
<key>ProgramArguments</key><array><string>$2</string></array>
</dict></plist>
PLIST
}

shared_app="$test_dir/Applications/Rift Fork.app"
mkdir -p "$shared_app/Contents"
for account in app-user other-user; do
    write_legacy_agent "$account" "$shared_app/Contents/MacOS/rift"
done
cp "$test_dir/app-user/LaunchAgents/git.acsandmann.rift.plist" "$test_dir/previous-agent.plist"
previous_generation="$(readlink "$current")"
previous_bytes="$(shasum -a 256 "$current/rift" "$current/rift-cli")"
if RIFT_TEST_BOOTSTRAP_MODE=reject-new RIFT_TEST_REJECT_REVISION=222222222222 RIFT_BINARY_DIR="$test_dir/second" install_for app-user --update; then
    echo 'FAIL installer accepted a permanent bootstrap failure' >&2
    exit 1
fi
check 'failed reload restores the previous agent definition' cmp -s "$test_dir/previous-agent.plist" "$test_dir/app-user/LaunchAgents/git.acsandmann.rift.plist"
check 'failed reload leaves the shared app available' test -d "$shared_app"
check 'failed reload restores the previous shared selector' test "$(readlink "$current")" = "$previous_generation"
check 'failed reload retains the previous executable bytes' test "$(shasum -a 256 "$current/rift" "$current/rift-cli")" = "$previous_bytes"
RIFT_TEST_BOOTSTRAP_MODE=reject-new RIFT_TEST_REJECT_REVISION=222222222222 RIFT_BINARY_DIR="$test_dir/second" install_for work --update >/dev/null 2>&1 && {
    echo 'FAIL installer accepted a rejected replacement for the existing login' >&2
    exit 1
}
check 'failed reload starts the previous agent after selector rollback' test "$(tail -n 1 "$test_dir/work/launch.log.versions")" = 'rift 0.8.2+111111111111'
RIFT_BINARY_DIR="$test_dir/first" install_for app-user
check 'migration repoints the old app agent' test "$(plutil -extract ProgramArguments.0 raw "$test_dir/app-user/LaunchAgents/git.acsandmann.rift.plist")" = "$current/rift"
check 'migration preserves the shared app for the other account' test -d "$shared_app"
check 'migration leaves the other account agent alone' cmp -s "$test_dir/previous-agent.plist" "$test_dir/other-user/LaunchAgents/git.acsandmann.rift.plist"

RIFT_BINARY_DIR="$test_dir/second" install_for work --update
updated_digest="$(cat "$current/digest")"
check 'explicit update replaces the pair' test "$first_digest" != "$updated_digest"
check 'update starts the current session with the replacement' test "$(tail -n 1 "$test_dir/work/launch.log.versions")" = 'rift 0.8.2+222222222222'
if RIFT_BINARY_DIR="$test_dir/missing" install_for work --update; then
    echo 'FAIL update accepted missing input' >&2
    exit 1
fi
check 'failed update leaves the last pair installed' test "$updated_digest" = "$(cat "$current/digest")"
if RIFT_TEST_SWITCH_FAILURE=1 RIFT_BINARY_DIR="$test_dir/first" install_for work --update; then
    echo 'FAIL installer accepted a failed pair switch' >&2
    exit 1
fi
check 'failed pair switch preserves the installed pair' test "$updated_digest" = "$(cat "$current/digest")"
RIFT_TEST_SHARED="$test_dir/concurrent" RIFT_BINARY_DIR="$test_dir/first" install_for concurrent-first &
first_install=$!
RIFT_TEST_SHARED="$test_dir/concurrent" RIFT_BINARY_DIR="$test_dir/first" install_for concurrent-second &
second_install=$!
check 'first concurrent install succeeds' wait "$first_install"
check 'second concurrent install succeeds' wait "$second_install"
check 'concurrent installs leave one shared pair' test "$(find "$test_dir/concurrent" -type d -name 'build.*' | wc -l | tr -d ' ')" = 1

export RIFT_TEST_SHARED="$test_dir/release-shared"
export RIFT_TEST_REVISION="$first_revision"
release_current="$RIFT_TEST_SHARED/current"
checksum() { (cd "$1" && shasum -a 256 "$asset" > "$asset.sha256"); }
first_release="$test_dir/releases/build-${first_revision:0:12}"
second_release="$test_dir/releases/build-${second_revision:0:12}"
third_release="$test_dir/releases/build-${third_revision:0:12}"
fourth_release="$test_dir/releases/build-${fourth_revision:0:12}"
mkdir -p "$first_release/Rift Fork.app/Contents/MacOS" "$second_release" "$third_release" "$fourth_release" "$test_dir/modern"
tar -czf "$fourth_release/$asset" -C "$test_dir/fourth" rift-fork rift-cli
checksum "$fourth_release"
export RIFT_TEST_SHARED="$test_dir/raw-shared"
export RIFT_TEST_REVISION="$fourth_revision"
install_for raw-work
check 'historical raw executable archive remains supported' test "$("$test_dir/raw-shared/current/rift" --version)" = 'rift 0.8.2+444444444444'
export RIFT_TEST_SHARED="$test_dir/release-shared"
export RIFT_TEST_REVISION="$first_revision"
install -m 755 "$test_dir/first/rift-fork" "$first_release/Rift Fork.app/Contents/MacOS/rift"
install -m 755 "$test_dir/first/rift-cli" "$first_release/Rift Fork.app/Contents/MacOS/rift-cli"
codesign --force --sign - --identifier local.rift-fork.rift "$first_release/Rift Fork.app/Contents/MacOS/rift"
codesign --force --sign - --identifier local.rift-fork.rift-cli "$first_release/Rift Fork.app/Contents/MacOS/rift-cli"
cat > "$first_release/Rift Fork.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.rift-fork</string>
<key>RiftBuildRevision</key><string>$first_revision</string>
</dict></plist>
PLIST
codesign --force --deep --sign - --identifier local.rift-fork "$first_release/Rift Fork.app"
tar -czf "$first_release/$asset" -C "$first_release" 'Rift Fork.app'
cp "$test_dir/second/rift-fork" "$test_dir/modern/rift"
cp "$test_dir/second/rift-cli" "$test_dir/modern/"
printf '%s\n' "$second_revision" > "$test_dir/modern/revision"
archive_modern() { tar -czf "$1/$asset" -C "$test_dir/modern" rift rift-cli revision; }
archive_modern "$second_release"
checksum "$first_release"
checksum "$second_release"

legacy_bin="$test_dir/release-work/bin"
mkdir -p "$legacy_bin" "$test_dir/release-work/Applications/"{Rift.app,Other.app}/Contents
write_legacy_agent release-work "$legacy_bin/rift-fork"
cp "$test_dir/first/rift-fork" "$legacy_bin/rift-fork"
cat > "$test_dir/release-work/Applications/Rift.app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.rift.launcher</string></dict></plist>
PLIST
RIFT_TEST_LEGACY_BREW=1 install_for release-work
check 'legacy Homebrew Rift is stopped' grep -Fxq 'services stop acsandmann/tap/rift' "$test_dir/release-work/launch.log.brew"
check 'legacy Homebrew package remains installed as a fallback' test "$(grep -c '^uninstall ' "$test_dir/release-work/launch.log.brew" || true)" = 0
if RIFT_TEST_LEGACY_BREW=1 RIFT_TEST_BOOTSTRAP_MODE=reject-new install_for brew-rollback; then
    echo 'FAIL installer accepted a rejected Homebrew migration' >&2
    exit 1
fi
check 'failed migration restarts the previous Homebrew service' grep -Fxq 'services start acsandmann/tap/rift' "$test_dir/brew-rollback/launch.log.brew"
RIFT_TEST_LEGACY_BREW=1 RIFT_TEST_BREW_LOADED=false RIFT_TEST_BREW_REGISTERED=false install_for brew-inactive
check 'inactive Homebrew is left alone' test "$(grep -c '^services stop ' "$test_dir/brew-inactive/launch.log.brew" || true)" = 0
RIFT_TEST_LEGACY_BREW=1 RIFT_TEST_BREW_LOADED=false install_for brew-registered
check 'inactive but registered Homebrew service is removed from login' grep -Fxq 'services stop acsandmann/tap/rift' "$test_dir/brew-registered/launch.log.brew"
check 'signed app archive is installed with the pinned revision' test "$(cat "$release_current/revision")" = "$first_revision"
check 'old per-account launcher is preserved for recovery' test -d "$test_dir/release-work/Applications/Rift.app"
check 'unrelated app is kept' test -d "$test_dir/release-work/Applications/Other.app"
check 'old standalone daemon is preserved for recovery' test -x "$legacy_bin/rift-fork"
install_for release-albert
check 'second account can join the same pinned release without downloading' test ! -e "$test_dir/release-albert/launch.log.downloads"

export RIFT_TEST_REVISION="$second_revision"
install_for release-work
check 'normal install upgrades to the new pin without an extra option' test "$(cat "$release_current/revision")" = "$second_revision"
check 'installed daemon has the published version' test "$("$release_current/rift" --version)" = "rift 0.8.2+${second_revision:0:12}"
generation="$(readlink "$release_current")"
check 'previous generations remain available for rollback' test "$(find "$RIFT_TEST_SHARED" -type d -name 'build.*' | wc -l | tr -d ' ')" -ge 2
install_for release-albert
install_for release-work
check 'second account reloads its agent after the shared upgrade' test "$(grep -c '^bootstrap ' "$test_dir/release-albert/launch.log")" = 2
check 'same-pin repeat does not replace the pair' test "$(readlink "$release_current")" = "$generation"
check 'same-pin repeat does not reload the agent' test "$(grep -c '^bootstrap ' "$test_dir/release-work/launch.log")" = 2
check 'same-pin repeat does not download the archive' test "$(wc -l < "$test_dir/release-work/launch.log.downloads" | tr -d ' ')" = 4

export RIFT_TEST_SHARED="$test_dir/ordered"
export RIFT_TEST_REVISION="$first_revision"
RIFT_BINARY_DIR="$test_dir/first" install_for ordered-seed
export RIFT_TEST_GATE="$test_dir/ordered-gate"
export RIFT_TEST_REVISION="$second_revision"
RIFT_BINARY_DIR="$test_dir/second" install_for ordered-first --update &
ordered_first=$!
for attempt in {1..100}; do [[ -e "$RIFT_TEST_GATE.entered" ]] && break; sleep 0.02; done
check 'first pin holds the shared transaction through agent attachment' test -e "$RIFT_TEST_GATE.entered"
export RIFT_TEST_REVISION="$third_revision"
RIFT_BINARY_DIR="$test_dir/third" install_for ordered-second --update &
ordered_second=$!
sleep 0.1
check 'competing pin cannot attach before the first transaction releases' test ! -s "$test_dir/ordered-second/launch.log"
touch "$RIFT_TEST_GATE.proceed"
wait "$ordered_first"
wait "$ordered_second"
check 'each concurrent installer attaches its own selected revision' test "$(tail -n 1 "$test_dir/ordered-first/launch.log.versions")" = 'rift 0.8.2+222222222222' -a "$(tail -n 1 "$test_dir/ordered-second/launch.log.versions")" = 'rift 0.8.2+333333333333'

export RIFT_TEST_SHARED="$test_dir/interrupted"
unset RIFT_TEST_GATE
RIFT_TEST_REVISION="$first_revision" RIFT_BINARY_DIR="$test_dir/first" install_for interrupted-seed
export RIFT_TEST_GATE="$test_dir/interrupted-gate"
RIFT_TEST_REVISION="$second_revision" RIFT_BINARY_DIR="$test_dir/second" install_for interrupted-update --update &
interrupted_pid=$!
for attempt in {1..100}; do [[ -e "$RIFT_TEST_GATE.entered" ]] && break; sleep 0.02; done
check 'interruption test reached the held transaction' test -e "$RIFT_TEST_GATE.entered"
kill -TERM "$(cat "$RIFT_TEST_GATE.pid")"
touch "$RIFT_TEST_GATE.proceed"
wait "$interrupted_pid" || true
unset RIFT_TEST_GATE
RIFT_TEST_REVISION="$third_revision" RIFT_BINARY_DIR="$test_dir/third" install_for interrupted-retry --update
check 'interrupted transaction releases its kernel lock for retry' test "$("$test_dir/interrupted/current/rift" --version)" = 'rift 0.8.2+333333333333'

export RIFT_TEST_REVISION="$third_revision"
expect_rejection() {
    local reason="$1"
    if install_for release-work; then
        echo "FAIL installer accepted $reason" >&2
        exit 1
    fi
    check "$reason leaves both installed binaries intact" test "$(readlink "$release_current")" = "$generation"
}
for failure in timeout offline server-error unauthorized; do
    RIFT_TEST_NETWORK="$failure" expect_rejection "$failure"
done
printf '%s\n' "$third_revision" > "$test_dir/modern/revision"
archive_modern "$third_release"
checksum "$third_release"
expect_rejection 'wrong embedded executable revision'
cp "$test_dir/third/rift-fork" "$test_dir/modern/rift"
cp "$test_dir/third/rift-cli" "$test_dir/modern/rift-cli"
printf '%s\n' "$second_revision" > "$test_dir/modern/revision"
archive_modern "$third_release"
checksum "$third_release"
expect_rejection 'wrong release revision metadata'
printf '%s\n' "$third_revision" > "$test_dir/modern/revision"
archive_modern "$third_release"
checksum "$third_release"
export RIFT_TEST_REVISION="$second_revision"
cp "$test_dir/first/rift-cli" "$test_dir/modern/rift-cli"
# The local stage must reject an inconsistent pair even without a pinned revision.
if RIFT_BINARY_DIR="$test_dir/modern" install_for work --update; then
    echo 'FAIL installer accepted mismatched executable versions' >&2
    exit 1
fi
check 'mismatched executable versions leave the local pair intact' test "$updated_digest" = "$(cat "$current/digest")"

export RIFT_TEST_REVISION="$third_revision"
: > "$third_release/$asset.sha256"
expect_rejection 'empty checksum'
printf 'invalid checksum\n' > "$third_release/$asset.sha256"
expect_rejection 'malformed checksum'
printf '%064d\n' 0 > "$third_release/$asset.sha256"
expect_rejection 'wrong checksum'
printf 'invalid archive\n' > "$third_release/$asset"
checksum "$third_release"
expect_rejection 'malformed archive with a valid checksum'
