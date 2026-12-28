#!/bin/bash
set -euo pipefail

for local_env_variable in $(git rev-parse --local-env-vars); do
    unset "$local_env_variable"
done

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf -- "$test_dir"' EXIT

pass() { printf 'PASS %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; exit 1; }
check() {
    local description="$1"
    shift
    "$@" || fail "$description"
    pass "$description"
}

asset=rift-fork-macos-arm64.tar.gz
first_revision=1111111111111111111111111111111111111111
second_revision=2222222222222222222222222222222222222222
third_revision=3333333333333333333333333333333333333333

mkdir -p "$test_dir/commands" "$test_dir/accounts" "$test_dir/tmp" \
    "$test_dir/fixtures" "$test_dir/releases" "$test_dir/pins" "$test_dir/repos"
main_apps="$test_dir/Applications"
mkdir -p "$main_apps"
main_app="$main_apps/Rift Fork.app"
main_backup="$main_apps/.Rift Fork.app.previous"
main_legacy="$main_apps/.Rift Fork.app.legacy"
main_release="$main_apps/.Rift Fork.app.release"
main_backup_release="$main_apps/.Rift Fork.app.previous.release"

cat > "$test_dir/commands/launchctl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
home="${HOME:?}"
mode="${RIFT_TEST_LAUNCH_MODE:-}"
printf '%s\n' "$*" >> "$home/.rift-launchctl.log"
case "${1:-}" in
    print)
        if [[ "${2:-}" =~ ^gui/[0-9]+$ ]]; then
            [[ -f "$home/.rift-gui-session" ]] || exit 1
            exit 0
        fi
        [[ -f "$home/.rift-agent-loaded" ]] || exit 1
        ;;
    bootstrap)
        if [[ "$mode" == transient && ! -e "$home/.rift-launchctl.retried" ]]; then
            : > "$home/.rift-launchctl.retried"
            echo 'Bootstrap failed: 5: Input/output error' >&2
            exit 5
        fi
        if [[ "$mode" == reject ]]; then
            echo 'Bootstrap failed: permission denied' >&2
            exit 1
        fi
        plist="${3:-}"
        if [[ "$mode" == reject-new && -n "$plist" && -f "$plist" ]]; then
            program="$(plutil -extract ProgramArguments.0 raw "$plist" 2>/dev/null || true)"
            if [[ "$program" != "${RIFT_TEST_LEGACY_PROGRAM:-}" ]]; then
                echo 'Bootstrap failed: permission denied for new agent' >&2
                exit 1
            fi
        fi
        if [[ -n "$plist" && -f "$plist" ]]; then
            cp "$plist" "$home/.rift-agent-loaded-plist" 2>/dev/null || true
            program="$(plutil -extract ProgramArguments.0 raw "$plist" 2>/dev/null || true)"
            if [[ -n "$program" && -x "$program" ]]; then
                "$program" --version >> "$home/.rift-started.log" 2>/dev/null || true
            fi
        fi
        : > "$home/.rift-agent-loaded"
        ;;
    bootout)
        if [[ "$mode" == reject-bootout-once && ! -e "$home/.rift-bootout-retried" ]]; then
            : > "$home/.rift-bootout-retried"
            echo 'Bootout failed: permission denied' >&2
            exit 1
        fi
        rm -f "$home/.rift-agent-loaded" "$home/.rift-agent-loaded-plist"
        ;;
    kickstart)
        if [[ "$mode" == hold-attach && ! -e "$home/.rift-attach-started" ]]; then
            : > "$home/.rift-attach-started"
            waited=0
            while (( waited < 200 )) && [[ ! -e "$home/.rift-attach-release" ]]; do
                sleep 0.05
                waited=$((waited + 1))
            done
            if [[ ! -e "$home/.rift-attach-release" ]]; then
                echo 'Kickstart failed: timed out waiting for attach release' >&2
                exit 1
            fi
        fi
        if [[ "$mode" == reject-kickstart-once && ! -e "$home/.rift-kickstart-retried" ]]; then
            : > "$home/.rift-kickstart-retried"
            echo 'Kickstart failed: 1: Operation not permitted' >&2
            exit 1
        fi
        if [[ "$mode" == reject-kickstart ]]; then
            echo 'Kickstart failed: permission denied' >&2
            exit 1
        fi
        if [[ -f "$home/.rift-agent-loaded-plist" ]]; then
            program="$(plutil -extract ProgramArguments.0 raw "$home/.rift-agent-loaded-plist" 2>/dev/null || true)"
            if [[ -n "$program" && -x "$program" ]]; then
                "$program" --version >> "$home/.rift-started.log" 2>/dev/null || true
            fi
        fi
        : > "$home/.rift-agent-loaded"
        ;;
    *)
        ;;
esac
signal_after="${RIFT_TEST_LAUNCH_SIGNAL:-}"
if [[ -n "$signal_after" && "${1:-}" == "$signal_after" && ! -e "$home/.rift-launchctl.signaled" ]]; then
    : > "$home/.rift-launchctl.signaled"
    kill -TERM "$PPID"
fi
SCRIPT

cat > "$test_dir/commands/curl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
home="${HOME:?}"
output=""
head=0
url=""
args=("$@")
index=0
while (( index < ${#args[@]} )); do
    arg="${args[$index]}"
    case "$arg" in
        -o|--output)
            index=$((index + 1))
            output="${args[$index]:-}"
            ;;
        --output=*)
            output="${arg#--output=}"
            ;;
        --head|-I)
            head=1
            ;;
    esac
    url="$arg"
    index=$((index + 1))
done
printf '%s\n' "$url" >> "$home/.rift-curl.log"
case "${RIFT_TEST_CURL_MODE:-ok}" in
    timeout) exit 28 ;;
    offline) exit 6 ;;
    server-error|unauthorized) exit 22 ;;
esac
rest="${url#*://}"
if [[ "$rest" != */releases/download/* ]]; then
    echo "curl stub: unexpected URL $url" >&2
    exit 22
fi
build="${rest#*/releases/download/}"
build="${build%%/*}"
file="${rest##*/}"
source_file="${RIFT_TEST_RELEASES:?}/$build/$file"
if [[ ! -f "$source_file" ]]; then
    echo "curl stub: 404 $url" >&2
    exit 22
fi
if (( head == 1 )); then
    exit 0
fi
[[ -n "$output" ]] || { echo 'curl stub: missing output file' >&2; exit 2; }
cp "$source_file" "$output"
SCRIPT

cat > "$test_dir/commands/sudo" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
home="${HOME:?}"
printf '%s\n' "$*" >> "$home/.rift-sudo.log"
if [[ "${RIFT_TEST_SUDO_MODE:-reject}" != allow ]]; then
    echo 'sudo stub: unexpected privilege escalation' >&2
    exit 1
fi
user=""
args=("$@")
cmd=()
index=0
while (( index < ${#args[@]} )); do
    arg="${args[$index]}"
    case "$arg" in
        -u)
            index=$((index + 1))
            user="${args[$index]:-}"
            ;;
        -H) ;;
        *)
            cmd+=("${args[@]:index}")
            break
            ;;
    esac
    index=$((index + 1))
done
[[ -n "$user" && "${#cmd[@]}" -gt 0 ]] || { echo 'sudo stub: missing target command' >&2; exit 2; }
if [[ -n "${RIFT_TEST_SUDO_FAIL_USER:-}" && "$user" == "$RIFT_TEST_SUDO_FAIL_USER" ]]; then
    echo "sudo stub: authentication failed for $user" >&2
    exit 1
fi
user_uid="$(awk -F '\t' -v user="$user" '$1 == user { print $2; exit }' "${RIFT_TEST_DS_USERS:?}")"
[[ -n "$user_uid" ]] || { echo "sudo stub: unknown user $user" >&2; exit 2; }
printf 'target=%s uid=%s\n' "$user" "$user_uid" >> "$home/.rift-sudo-targets.log"
export RIFT_STUB_UID="$user_uid"
exec "${cmd[@]}"
SCRIPT

cat > "$test_dir/commands/id" <<'SCRIPT'
#!/bin/bash
if [[ "${1:-}" == "-u" && "$#" -eq 1 && -n "${RIFT_STUB_UID:-}" ]]; then
    printf '%s\n' "$RIFT_STUB_UID"
    exit 0
fi
exec /usr/bin/id "$@"
SCRIPT

cat > "$test_dir/commands/dscl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
users="${RIFT_TEST_DS_USERS:?}"
if [[ "${1:-}" == "." && "${2:-}" == "-list" && "${3:-}" == "/Users" && "${4:-}" == "UniqueID" && "$#" -eq 4 ]]; then
    while IFS=$'\t' read -r name uid home; do
        [[ -n "$name" ]] || continue
        printf '%s %s\n' "$name" "$uid"
    done < "$users"
    exit 0
fi
if [[ "${1:-}" == "." && "${2:-}" == "-read" && "${4:-}" == "NFSHomeDirectory" && "$#" -eq 4 ]]; then
    user="${3#/Users/}"
    while IFS=$'\t' read -r name uid home; do
        if [[ "$name" == "$user" ]]; then
            printf 'NFSHomeDirectory: %s\n' "$home"
            exit 0
        fi
    done < "$users"
    echo "dscl stub: no such user $user" >&2
    exit 1
fi
echo "dscl stub: unexpected arguments: $*" >&2
exit 2
SCRIPT

cat > "$test_dir/commands/shasum" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
if [[ "${RIFT_TEST_SHASUM_HOLD_UNLOCKED:-}" == 1 && -n "${HOME:-}" && -n "${RIFT_APPLICATIONS_DIR:-}" ]]; then
    held="$HOME/.rift-shasum-held"
    release="$HOME/.rift-shasum-release"
    lock="$RIFT_APPLICATIONS_DIR/.Rift Fork.app.lock"
    if [[ ! -e "$held" && -f "$lock" ]] &&
        /usr/bin/perl -e 'use Fcntl qw(:flock); open(my $fh, "+<", $ARGV[0]) or exit 2; exit(flock($fh, LOCK_EX | LOCK_NB) ? 0 : 1);' "$lock"; then
        : > "$held"
        waited=0
        while (( waited < 400 )) && [[ ! -e "$release" ]]; do
            sleep 0.05
            waited=$((waited + 1))
        done
    fi
fi
exec /usr/bin/shasum "$@"
SCRIPT

cat > "$test_dir/commands/brew" <<'SCRIPT'
#!/bin/bash
printf '%s\n' "$*" >> "${HOME:?}/.rift-brew.log"
if [[ "${1:-}:${2:-}" == services:info ]]; then
    printf '[{"loaded":false,"registered":false}]\n'
fi
exit 0
SCRIPT

chmod +x "$test_dir/commands/launchctl" "$test_dir/commands/curl" "$test_dir/commands/sudo" \
    "$test_dir/commands/shasum" "$test_dir/commands/brew" "$test_dir/commands/id" \
    "$test_dir/commands/dscl"

cdhash_of() {
    /usr/bin/codesign -dv --verbose=4 "$1" 2>&1 | sed -n 's/^CDHash=//p'
}

swap_source="$repo/rift-app/swap.c"
if [[ ! -f "$swap_source" ]]; then
    # Temporary fixture fallback until rift-app/swap.c is integrated from the core change.
    swap_source="$test_dir/fixtures/swap.c"
    cat > "$swap_source" <<'C'
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/stdio.h>

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s A B\n", argv[0]);
        return 2;
    }
    if (renamex_np(argv[1], argv[2], RENAME_SWAP) != 0) {
        fprintf(stderr, "rift-swap: %s\n", strerror(errno));
        return 1;
    }
    return 0;
}
C
fi

make_app_fixture() {
    local name="$1" revision="$2"
    local bundle_id="${3:-local.rift-fork}"
    local daemon_version="${4:-}"
    local cli_version="${5:-}"
    local arch="${6:-arm64}"
    local fixture="$test_dir/fixtures/$name"
    local app="$fixture/Rift Fork.app"
    local short_revision="${revision:0:12}"

    rm -rf "$fixture"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp "$repo/rift-app/Resources/Rift.icns" "$app/Contents/Resources/Rift.icns"
    cp "$repo/rift-app/Resources/Assets.car" "$app/Contents/Resources/Assets.car"
    [[ -n "$daemon_version" ]] || daemon_version="rift 0.8.2+$short_revision"
    [[ -n "$cli_version" ]] || cli_version="rift-cli 0.8.2+$short_revision"
    cat > "$fixture/main.c" <<C
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "--version") == 0) {
        const char *name = strrchr(argv[0], '/');
        name = name ? name + 1 : argv[0];
        puts(strcmp(name, "rift-cli") == 0 ? "$cli_version" : "$daemon_version");
        return 0;
    }
    return 1;
}
C
    /usr/bin/clang -arch "$arch" -o "$app/Contents/MacOS/rift" "$fixture/main.c"
    cp "$app/Contents/MacOS/rift" "$app/Contents/MacOS/rift-cli"
    /usr/bin/clang -O2 -Wall -Wextra -arch arm64 -o "$app/Contents/MacOS/rift-swap" "$swap_source"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>rift</string>
    <key>CFBundleIconFile</key><string>Rift</string>
    <key>CFBundleIconName</key><string>Rift</string>
    <key>CFBundleIdentifier</key><string>$bundle_id</string>
    <key>CFBundleName</key><string>Rift Fork</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>RiftBuildRevision</key><string>$revision</string>
</dict>
</plist>
PLIST
    /usr/bin/codesign --force --sign - --identifier local.rift-fork.swap \
        "$app/Contents/MacOS/rift-swap" >/dev/null 2>&1
    /usr/bin/codesign --force --sign - --identifier local.rift-fork.cli \
        "$app/Contents/MacOS/rift-cli" >/dev/null 2>&1
    /usr/bin/codesign --force --sign - --identifier local.rift-fork \
        "$app/Contents/MacOS/rift" >/dev/null 2>&1
    /usr/bin/codesign --force --sign - --identifier local.rift-fork \
        "$app" >/dev/null 2>&1
    /usr/bin/codesign --verify --deep --strict "$app" >/dev/null 2>&1 ||
        fail "fixture $name is not a valid signed app"

    cdhash_of "$app" > "$fixture/app.cdhash"
    cdhash_of "$app/Contents/MacOS/rift" > "$fixture/daemon.cdhash"
    cdhash_of "$app/Contents/MacOS/rift-cli" > "$fixture/cli.cdhash"
    cdhash_of "$app/Contents/MacOS/rift-swap" > "$fixture/swap.cdhash"
}

make_broken_copy() {
    local name="$1" source="$2"
    local fixture="$test_dir/fixtures/$name"
    rm -rf "$fixture"
    mkdir -p "$fixture"
    cp -R "$source/Rift Fork.app" "$fixture/Rift Fork.app"
    cp "$source/app.cdhash" "$source/daemon.cdhash" "$source/cli.cdhash" \
        "$source/swap.cdhash" "$fixture/"
}

make_failing_swap_fixture() {
    local name="$1" source="$2"
    local fixture="$test_dir/fixtures/$name"
    local app="$fixture/Rift Fork.app"
    rm -rf "$fixture"
    mkdir -p "$fixture"
    cp -R "$source/Rift Fork.app" "$app"
    cp "$source/app.cdhash" "$source/daemon.cdhash" "$source/cli.cdhash" \
        "$source/swap.cdhash" "$fixture/"
    cat > "$fixture/failing-swap.c" <<'C'
#include <stdio.h>
int main(int argc, char **argv) {
    (void)argc;
    (void)argv;
    fprintf(stderr, "rift-swap: simulated failure\n");
    return 1;
}
C
    /usr/bin/clang -O2 -Wall -Wextra -arch arm64 \
        -o "$app/Contents/MacOS/rift-swap" "$fixture/failing-swap.c"
    /usr/bin/codesign --force --sign - --identifier local.rift-fork.swap \
        "$app/Contents/MacOS/rift-swap" >/dev/null 2>&1
    /usr/bin/codesign --force --sign - --identifier local.rift-fork \
        "$app" >/dev/null 2>&1
    /usr/bin/codesign --verify --deep --strict "$app" >/dev/null 2>&1 ||
        fail "fixture $name is not a valid signed app"
    cdhash_of "$app" > "$fixture/app.cdhash"
    cdhash_of "$app/Contents/MacOS/rift" > "$fixture/daemon.cdhash"
    cdhash_of "$app/Contents/MacOS/rift-cli" > "$fixture/cli.cdhash"
    cdhash_of "$app/Contents/MacOS/rift-swap" > "$fixture/swap.cdhash"
}

make_interrupting_swap_fixture() {
    local name="$1" source="$2" only_second="${3:-0}"
    local fixture="$test_dir/fixtures/$name"
    local app="$fixture/Rift Fork.app"
    local -a flags
    rm -rf "$fixture"
    mkdir -p "$fixture"
    cp -R "$source/Rift Fork.app" "$app"
    cp "$source/app.cdhash" "$source/daemon.cdhash" "$source/cli.cdhash" \
        "$source/swap.cdhash" "$fixture/"
    cat > "$fixture/interrupting-swap.c" <<'C'
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    if (renamex_np(argv[1], argv[2], RENAME_SWAP) != 0) {
        fprintf(stderr, "rift-swap: %s\n", strerror(errno));
        return 1;
    }
#ifdef ONLY_SECOND
    if (strstr(argv[2], ".Rift Fork.app.previous") != NULL) kill(getppid(), SIGTERM);
#else
    kill(getppid(), SIGTERM);
#endif
    return 0;
}
C
    flags=(-O2 -Wall -Wextra -arch arm64)
    if [[ "$only_second" == 1 ]]; then flags+=(-DONLY_SECOND); fi
    /usr/bin/clang "${flags[@]}" \
        -o "$app/Contents/MacOS/rift-swap" "$fixture/interrupting-swap.c"
    /usr/bin/codesign --force --sign - --identifier local.rift-fork.swap \
        "$app/Contents/MacOS/rift-swap" >/dev/null 2>&1
    /usr/bin/codesign --force --sign - --identifier local.rift-fork \
        "$app" >/dev/null 2>&1
    /usr/bin/codesign --verify --deep --strict "$app" >/dev/null 2>&1 ||
        fail "fixture $name is not a valid signed app"
    cdhash_of "$app" > "$fixture/app.cdhash"
    cdhash_of "$app/Contents/MacOS/rift" > "$fixture/daemon.cdhash"
    cdhash_of "$app/Contents/MacOS/rift-cli" > "$fixture/cli.cdhash"
    cdhash_of "$app/Contents/MacOS/rift-swap" > "$fixture/swap.cdhash"
}

make_app_fixture first "$first_revision"
make_app_fixture second "$second_revision"
make_app_fixture third "$third_revision"
make_app_fixture first_alt "$first_revision" local.rift-fork \
    "rift 0.8.3+${first_revision:0:12}" "rift-cli 0.8.3+${first_revision:0:12}"
make_app_fixture wrong_bundle "$first_revision" com.example.not-rift
make_app_fixture dirty "$first_revision" local.rift-fork \
    "rift 0.8.2+${first_revision:0:12}.dirty" "rift-cli 0.8.2+${first_revision:0:12}.dirty"
make_app_fixture extra "$first_revision" local.rift-fork \
    "rift 0.8.2+${first_revision:0:12}-extra" "rift-cli 0.8.2+${first_revision:0:12}-extra"
make_app_fixture mismatch "$first_revision" local.rift-fork \
    "rift 0.8.2+${first_revision:0:12}" "rift-cli 0.8.3+${first_revision:0:12}"
make_app_fixture wrong_binary_revision "$first_revision" local.rift-fork \
    "rift 0.8.2+${second_revision:0:12}" "rift-cli 0.8.2+${second_revision:0:12}"
make_app_fixture wrong_arch "$first_revision" local.rift-fork '' '' x86_64

first="$test_dir/fixtures/first"
second="$test_dir/fixtures/second"
third="$test_dir/fixtures/third"
first_alt="$test_dir/fixtures/first_alt"
wrong_bundle="$test_dir/fixtures/wrong_bundle"
dirty="$test_dir/fixtures/dirty"
extra="$test_dir/fixtures/extra"
mismatch="$test_dir/fixtures/mismatch"
wrong_binary_revision="$test_dir/fixtures/wrong_binary_revision"
wrong_arch="$test_dir/fixtures/wrong_arch"

make_failing_swap_fixture failing_swap "$third"
failing_swap="$test_dir/fixtures/failing_swap"

make_interrupting_swap_fixture interrupt_swap "$third"
interrupt_swap="$test_dir/fixtures/interrupt_swap"
make_interrupting_swap_fixture second_interrupt_swap "$third" 1
second_interrupt_swap="$test_dir/fixtures/second_interrupt_swap"

make_broken_copy mutated "$first"
printf 'x' >> "$test_dir/fixtures/mutated/Rift Fork.app/Contents/MacOS/rift"
mutated="$test_dir/fixtures/mutated"

make_broken_copy missing_cli "$first"
rm -f "$test_dir/fixtures/missing_cli/Rift Fork.app/Contents/MacOS/rift-cli"
missing_cli="$test_dir/fixtures/missing_cli"

make_broken_copy missing_icon "$first"
rm -f "$test_dir/fixtures/missing_icon/Rift Fork.app/Contents/Resources/Rift.icns"
missing_icon="$test_dir/fixtures/missing_icon"
check 'fixture signed app includes the icon resources and plist keys' test \
    "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$first/Rift Fork.app/Contents/Info.plist")" = Rift -a \
    "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$first/Rift Fork.app/Contents/Info.plist")" = Rift -a \
    -f "$first/Rift Fork.app/Contents/Resources/Rift.icns" -a \
    ! -L "$first/Rift Fork.app/Contents/Resources/Rift.icns" -a \
    -f "$first/Rift Fork.app/Contents/Resources/Assets.car" -a \
    ! -L "$first/Rift Fork.app/Contents/Resources/Assets.car"

make_release() {
    local root="$1" fixture="$2" revision="$3"
    local dir="$root/build-${revision:0:12}"
    mkdir -p "$dir"
    tar -czf "$dir/$asset" -C "$fixture" "Rift Fork.app"
    refresh_dir_checksum "$dir" >/dev/null
}

refresh_dir_checksum() {
    local dir="$1"
    local sha
    sha="$(cd "$dir" && shasum -a 256 "$asset" | awk '{print $1}')"
    printf '%s  %s\n' "$sha" "$asset" > "$dir/$asset.sha256"
    printf '%s\n' "$sha" > "$dir/archive.sha"
    printf '%s\n' "$sha"
}

write_pin() {
    local path="$1" revision="$2" sha="$3"
    printf 'REVISION=%s\nSHA256=%s\n' "$revision" "$sha" > "$path"
}

write_release_pin() {
    local path="$1" root="$2" revision="$3"
    local dir="$root/build-${revision:0:12}"
    local sha
    sha="$(refresh_dir_checksum "$dir")"
    write_pin "$path" "$revision" "$sha"
}

happy_releases="$test_dir/releases/happy"
make_release "$happy_releases" "$first" "$first_revision"
make_release "$happy_releases" "$second" "$second_revision"
make_release "$happy_releases" "$third" "$third_revision"
alt_releases="$test_dir/releases/alt"
make_release "$alt_releases" "$first_alt" "$first_revision"
pin_first="$test_dir/pins/first.pin"
pin_second="$test_dir/pins/second.pin"
pin_third="$test_dir/pins/third.pin"
pin_first_alt="$test_dir/pins/first-alt.pin"
write_release_pin "$pin_first" "$happy_releases" "$first_revision"
write_release_pin "$pin_second" "$happy_releases" "$second_revision"
write_release_pin "$pin_third" "$happy_releases" "$third_revision"
write_release_pin "$pin_first_alt" "$alt_releases" "$first_revision"
first_sha="$(cat "$happy_releases/build-${first_revision:0:12}/archive.sha")"
first_alt_sha="$(cat "$alt_releases/build-${first_revision:0:12}/archive.sha")"
third_sha="$(cat "$happy_releases/build-${third_revision:0:12}/archive.sha")"
[[ "$first_sha" != "$first_alt_sha" ]] || fail 'same-revision fixtures produced identical release archives'

make_fake_repo() {
    local name="$1" revision="$2"
    local dir="$test_dir/repos/$name"
    rm -rf "$dir"
    mkdir -p "$dir"
    cp -p "$repo/rift-install.sh" "$dir/rift-install.sh"
    if [[ -d "$repo/rift-app" ]]; then
        cp -R "$repo/rift-app" "$dir/rift-app"
    fi
    if [[ -f "$repo/rift-release.pin" ]]; then
        cp -p "$repo/rift-release.pin" "$dir/rift-release.pin"
    fi
    git -C "$dir" init -q
    git -C "$dir" config user.email test@example.test
    git -C "$dir" config user.name 'Rift Test'
    cat > "$dir/.gitmodules" <<'GITMOD'
[submodule "vendor/rift"]
	path = vendor/rift
	url = https://example.test/owner/rift.git
GITMOD
    git -C "$dir" update-index --add --cacheinfo "160000,$revision,vendor/rift"
    git -C "$dir" add .gitmodules rift-install.sh
    if [[ -d "$dir/rift-app" ]]; then
        git -C "$dir" add rift-app
    fi
    if [[ -f "$dir/rift-release.pin" ]]; then
        git -C "$dir" add rift-release.pin
    fi
    git -C "$dir" -c commit.gpgsign=false -c core.hooksPath=/dev/null \
        commit -q -m 'fixture repo'
}

make_fake_repo first "$first_revision"
make_fake_repo second "$second_revision"
make_fake_repo third "$third_revision"
repo_first="$test_dir/repos/first"
repo_third="$test_dir/repos/third"

fixture_requirement() {
    local component="$1" list="$2"
    local old_ifs="$IFS" fixture hash result="" separator=""
    local -a hashes=()
    IFS=':'
    for fixture in $list; do
        [[ -f "$fixture/$component.cdhash" ]] ||
            fail "missing $component cdhash in $fixture"
        hashes+=("$(cat "$fixture/$component.cdhash")")
    done
    IFS="$old_ifs"
    if [[ "${#hashes[@]}" -eq 1 ]]; then
        printf 'cdhash H"%s"' "${hashes[0]}"
    else
        for hash in "${hashes[@]}"; do
            result="$result$separator(cdhash H\"$hash\")"
            separator=' or '
        done
        printf '(%s)' "$result"
    fi
}

run_install() {
    local account="$1"
    shift
    local requirements="${REQ_FIXTURE:-NONE}"
    local app_source="${APP_SOURCE:-}"
    local source_revision="${SOURCE_REV:-}"
    local applications_dir="${APPS_DIR:-$main_apps}"
    local release_pin="${RELEASE_PIN:-$test_dir/missing.pin}"
    local installer="${INSTALLER:-$repo_first/rift-install.sh}"
    [[ -d "$installer" ]] && installer="$installer/rift-install.sh"
    local releases="${TEST_RELEASES:-$happy_releases}"
    local curl_mode="${CURL_MODE:-}"
    local launch_mode="${LAUNCH_MODE:-}"
    local launch_legacy_program="${LAUNCH_LEGACY_PROGRAM:-}"
    local launch_signal="${LAUNCH_SIGNAL:-}"
    local force_install="${FORCE_INSTALL:-}"
    local dry_run="${DRY_RUN:-}"
    local shasum_hold="${SHASUM_HOLD_UNLOCKED:-}"
    local ds_users="${DS_USERS:-}"
    local sudo_mode="${SUDO_MODE:-}"
    local sudo_fail_user="${SUDO_FAIL_USER:-}"
    local -a env_args

    mkdir -p "$test_dir/accounts/$account" "$test_dir/tmp"
    env_args=(
        "HOME=$test_dir/accounts/$account"
        "TMPDIR=$test_dir/tmp"
        "RIFT_APPLICATIONS_DIR=$applications_dir"
        "RIFT_RELEASE_PIN=$release_pin"
        "RIFT_TEST_RELEASES=$releases"
        "PATH=$test_dir/commands:$PATH"
    )
    if [[ "$requirements" != NONE ]]; then
        env_args+=(
            "RIFT_APP_REQUIREMENT=$(fixture_requirement app "$requirements")"
            "RIFT_DAEMON_REQUIREMENT=$(fixture_requirement daemon "$requirements")"
            "RIFT_CLI_REQUIREMENT=$(fixture_requirement cli "$requirements")"
            "RIFT_SWAP_REQUIREMENT=$(fixture_requirement swap "$requirements")"
        )
    fi
    [[ -z "$app_source" ]] || env_args+=("RIFT_APP_SOURCE=$app_source")
    [[ -z "$source_revision" ]] || env_args+=("RIFT_SOURCE_REVISION=$source_revision")
    [[ -z "$curl_mode" ]] || env_args+=("RIFT_TEST_CURL_MODE=$curl_mode")
    [[ -z "$launch_mode" ]] || env_args+=("RIFT_TEST_LAUNCH_MODE=$launch_mode")
    [[ -z "$launch_legacy_program" ]] || env_args+=("RIFT_TEST_LEGACY_PROGRAM=$launch_legacy_program")
    [[ -z "$launch_signal" ]] || env_args+=("RIFT_TEST_LAUNCH_SIGNAL=$launch_signal")
    [[ -z "$force_install" ]] || env_args+=("RIFT_FORCE_INSTALL=$force_install")
    [[ -z "$dry_run" ]] || env_args+=("RIFT_INSTALL_DRY_RUN=$dry_run")
    [[ -z "$shasum_hold" ]] || env_args+=("RIFT_TEST_SHASUM_HOLD_UNLOCKED=1")
    [[ -z "$ds_users" ]] || env_args+=("RIFT_TEST_DS_USERS=$ds_users")
    [[ -z "$sudo_mode" ]] || env_args+=("RIFT_TEST_SUDO_MODE=$sudo_mode")
    [[ -z "$sudo_fail_user" ]] || env_args+=("RIFT_TEST_SUDO_FAIL_USER=$sudo_fail_user")

    (
        unset RIFT_APP_REQUIREMENT RIFT_DAEMON_REQUIREMENT RIFT_CLI_REQUIREMENT \
            RIFT_SWAP_REQUIREMENT RIFT_APP_SOURCE RIFT_SOURCE_REVISION \
            RIFT_FORCE_INSTALL RIFT_INSTALL_DRY_RUN RIFT_TEST_CURL_MODE \
            RIFT_TEST_LAUNCH_MODE RIFT_TEST_LEGACY_PROGRAM RIFT_TEST_LAUNCH_SIGNAL \
            RIFT_TEST_SHASUM_HOLD_UNLOCKED RIFT_TEST_DS_USERS RIFT_TEST_SUDO_MODE \
            RIFT_TEST_SUDO_FAIL_USER RIFT_STUB_UID
        cd "$test_dir"
        exec env "${env_args[@]}" "$installer" "$@"
    )
}

account_home() { printf '%s\n' "$test_dir/accounts/$1"; }
account_agent() { printf '%s\n' "$test_dir/accounts/$1/Library/LaunchAgents/git.acsandmann.rift.plist"; }
account_bin() { printf '%s\n' "$test_dir/accounts/$1/.local/bin"; }
account_launch_log() { printf '%s\n' "$test_dir/accounts/$1/.rift-launchctl.log"; }
account_curl_log() { printf '%s\n' "$test_dir/accounts/$1/.rift-curl.log"; }
account_sudo_log() { printf '%s\n' "$test_dir/accounts/$1/.rift-sudo.log"; }
account_started_log() { printf '%s\n' "$test_dir/accounts/$1/.rift-started.log"; }
account_restart_marker() { printf '%s\n' "$test_dir/accounts/$1/Library/Application Support/Rift Fork/restart-required"; }

plist_raw() {
    /usr/bin/plutil -extract "$2" raw "$1"
}
plist_has() {
    /usr/bin/plutil -extract "$2" raw "$1" >/dev/null 2>&1
}
app_revision() {
    plist_raw "$1/Contents/Info.plist" RiftBuildRevision
}

file_digest() {
    local path="$1"
    if [[ ! -e "$path" ]]; then
        printf 'ABSENT\n'
        return 0
    fi
    shasum -a 256 "$path" | awk '{print $1}'
}

path_state() {
    local path="$1"
    if [[ -L "$path" ]]; then
        printf 'link:%s\n' "$(readlink "$path")"
    elif [[ -d "$path" ]]; then
        printf 'dir:%s\n' "$(stat -f '%Lp' "$path")"
    elif [[ -f "$path" ]]; then
        printf 'file:%s:%s\n' "$(stat -f '%Lp' "$path")" "$(shasum -a 256 "$path" | awk '{print $1}')"
    else
        printf 'absent\n'
    fi
}

tree_digest() {
    local dir="$1"
    if [[ ! -e "$dir" ]]; then
        printf 'ABSENT\n'
        return 0
    fi
    (
        cd "$dir"
        find . -print | LC_ALL=C sort | while IFS= read -r path; do
            if [[ -L "$path" ]]; then
                printf 'L %s -> %s\n' "$path" "$(readlink "$path")"
            elif [[ -d "$path" ]]; then
                printf 'D %s %s\n' "$path" "$(stat -f '%Lp' "$path")"
            elif [[ -f "$path" ]]; then
                printf 'F %s %s %s\n' "$path" "$(stat -f '%Lp' "$path")" \
                    "$(shasum -a 256 "$path" | awk '{print $1}')"
            fi
        done
    ) | shasum -a 256 | awk '{print $1}'
}

app_content_digest() {
    (cd "$1" && find . -type f -print | LC_ALL=C sort | while IFS= read -r file; do
        printf '%s ' "$file"
        shasum -a 256 "$file" | awk '{print $1}'
    done) | shasum -a 256 | awk '{print $1}'
}

check_provenance() {
    local description="$1" path="$2" expected_revision="$3"
    local expected_source="$4" expected_pin="$5"
    local line count=0 seen_revision=0 seen_source=0 seen_pin=0 seen_digest=0
    local revision="" provenance_source="" pin="" digest="" app_path=""
    if [[ ! -f "$path" || -L "$path" ]]; then
        fail "$description: missing provenance file $path"
    fi
    case "$(basename "$path")" in
        .Rift\ Fork.app.release|Rift\ Fork.app.release) app_path="$(dirname "$path")/Rift Fork.app" ;;
        .Rift\ Fork.app.previous.release) app_path="$(dirname "$path")/.Rift Fork.app.previous" ;;
    esac
    while IFS= read -r line || [[ -n "$line" ]]; do
        count=$((count + 1))
        case "$line" in
            REVISION=*)
                seen_revision=$((seen_revision + 1))
                revision="${line#REVISION=}"
                ;;
            SOURCE=*)
                seen_source=$((seen_source + 1))
                provenance_source="${line#SOURCE=}"
                ;;
            PIN_SHA256=*)
                seen_pin=$((seen_pin + 1))
                pin="${line#PIN_SHA256=}"
                ;;
            APP_SHA256=*)
                seen_digest=$((seen_digest + 1))
                digest="${line#APP_SHA256=}"
                ;;
            *)
                fail "$description: unexpected provenance line in $path: $line"
                ;;
        esac
    done < "$path"
    if (( count != 4 || seen_revision != 1 || seen_source != 1 || seen_pin != 1 || seen_digest != 1 )); then
        fail "$description: malformed provenance in $path"
    fi
    if [[ "$revision" != "$expected_revision" || "$provenance_source" != "$expected_source" || "$pin" != "$expected_pin" ]]; then
        cat "$path" >&2
        fail "$description: provenance mismatch in $path (expected REVISION=$expected_revision SOURCE=$expected_source PIN_SHA256=$expected_pin)"
    fi
    if [[ -n "$app_path" && -d "$app_path" && "$digest" != "$(app_content_digest "$app_path")" ]]; then
        cat "$path" >&2
        fail "$description: provenance digest does not match $app_path"
    fi
    pass "$description"
}

assert_no_leftovers() {
    local apps="$1" description="$2" leftovers
    leftovers="$(find "$apps" -mindepth 1 -maxdepth 1 \
        ! -name 'Rift Fork.app' \
        ! -name '.Rift Fork.app.previous' \
        ! -name '.Rift Fork.app.legacy' \
        ! -name '.Rift Fork.app.lock' \
        ! -name '.Rift Fork.app.release' \
        ! -name '.Rift Fork.app.previous.release' -print)"
    if [[ -n "$leftovers" ]]; then
        printf '%s\n' "$leftovers" >&2
        fail "$description left staging or recovery files behind"
    fi
    pass "$description leaves no staging or recovery leftovers"
}

lock_is_free() {
    local lock="$1"
    /usr/bin/perl -e 'use Fcntl qw(:flock); open(my $fh, "+<", $ARGV[0]) or exit 2; exit(flock($fh, LOCK_EX | LOCK_NB) ? 0 : 1);' "$lock"
}

log_line_count() {
    local path="$1"
    if [[ ! -f "$path" ]]; then
        printf '0\n'
        return 0
    fi
    wc -l < "$path" | tr -d ' '
}

restart_count() {
    local path="$1"
    if [[ ! -f "$path" ]]; then
        printf '0\n'
        return 0
    fi
    grep -Ec '^(bootout|bootstrap|kickstart) ' "$path" || true
}

check_no_sudo() {
    local description="$1" account="$2"
    if [[ -e "$(account_sudo_log "$account")" ]]; then
        cat "$(account_sudo_log "$account")" >&2
        fail "$description invoked sudo"
    fi
    pass "$description did not invoke sudo"
}

check_agent_attached() {
    local description="$1" account="$2" app="$3"
    local agent home wrapper cli
    agent="$(account_agent "$account")"
    home="$(account_home "$account")"
    wrapper="$(account_bin "$account")/rift"
    cli="$(account_bin "$account")/rift-cli"
    [[ -f "$agent" ]] || fail "$description: missing LaunchAgent plist"
    [[ "$(plist_raw "$agent" Label)" == git.acsandmann.rift ]] || fail "$description: wrong Label"
    [[ "$(plist_raw "$agent" ProgramArguments.0)" == "$app/Contents/MacOS/rift" ]] ||
        fail "$description: ProgramArguments does not use the fixed app path"
    if plist_has "$agent" ProgramArguments.1; then
        fail "$description: LaunchAgent passes extra arguments"
    fi
    [[ "$(plist_raw "$agent" RunAtLoad)" == true ]] || fail "$description: RunAtLoad is not true"
    [[ "$(plist_raw "$agent" KeepAlive.Crashed)" == true ]] ||
        fail "$description: KeepAlive.Crashed is not true"
    [[ "$(plist_raw "$agent" LimitLoadToSessionType)" == Aqua ]] ||
        fail "$description: LaunchAgent is not limited to Aqua"
    if plist_has "$agent" Nice; then
        fail "$description: LaunchAgent still sets Nice"
    fi
    if grep -q 'RIFT_PAIR_DIGEST' "$agent"; then
        fail "$description: LaunchAgent still contains a digest"
    fi
    plist_has "$agent" StandardOutPath || fail "$description: missing StandardOutPath"
    plist_has "$agent" StandardErrorPath || fail "$description: missing StandardErrorPath"
    [[ -x "$wrapper" ]] || fail "$description: missing executable rift wrapper"
    [[ -L "$cli" ]] || fail "$description: missing rift-cli symlink"
    [[ "$(readlink "$cli")" == "$app/Contents/MacOS/rift-cli" ]] ||
        fail "$description: rift-cli symlink does not point at the installed app"
    grep -Fq "$home/.local/bin" <(plist_raw "$agent" EnvironmentVariables.PATH) ||
        fail "$description: LaunchAgent PATH lacks ~/.local/bin"
    pass "$description"
}

check_wrapper_runs() {
    local account="$1"
    local home before after
    home="$(account_home "$account")"
    before="$(restart_count "$(account_launch_log "$account")")"
    HOME="$home" PATH="$test_dir/commands:$PATH" "$(account_bin "$account")/rift"
    after="$(restart_count "$(account_launch_log "$account")")"
    if (( after <= before )); then
        fail "rift wrapper did not start the current account agent"
    fi
    pass 'rift wrapper starts or kicks the current account agent'
}

baseline_app=""
baseline_backup=""
baseline_legacy=""
baseline_app_release=""
baseline_backup_release=""
baseline_work_agent=""
baseline_albert_agent=""
baseline_work_wrapper=""
baseline_work_cli=""
baseline_albert_wrapper=""
baseline_albert_cli=""
baseline_work_restarts=""

capture_baseline() {
    baseline_app="$(tree_digest "$main_app")"
    baseline_backup="$(tree_digest "$main_backup")"
    baseline_legacy="$(tree_digest "$main_legacy")"
    baseline_app_release="$(path_state "$main_release")"
    baseline_backup_release="$(path_state "$main_backup_release")"
    baseline_work_agent="$(path_state "$(account_agent work)")"
    baseline_albert_agent="$(path_state "$(account_agent albert)")"
    baseline_work_wrapper="$(path_state "$(account_bin work)/rift")"
    baseline_work_cli="$(path_state "$(account_bin work)/rift-cli")"
    baseline_albert_wrapper="$(path_state "$(account_bin albert)/rift")"
    baseline_albert_cli="$(path_state "$(account_bin albert)/rift-cli")"
    baseline_work_restarts="$(restart_count "$(account_launch_log work)")"
}

assert_baseline_intact() {
    local description="$1"
    [[ "$(tree_digest "$main_app")" == "$baseline_app" ]] ||
        fail "$description changed the installed app"
    [[ "$(tree_digest "$main_backup")" == "$baseline_backup" ]] ||
        fail "$description changed the hidden backup"
    [[ "$(tree_digest "$main_legacy")" == "$baseline_legacy" ]] ||
        fail "$description changed the legacy recovery path"
    [[ "$(path_state "$main_release")" == "$baseline_app_release" ]] ||
        fail "$description changed the installed app provenance"
    [[ "$(path_state "$main_backup_release")" == "$baseline_backup_release" ]] ||
        fail "$description changed the backup provenance"
    [[ "$(path_state "$(account_agent work)")" == "$baseline_work_agent" ]] ||
        fail "$description changed the work LaunchAgent"
    [[ "$(path_state "$(account_agent albert)")" == "$baseline_albert_agent" ]] ||
        fail "$description changed the albert LaunchAgent"
    [[ "$(path_state "$(account_bin work)/rift")" == "$baseline_work_wrapper" ]] ||
        fail "$description changed the work rift wrapper"
    [[ "$(path_state "$(account_bin work)/rift-cli")" == "$baseline_work_cli" ]] ||
        fail "$description changed the work CLI link"
    [[ "$(path_state "$(account_bin albert)/rift")" == "$baseline_albert_wrapper" ]] ||
        fail "$description changed the albert rift wrapper"
    [[ "$(path_state "$(account_bin albert)/rift-cli")" == "$baseline_albert_cli" ]] ||
        fail "$description changed the albert CLI link"
    [[ "$(restart_count "$(account_launch_log work)")" == "$baseline_work_restarts" ]] ||
        fail "$description restarted the work LaunchAgent"
    pass "$description leaves the installed app, backup, provenance, wrappers, links, and agents intact"
}

# Negative default policy: the pinned requirements in signing.env reject an ad hoc app.
default_policy_apps="$test_dir/default-policy-apps"
mkdir -p "$default_policy_apps"
if APPS_DIR="$default_policy_apps" APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE=NONE CURL_MODE=offline INSTALLER="$repo_first" \
    run_install default-policy --update >/dev/null 2>&1; then
    fail 'default signing policy accepted an ad hoc fixture'
fi
pass 'default signing policy rejects an ad hoc fixture'
check 'ad hoc fixture rejection leaves no installed app' test ! -e "$default_policy_apps/Rift Fork.app"
check 'ad hoc fixture rejection leaves no backup' test ! -e "$default_policy_apps/.Rift Fork.app.previous"
check 'ad hoc fixture rejection leaves no legacy app' test ! -e "$default_policy_apps/.Rift Fork.app.legacy"
check 'ad hoc fixture rejection leaves no app provenance' test ! -e "$default_policy_apps/.Rift Fork.app.release"
check 'ad hoc fixture rejection leaves no backup provenance' test ! -e "$default_policy_apps/.Rift Fork.app.previous.release"
check 'ad hoc fixture rejection does not attach the account' test ! -e "$(account_agent default-policy)"
assert_no_leftovers "$default_policy_apps" 'ad hoc fixture rejection'
check_no_sudo 'ad hoc fixture rejection' default-policy

# First install from a pinned release, then attach the first account.
REQ_FIXTURE="$first" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" \
    run_install work || fail 'first remote install failed'
check 'first install creates the signed app at the fixed path' test -d "$main_app"
check 'first install sets the bundle identifier' test "$(plist_raw "$main_app/Contents/Info.plist" CFBundleIdentifier)" = local.rift-fork
check 'first install sets the icon plist keys' test \
    "$(plist_raw "$main_app/Contents/Info.plist" CFBundleIconFile)" = Rift -a \
    "$(plist_raw "$main_app/Contents/Info.plist" CFBundleIconName)" = Rift
check 'first install includes regular icon resources' test \
    -f "$main_app/Contents/Resources/Rift.icns" -a ! -L "$main_app/Contents/Resources/Rift.icns" -a \
    -f "$main_app/Contents/Resources/Assets.car" -a ! -L "$main_app/Contents/Resources/Assets.car"
check 'first install pins the app revision' test "$(app_revision "$main_app")" = "$first_revision"
check 'first install installs a valid signed app' /usr/bin/codesign --verify --deep --strict "$main_app"
check 'first install leaves no backup' test ! -e "$main_backup"
check 'first install leaves no legacy recovery app' test ! -e "$main_legacy"
check 'first install leaves no backup provenance' test ! -e "$main_backup_release"
check_provenance 'first install writes release provenance' "$main_release" "$first_revision" release "$first_sha"
grep -Fq "https://example.test/owner/rift/releases/download/build-${first_revision:0:12}/$asset" \
    "$(account_curl_log work)" || fail 'first install did not download the pinned release archive'
pass 'first install downloads the pinned release archive'
check_agent_attached 'first install attaches the work account' work "$main_app"
grep -q '^bootstrap ' "$(account_launch_log work)" || fail 'first install did not bootstrap the agent'
pass 'first install bootstraps the work agent'
check_no_sudo 'first install' work
check_wrapper_runs work

work_agent_copy="$test_dir/work-agent.initial.plist"
cp "$(account_agent work)" "$work_agent_copy"
work_launch_before="$(log_line_count "$(account_launch_log work)")"

# Second account attaches to the already-installed app without downloading or touching the first agent.
REQ_FIXTURE="$first" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" \
    run_install albert || fail 'second account attach failed'
check_agent_attached 'second account attaches to the installed app' albert "$main_app"
check 'second account leaves the first account LaunchAgent untouched' cmp -s "$work_agent_copy" "$(account_agent work)"
check 'second account does not contact the first account launchd' test "$(log_line_count "$(account_launch_log work)")" = "$work_launch_before"
check 'second account does not download the release archive' test "$(log_line_count "$(account_curl_log albert)")" = 0
grep -q '^bootstrap ' "$(account_launch_log albert)" || fail 'second account did not bootstrap its agent'
pass 'second account bootstraps its own agent'
check_no_sudo 'second account attach' albert
check 'second account attach preserves the installed app' test "$(app_revision "$main_app")" = "$first_revision"

# Idempotent repeat on both accounts: no download and no restart.
for account in work albert; do
    agent_copy="$test_dir/$account-agent.idempotent.plist"
    cp "$(account_agent "$account")" "$agent_copy"
    curl_before="$(log_line_count "$(account_curl_log "$account")")"
    restart_before="$(restart_count "$(account_launch_log "$account")")"
    app_before="$(tree_digest "$main_app")"
    provenance_before="$(path_state "$main_release")"
    REQ_FIXTURE="$first" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
        RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" \
        run_install "$account" || fail "idempotent repeat failed for $account"
    check "idempotent repeat keeps the $account LaunchAgent unchanged" cmp -s "$agent_copy" "$(account_agent "$account")"
    check "idempotent repeat does not restart the $account agent" test "$(restart_count "$(account_launch_log "$account")")" = "$restart_before"
    check "idempotent repeat does not download for $account" test "$(log_line_count "$(account_curl_log "$account")")" = "$curl_before"
    check "idempotent repeat preserves the installed app for $account" test "$(tree_digest "$main_app")" = "$app_before"
    check "idempotent repeat preserves provenance for $account" test "$(path_state "$main_release")" = "$provenance_before"
done
check 'idempotent repeat leaves no backup' test ! -e "$main_backup"
check 'idempotent repeat leaves no legacy app' test ! -e "$main_legacy"
check 'idempotent repeat leaves no backup provenance' test ! -e "$main_backup_release"

# Attach-only does not download or use admin privileges and leaves the shared app alone.
app_digest_before="$(tree_digest "$main_app")"
provenance_before="$(path_state "$main_release")"
REQ_FIXTURE="$first" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$test_dir/missing.pin" TEST_RELEASES="$happy_releases" \
    CURL_MODE=offline run_install attach-only --attach || fail 'attach-only failed'
check_agent_attached 'attach-only configures its account' attach-only "$main_app"
check 'attach-only does not download or contact the network' test "$(log_line_count "$(account_curl_log attach-only)")" = 0
check_no_sudo 'attach-only' attach-only
check 'attach-only leaves the installed app unchanged' test "$(tree_digest "$main_app")" = "$app_digest_before"
check 'attach-only leaves the app provenance unchanged' test "$(path_state "$main_release")" = "$provenance_before"
check 'attach-only leaves the backup absent' test ! -e "$main_backup"
check 'attach-only leaves the backup provenance absent' test ! -e "$main_backup_release"

missing_apps="$test_dir/attach-missing-apps"
mkdir -p "$missing_apps"
if REQ_FIXTURE="$first" APPS_DIR="$missing_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$test_dir/missing.pin" CURL_MODE=offline \
    run_install attach-missing --attach >/dev/null 2>&1; then
    fail 'attach-only succeeded without an installed app'
fi
pass 'attach-only without an installed app fails'
check 'attach-only without an app does not download' test "$(log_line_count "$(account_curl_log attach-missing)")" = 0
check_no_sudo 'failed attach-only' attach-missing
check 'failed attach-only does not create an app' test ! -e "$missing_apps/Rift Fork.app"
check 'failed attach-only does not attach the account' test ! -e "$(account_agent attach-missing)"

# Dry-run verifies the local source without mutating shared or per-account state.
app_before="$(tree_digest "$main_app")"
provenance_before="$(path_state "$main_release")"
DRY_RUN=1 APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install dry-run --update || fail 'dry-run failed'
check 'dry-run leaves the installed app unchanged' test "$(tree_digest "$main_app")" = "$app_before"
check 'dry-run leaves the app provenance unchanged' test "$(path_state "$main_release")" = "$provenance_before"
check 'dry-run leaves the backup provenance absent' test ! -e "$main_backup_release"
check 'dry-run leaves no backup' test ! -e "$main_backup"
check 'dry-run leaves no legacy app' test ! -e "$main_legacy"
check 'dry-run does not create an agent' test ! -e "$(account_agent dry-run)"
check 'dry-run does not create a CLI wrapper' test ! -e "$(account_bin dry-run)/rift"
check 'dry-run does not invoke launchctl' test "$(log_line_count "$(account_launch_log dry-run)")" = 0
check_no_sudo 'dry-run' dry-run

# Update from local source: backup old valid app and restart only the current account via kickstart -k.
cp "$(account_agent work)" "$test_dir/work-agent.before-update.plist"
albert_agent_before="$(file_digest "$(account_agent albert)")"
albert_launch_before="$(log_line_count "$(account_launch_log albert)")"
work_launch_before="$(log_line_count "$(account_launch_log work)")"
work_curl_before="$(log_line_count "$(account_curl_log work)")"
APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install work --update || fail 'update to second revision failed'
check 'update installs the new app revision' test "$(app_revision "$main_app")" = "$second_revision"
check 'update installs a valid signed app' /usr/bin/codesign --verify --deep --strict "$main_app"
check 'update retains the previous app as hidden backup' test "$(app_revision "$main_backup")" = "$first_revision"
check 'update backup is a valid signed app' /usr/bin/codesign --verify --deep --strict "$main_backup"
check_provenance 'update writes local provenance for the new app' "$main_release" "$second_revision" local -
check_provenance 'update moves the prior release provenance to the backup' "$main_backup_release" "$first_revision" release "$first_sha"
check 'update leaves the current LaunchAgent definition unchanged' cmp -s "$test_dir/work-agent.before-update.plist" "$(account_agent work)"
check 'update leaves the other account LaunchAgent untouched' test "$(file_digest "$(account_agent albert)")" = "$albert_agent_before"
check 'update does not touch the other account launchd' test "$(log_line_count "$(account_launch_log albert)")" = "$albert_launch_before"
check 'update does not download for a local source' test "$(log_line_count "$(account_curl_log work)")" = "$work_curl_before"
tail -n "+$((work_launch_before + 1))" "$(account_launch_log work)" | grep -Eq '^kickstart .*-k' ||
    fail 'update did not restart the unchanged agent with kickstart -k'
pass 'update restarts the unchanged current agent with kickstart -k'
check 'update starts the new revision for the current account' \
    test "$(tail -n 1 "$(account_started_log work)")" = "rift 0.8.2+${second_revision:0:12}"
check_no_sudo 'local update' work

# Rollback swaps the app with the hidden backup and restarts the current account.
rollback_launch_before="$(log_line_count "$(account_launch_log work)")"
REQ_FIXTURE="$first:$second" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install work --rollback || fail 'rollback failed'
check 'rollback restores the previous app revision' test "$(app_revision "$main_app")" = "$first_revision"
check 'rollback keeps the newer app as backup' test "$(app_revision "$main_backup")" = "$second_revision"
check 'rollback leaves both apps signed' /usr/bin/codesign --verify --deep --strict "$main_app"
check 'rollback leaves the backup signed' /usr/bin/codesign --verify --deep --strict "$main_backup"
check_provenance 'rollback swaps release provenance into the app' "$main_release" "$first_revision" release "$first_sha"
check_provenance 'rollback swaps local provenance into the backup' "$main_backup_release" "$second_revision" local -
check 'rollback leaves the other account LaunchAgent untouched' test "$(file_digest "$(account_agent albert)")" = "$albert_agent_before"
tail -n "+$((rollback_launch_before + 1))" "$(account_launch_log work)" | grep -Eq '^(bootout|bootstrap|kickstart) ' ||
    fail 'rollback did not restart the current agent'
pass 'rollback restarts the current agent'
check 'rollback starts the restored revision for the current account' \
    test "$(tail -n 1 "$(account_started_log work)")" = "rift 0.8.2+${first_revision:0:12}"
check_no_sudo 'rollback' work

empty_rollback_apps="$test_dir/rollback-empty-apps"
mkdir -p "$empty_rollback_apps"
if REQ_FIXTURE="$first" APPS_DIR="$empty_rollback_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rollback-empty --rollback >/dev/null 2>&1; then
    fail 'rollback succeeded without a backup'
fi
pass 'rollback without a backup fails'
check 'failed rollback leaves no app' test ! -e "$empty_rollback_apps/Rift Fork.app"
check 'failed rollback leaves no backup' test ! -e "$empty_rollback_apps/.Rift Fork.app.previous"
check_no_sudo 'failed rollback' rollback-empty
check 'failed rollback does not attach the account' test ! -e "$(account_agent rollback-empty)"

# Roll forward again so the failure tests have baselines for both current app and backup.
APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install work --update || fail 'roll-forward update failed'
check 'roll-forward update restores the newer app' test "$(app_revision "$main_app")" = "$second_revision"
check 'roll-forward update keeps the older app as backup' test "$(app_revision "$main_backup")" = "$first_revision"
check_provenance 'roll-forward writes local provenance for the new app' "$main_release" "$second_revision" local -
check_provenance 'roll-forward moves release provenance to the backup' "$main_backup_release" "$first_revision" release "$first_sha"

# Legacy invalid app is moved to hidden recovery, not silently deleted, and the old agent is backed up.
legacy_apps="$test_dir/legacy-apps"
mkdir -p "$legacy_apps/Rift Fork.app/Contents"
printf 'legacy-app-marker\n' > "$legacy_apps/Rift Fork.app/Contents/legacy-marker"
legacy_home="$test_dir/accounts/legacy-user"
mkdir -p "$legacy_home/Library/LaunchAgents"
cat > "$legacy_home/Library/LaunchAgents/git.acsandmann.rift.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
    <key>Label</key><string>git.acsandmann.rift</string>
    <key>ProgramArguments</key><array><string>/old/path/rift</string></array>
</dict></plist>
PLIST
cp "$legacy_home/Library/LaunchAgents/git.acsandmann.rift.plist" "$test_dir/legacy-agent.previous"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$legacy_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install legacy-user --update || fail 'legacy migration failed'
check 'legacy migration installs the valid pinned app' test "$(app_revision "$legacy_apps/Rift Fork.app")" = "$first_revision"
check 'legacy migration verifies the installed app' /usr/bin/codesign --verify --deep --strict "$legacy_apps/Rift Fork.app"
check 'legacy migration preserves the invalid app at the hidden legacy path' test -f "$legacy_apps/.Rift Fork.app.legacy/Contents/legacy-marker"
check 'legacy migration does not treat the invalid app as backup' test ! -e "$legacy_apps/.Rift Fork.app.previous"
check_provenance 'legacy migration writes local provenance' "$legacy_apps/.Rift Fork.app.release" "$first_revision" local -
check 'legacy migration leaves no backup provenance' test ! -e "$legacy_apps/.Rift Fork.app.previous.release"
check_agent_attached 'legacy migration attaches the account' legacy-user "$legacy_apps/Rift Fork.app"
check 'legacy migration preserves the previous agent plist' cmp -s "$test_dir/legacy-agent.previous" "$legacy_home/Library/LaunchAgents/git.acsandmann.rift.plist.previous"
check_no_sudo 'legacy migration' legacy-user
check 'legacy migration does not download for a local source' test "$(log_line_count "$(account_curl_log legacy-user)")" = 0

# Establish the shared failure baseline: current second revision, backup first revision.
capture_baseline

expect_local_failure() {
    local description="$1" fixture="$2" source_revision="$3" requirements="$4"
    if APP_SOURCE="$fixture/Rift Fork.app" SOURCE_REV="$source_revision" \
        REQ_FIXTURE="$requirements" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
        CURL_MODE=offline run_install work --update >/dev/null 2>&1; then
        fail "$description unexpectedly succeeded"
    fi
    assert_baseline_intact "$description"
    assert_no_leftovers "$main_apps" "$description"
    check "$description releases the install lock" lock_is_free "$main_apps/.Rift Fork.app.lock"
}

expect_local_failure 'ad hoc app under the default pinned policy' "$first" "$first_revision" NONE
expect_local_failure 'app with the wrong bundle identifier' "$wrong_bundle" "$first_revision" "$second:$first:$wrong_bundle"
expect_local_failure 'app with the wrong expected revision' "$second" "$first_revision" "$second:$first"
expect_local_failure 'app whose binaries report the wrong revision' "$wrong_binary_revision" "$first_revision" "$second:$first:$wrong_binary_revision"
expect_local_failure 'app with a .dirty version suffix' "$dirty" "$first_revision" "$second:$first:$dirty"
expect_local_failure 'app with an extra version suffix' "$extra" "$first_revision" "$second:$first:$extra"
expect_local_failure 'app with mismatched daemon and CLI versions' "$mismatch" "$first_revision" "$second:$first:$mismatch"
expect_local_failure 'app built for the wrong architecture' "$wrong_arch" "$first_revision" "$second:$first:$wrong_arch"
expect_local_failure 'app whose binary was modified after signing' "$mutated" "$first_revision" "$second:$first"
expect_local_failure 'app missing its CLI binary' "$missing_cli" "$first_revision" "$second:$first"
expect_local_failure 'app missing its icon resource' "$missing_icon" "$first_revision" "$second:$first:$missing_icon"
expect_local_failure 'app that does not satisfy the pinned requirements' "$first" "$first_revision" "$second"
expect_local_failure 'app whose swap helper fails' "$failing_swap" "$third_revision" "$second:$first:$failing_swap"
check 'failed swap keeps the current app revision' test "$(app_revision "$main_app")" = "$second_revision"
check 'failed swap keeps the previous backup revision' test "$(app_revision "$main_backup")" = "$first_revision"
check_provenance 'failed swap keeps current app provenance' "$main_release" "$second_revision" local -
check_provenance 'failed swap keeps backup provenance' "$main_backup_release" "$first_revision" release "$first_sha"

expect_remote_failure() {
    local description="$1" releases="$2" pin="$3" curl_mode="${4:-}"
    if TEST_RELEASES="$releases" RELEASE_PIN="$pin" CURL_MODE="$curl_mode" \
        REQ_FIXTURE="$second:$first:$third" APPS_DIR="$main_apps" INSTALLER="$repo_third" \
        run_install work >/dev/null 2>&1; then
        fail "$description unexpectedly succeeded"
    fi
    assert_baseline_intact "$description"
}

for mode in timeout offline server-error; do
    expect_remote_failure "remote install with $mode network failure" \
        "$happy_releases" "$pin_third" "$mode"
done

expect_remote_failure 'remote install with a missing release pin' \
    "$happy_releases" "$test_dir/pins/missing.pin"

printf '' > "$test_dir/pins/empty.pin"
printf 'REVISION=%s\n' "$third_revision" > "$test_dir/pins/missing-sha.pin"
printf 'SHA256=%s\n' "$third_sha" > "$test_dir/pins/missing-revision.pin"
printf 'REVISION=not-a-revision\nSHA256=%s\n' "$third_sha" > "$test_dir/pins/bad-revision-format.pin"
printf 'REVISION=%s\nSHA256=%s\n' "$first_revision" "$third_sha" > "$test_dir/pins/revision-mismatch.pin"
printf 'REVISION=%s\nSHA256=not-a-checksum\n' "$third_revision" > "$test_dir/pins/bad-checksum-format.pin"
printf 'REVISION=%s\nSHA256=%s\n' "$third_revision" "${third_sha%?}" > "$test_dir/pins/short-checksum.pin"
printf 'REVISION=%s\nSHA256=%064d\n' "$third_revision" 0 > "$test_dir/pins/wrong-checksum.pin"
printf 'REVISION=\nREVISION=%s\nSHA256=%s\n' "$third_revision" "$third_sha" > "$test_dir/pins/duplicate-revision-empty.pin"
printf 'REVISION=%s\nREVISION=%s\nSHA256=%s\n' "$third_revision" "$third_revision" "$third_sha" > "$test_dir/pins/duplicate-revision.pin"
printf 'REVISION=%s\nSHA256=\nSHA256=%s\n' "$third_revision" "$third_sha" > "$test_dir/pins/duplicate-sha-empty.pin"
printf 'REVISION=%s\nSHA256=%s\nSHA256=%s\n' "$third_revision" "$third_sha" "$third_sha" > "$test_dir/pins/duplicate-sha.pin"
for pin_name in empty missing-sha missing-revision bad-revision-format revision-mismatch bad-checksum-format short-checksum wrong-checksum \
    duplicate-revision-empty duplicate-revision duplicate-sha-empty duplicate-sha; do
    expect_remote_failure "remote install with invalid pin $pin_name" \
        "$happy_releases" "$test_dir/pins/$pin_name.pin"
done

third_release_dir_name="build-${third_revision:0:12}"

not_tar_root="$test_dir/releases/not-tar"
mkdir -p "$not_tar_root/$third_release_dir_name"
printf 'this is not a tar archive\n' > "$not_tar_root/$third_release_dir_name/$asset"
write_release_pin "$test_dir/pins/not-tar.pin" "$not_tar_root" "$third_revision"
expect_remote_failure 'remote install with a malformed archive' \
    "$not_tar_root" "$test_dir/pins/not-tar.pin"

extra_stage="$test_dir/stage-extra"
mkdir -p "$extra_stage"
cp -R "$third/Rift Fork.app" "$extra_stage/Rift Fork.app"
printf 'outside the app\n' > "$extra_stage/evil.txt"
extra_root="$test_dir/releases/extra-member"
mkdir -p "$extra_root/$third_release_dir_name"
tar -czf "$extra_root/$third_release_dir_name/$asset" -C "$extra_stage" "Rift Fork.app" evil.txt
write_release_pin "$test_dir/pins/extra-member.pin" "$extra_root" "$third_revision"
expect_remote_failure 'remote install with an archive member outside the app' \
    "$extra_root" "$test_dir/pins/extra-member.pin"

symlink_stage="$test_dir/stage-symlink"
mkdir -p "$symlink_stage"
cp -R "$third/Rift Fork.app" "$symlink_stage/Rift Fork.app"
ln -s ../../../outside "$symlink_stage/Rift Fork.app/escape"
symlink_root="$test_dir/releases/symlink-escape"
mkdir -p "$symlink_root/$third_release_dir_name"
tar -czf "$symlink_root/$third_release_dir_name/$asset" -C "$symlink_stage" "Rift Fork.app"
write_release_pin "$test_dir/pins/symlink-escape.pin" "$symlink_root" "$third_revision"
expect_remote_failure 'remote install with a symlink escape in the archive' \
    "$symlink_root" "$test_dir/pins/symlink-escape.pin"

missing_asset_root="$test_dir/releases/missing-asset"
mkdir -p "$missing_asset_root/$third_release_dir_name"
write_pin "$test_dir/pins/missing-asset.pin" "$third_revision" "$third_sha"
expect_remote_failure 'remote install when the release archive is missing' \
    "$missing_asset_root" "$test_dir/pins/missing-asset.pin"

# Provenance distinguishes locally built and released payloads with the same revision.
provenance_apps="$test_dir/provenance-apps"
mkdir -p "$provenance_apps"
first_tree="$(tree_digest "$first/Rift Fork.app")"
first_alt_tree="$(tree_digest "$first_alt/Rift Fork.app")"
if [[ "$first_tree" == "$first_alt_tree" ]]; then
    fail 'same-revision fixture payloads are identical'
fi
pass 'same-revision fixtures have different signed payloads'

APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$provenance_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install provenance-local --update || fail 'local provenance install failed'
check_provenance 'local install writes local provenance' \
    "$provenance_apps/.Rift Fork.app.release" "$first_revision" local -
check 'local install payload matches the local fixture' \
    test "$(tree_digest "$provenance_apps/Rift Fork.app")" = "$first_tree"

REQ_FIXTURE="$first:$first_alt" APPS_DIR="$provenance_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first_alt" TEST_RELEASES="$alt_releases" \
    run_install provenance-local --update || fail 'remote same-revision install over local provenance failed'
check 'remote install over local provenance replaces the same-revision payload' \
    test "$(tree_digest "$provenance_apps/Rift Fork.app")" = "$first_alt_tree"
check_provenance 'remote install over local provenance writes release provenance' \
    "$provenance_apps/.Rift Fork.app.release" "$first_revision" release "$first_alt_sha"
check_provenance 'remote install moves local provenance to the backup' \
    "$provenance_apps/.Rift Fork.app.previous.release" "$first_revision" local -
grep -Fq "https://example.test/owner/rift/releases/download/build-${first_revision:0:12}/$asset" \
    "$(account_curl_log provenance-local)" || fail 'remote same-revision install did not download the pinned release'
pass 'remote same-revision install downloads the pin-selected release instead of skipping a local build'

APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first:$first_alt" APPS_DIR="$provenance_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install provenance-local --update || fail 'local same-revision install over release provenance failed'
check 'local install over release provenance replaces the payload' \
    test "$(tree_digest "$provenance_apps/Rift Fork.app")" = "$first_tree"
check_provenance 'local install over release provenance writes local provenance' \
    "$provenance_apps/.Rift Fork.app.release" "$first_revision" local -
check_provenance 'local install moves release provenance to the backup' \
    "$provenance_apps/.Rift Fork.app.previous.release" "$first_revision" release "$first_alt_sha"

APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first:$first_alt" APPS_DIR="$provenance_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install provenance-local --update || fail 'matching local provenance repeat failed'
check_provenance 'matching local provenance repeat keeps backup provenance' \
    "$provenance_apps/.Rift Fork.app.previous.release" "$first_revision" release "$first_alt_sha"

FORCE_INSTALL=1 APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first:$first_alt" APPS_DIR="$provenance_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install provenance-local --update || fail 'forced local install failed'
check_provenance 'forced local install rewrites app provenance' \
    "$provenance_apps/.Rift Fork.app.release" "$first_revision" local -
check_provenance 'forced local install moves the previous local app to backup' \
    "$provenance_apps/.Rift Fork.app.previous.release" "$first_revision" local -

provenance2_apps="$test_dir/provenance-two-apps"
mkdir -p "$provenance2_apps"
REQ_FIXTURE="$first" APPS_DIR="$provenance2_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" \
    run_install provenance-two --update || fail 'first same-revision release install failed'
check_provenance 'first same-revision release writes provenance' \
    "$provenance2_apps/.Rift Fork.app.release" "$first_revision" release "$first_sha"
provenance_curl_before="$(log_line_count "$(account_curl_log provenance-two)")"

REQ_FIXTURE="$first:$first_alt" APPS_DIR="$provenance2_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first_alt" TEST_RELEASES="$alt_releases" \
    run_install provenance-two --update || fail 'second same-revision release install failed'
check 'second same-revision release replaces the payload instead of skipping' \
    test "$(tree_digest "$provenance2_apps/Rift Fork.app")" = "$first_alt_tree"
check_provenance 'second same-revision release updates provenance to the new pin' \
    "$provenance2_apps/.Rift Fork.app.release" "$first_revision" release "$first_alt_sha"
check_provenance 'second same-revision release moves the first release provenance to backup' \
    "$provenance2_apps/.Rift Fork.app.previous.release" "$first_revision" release "$first_sha"
check 'second same-revision release downloads instead of skipping' \
    test "$(log_line_count "$(account_curl_log provenance-two)")" -gt "$provenance_curl_before"

provenance_curl_before="$(log_line_count "$(account_curl_log provenance-two)")"
REQ_FIXTURE="$first:$first_alt" APPS_DIR="$provenance2_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first_alt" TEST_RELEASES="$alt_releases" \
    run_install provenance-two --update || fail 'matching-provenance repeat failed'
check 'matching release provenance repeat skips the download' \
    test "$(log_line_count "$(account_curl_log provenance-two)")" = "$provenance_curl_before"
check_provenance 'matching release provenance repeat keeps provenance' \
    "$provenance2_apps/.Rift Fork.app.release" "$first_revision" release "$first_alt_sha"

rm -f -- "$provenance2_apps/.Rift Fork.app.release"
REQ_FIXTURE="$first:$first_alt" APPS_DIR="$provenance2_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first_alt" TEST_RELEASES="$alt_releases" \
    run_install provenance-two --update || fail 'missing-provenance reinstall failed'
check 'missing release provenance forces a download even for the same revision' \
    test "$(log_line_count "$(account_curl_log provenance-two)")" -gt "$provenance_curl_before"
check_provenance 'missing release provenance is rewritten after reinstall' \
    "$provenance2_apps/.Rift Fork.app.release" "$first_revision" release "$first_alt_sha"
check_no_sudo 'same-revision provenance installs' provenance-two

# Update holds the shared lock through attach, not only through the app swap.
lock_apps="$test_dir/lock-apps"
mkdir -p "$lock_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$lock_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install lock-user --update || fail 'lock test setup install failed'
lock_home="$(account_home lock-user)"
lock_started="$lock_home/.rift-attach-started"
lock_release="$lock_home/.rift-attach-release"
(
    APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
        REQ_FIXTURE="$first:$second" APPS_DIR="$lock_apps" INSTALLER="$repo_first" \
        CURL_MODE=offline LAUNCH_MODE=hold-attach run_install lock-user --update
) > "$test_dir/lock-update.log" 2>&1 &
lock_update_pid=$!
waited=0
while (( waited < 200 )) && [[ ! -e "$lock_started" ]]; do
    sleep 0.05
    waited=$((waited + 1))
done
if [[ ! -e "$lock_started" ]]; then
    kill "$lock_update_pid" 2>/dev/null || true
    wait "$lock_update_pid" 2>/dev/null || true
    cat "$test_dir/lock-update.log" >&2
    fail 'update did not reach the attach restart step'
fi
if lock_is_free "$lock_apps/.Rift Fork.app.lock"; then
    : > "$lock_release"
    wait "$lock_update_pid" 2>/dev/null || true
    fail 'update released the shared lock before attach finished'
fi
pass 'update holds the shared lock through attach'
: > "$lock_release"
lock_update_status=0
wait "$lock_update_pid" || lock_update_status=$?
if [[ "$lock_update_status" != 0 ]]; then
    cat "$test_dir/lock-update.log" >&2
    fail 'update failed after attach was released'
fi
check 'update releases the shared lock after attach completes' \
    lock_is_free "$lock_apps/.Rift Fork.app.lock"
check 'locked update installs the new app' test "$(app_revision "$lock_apps/Rift Fork.app")" = "$second_revision"
check_provenance 'locked update writes new app provenance' \
    "$lock_apps/.Rift Fork.app.release" "$second_revision" local -
check_provenance 'locked update writes backup provenance' \
    "$lock_apps/.Rift Fork.app.previous.release" "$first_revision" local -

# A rejected kickstart keeps a restart marker so a later attach retries even with the same app.
retry_apps="$test_dir/retry-apps"
mkdir -p "$retry_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$retry_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install retry-user --update || fail 'kickstart retry setup install failed'
retry_home="$(account_home retry-user)"
retry_agent="$(account_agent retry-user)"
retry_marker="$(account_restart_marker retry-user)"
retry_agent_copy="$test_dir/retry-agent.initial.plist"
cp "$retry_agent" "$retry_agent_copy"
if APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$retry_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline LAUNCH_MODE=reject-kickstart-once \
    run_install retry-user --update > "$test_dir/retry-update.log" 2>&1; then
    fail 'update with a rejected kickstart unexpectedly succeeded'
fi
pass 'update reports failure when kickstart is rejected'
check 'rejected kickstart still installs the new app' \
    test "$(app_revision "$retry_apps/Rift Fork.app")" = "$second_revision"
check 'rejected kickstart leaves the existing LaunchAgent unchanged' \
    cmp -s "$retry_agent_copy" "$retry_agent"
check 'rejected kickstart keeps the existing agent loaded' \
    test -f "$retry_home/.rift-agent-loaded"
check 'rejected kickstart leaves a pending restart marker' test -f "$retry_marker"
check_provenance 'rejected kickstart keeps new app provenance' \
    "$retry_apps/.Rift Fork.app.release" "$second_revision" local -
check_provenance 'rejected kickstart keeps backup provenance' \
    "$retry_apps/.Rift Fork.app.previous.release" "$first_revision" local -
check_no_sudo 'rejected kickstart update' retry-user

retry_restarts_before="$(restart_count "$(account_launch_log retry-user)")"
REQ_FIXTURE="$first:$second" APPS_DIR="$retry_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install retry-user --attach || fail 'attach retry after rejected kickstart failed'
check 'attach retry restarts the pending agent' \
    test "$(restart_count "$(account_launch_log retry-user)")" -gt "$retry_restarts_before"
check 'attach retry clears the pending restart marker' test ! -e "$retry_marker"
check 'attach retry starts the installed revision' \
    test "$(tail -n 1 "$(account_started_log retry-user)")" = "rift 0.8.2+${second_revision:0:12}"
retry_restarts_after="$(restart_count "$(account_launch_log retry-user)")"
REQ_FIXTURE="$first:$second" APPS_DIR="$retry_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install retry-user --attach || fail 'idempotent attach after recovery failed'
check 'idempotent attach after marker recovery does not restart the agent' \
    test "$(restart_count "$(account_launch_log retry-user)")" = "$retry_restarts_after"
check 'idempotent attach after marker recovery keeps the marker absent' test ! -e "$retry_marker"

# Failed attach/migration restores the previous service, wrapper, CLI, and plist.
recovery_apps="$test_dir/recovery-apps"
mkdir -p "$recovery_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$recovery_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install recovery-seed --update || fail 'attach recovery seed install failed'

legacy_program="$test_dir/legacy-rift"
cat > "$legacy_program" <<'SCRIPT'
#!/bin/bash
if [[ "${1:-}" == --version ]]; then
    echo 'legacy-rift 0.0.1'
    exit 0
fi
exit 1
SCRIPT
chmod 755 "$legacy_program"

recovery_home="$(account_home recovery-user)"
recovery_agent="$(account_agent recovery-user)"
mkdir -p "$recovery_home/Library/LaunchAgents" "$recovery_home/.local/bin"
cat > "$recovery_agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
    <key>Label</key><string>git.acsandmann.rift</string>
    <key>ProgramArguments</key><array><string>$legacy_program</string></array>
    <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
recovery_agent_snapshot="$test_dir/recovery-agent.plist"
cp "$recovery_agent" "$recovery_agent_snapshot"
recovery_cli_target="$test_dir/legacy-cli-target"
printf 'legacy cli target\n' > "$recovery_cli_target"
ln -s "$recovery_cli_target" "$recovery_home/.local/bin/rift-cli"
recovery_wrapper="$recovery_home/.local/bin/rift"
cat > "$recovery_wrapper" <<'SCRIPT'
#!/bin/bash
echo 'legacy wrapper'
SCRIPT
chmod 755 "$recovery_wrapper"
recovery_wrapper_snapshot="$test_dir/recovery-wrapper.snapshot"
cp -p "$recovery_wrapper" "$recovery_wrapper_snapshot"
: > "$recovery_home/.rift-agent-loaded"
cp "$recovery_agent_snapshot" "$recovery_home/.rift-agent-loaded-plist"

if APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$recovery_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline LAUNCH_MODE=reject-new LAUNCH_LEGACY_PROGRAM="$legacy_program" \
    run_install recovery-user --update > "$test_dir/recovery-update.log" 2>&1; then
    fail 'update with a rejected new agent bootstrap unexpectedly succeeded'
fi
pass 'rejected new agent bootstrap makes the command fail'
check 'rejected attach still installs the new shared app' \
    test "$(app_revision "$recovery_apps/Rift Fork.app")" = "$second_revision"
check_provenance 'rejected attach keeps new shared app provenance' \
    "$recovery_apps/.Rift Fork.app.release" "$second_revision" local -
check_provenance 'rejected attach keeps prior backup provenance' \
    "$recovery_apps/.Rift Fork.app.previous.release" "$first_revision" local -
check 'rejected attach restores the previous wrapper content' \
    cmp -s "$recovery_wrapper_snapshot" "$recovery_wrapper"
check 'rejected attach restores the previous wrapper as a regular executable' \
    test -f "$recovery_wrapper" -a ! -L "$recovery_wrapper" -a -x "$recovery_wrapper"
check 'rejected attach restores the previous CLI symlink' \
    test -L "$recovery_home/.local/bin/rift-cli"
check 'rejected attach restores the previous CLI symlink target' \
    test "$(readlink "$recovery_home/.local/bin/rift-cli")" = "$recovery_cli_target"
check 'rejected attach restores the previous LaunchAgent plist' \
    cmp -s "$recovery_agent_snapshot" "$recovery_agent"
check 'rejected attach restores the previous plist as a regular file' \
    test -f "$recovery_agent" -a ! -L "$recovery_agent"
check 'rejected attach re-bootstraps the previous agent' \
    test -f "$recovery_home/.rift-agent-loaded"
check 'rejected attach re-bootstraps the previous plist content' \
    cmp -s "$recovery_agent_snapshot" "$recovery_home/.rift-agent-loaded-plist"
check 'rejected attach starts the previous service' \
    test "$(tail -n 1 "$(account_started_log recovery-user)")" = 'legacy-rift 0.0.1'
recovery_bootstrap_attempts="$(grep -c '^bootstrap ' "$(account_launch_log recovery-user)" || true)"
if (( recovery_bootstrap_attempts < 2 )); then
    cat "$(account_launch_log recovery-user)" >&2
    fail 'rejected attach did not attempt to re-bootstrap the previous agent'
fi
pass 'rejected attach attempted the new bootstrap and then re-bootstrapped the previous agent'
check 'rejected attach releases the install lock' \
    lock_is_free "$recovery_apps/.Rift Fork.app.lock"
assert_no_leftovers "$recovery_apps" 'rejected attach recovery update'
check_no_sudo 'rejected attach recovery update' recovery-user

# Attach-only also restores an absent wrapper, a regular CLI file, and a plist symlink.
recovery2_home="$(account_home recovery2-user)"
recovery2_agent="$(account_agent recovery2-user)"
recovery2_agent_target="$test_dir/recovery2-legacy-agent.plist"
mkdir -p "$recovery2_home/Library/LaunchAgents" "$recovery2_home/.local/bin"
cat > "$recovery2_agent_target" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
    <key>Label</key><string>git.acsandmann.rift</string>
    <key>ProgramArguments</key><array><string>$legacy_program</string></array>
    <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
ln -s "$recovery2_agent_target" "$recovery2_agent"
recovery2_cli="$recovery2_home/.local/bin/rift-cli"
cat > "$recovery2_cli" <<'SCRIPT'
#!/bin/bash
echo 'legacy regular cli'
SCRIPT
chmod 755 "$recovery2_cli"
recovery2_cli_snapshot="$test_dir/recovery2-cli.snapshot"
cp -p "$recovery2_cli" "$recovery2_cli_snapshot"
: > "$recovery2_home/.rift-agent-loaded"
cp "$recovery2_agent_target" "$recovery2_home/.rift-agent-loaded-plist"
recovery_app_before="$(tree_digest "$recovery_apps/Rift Fork.app")"
recovery_release_before="$(path_state "$recovery_apps/.Rift Fork.app.release")"

if REQ_FIXTURE="$first:$second" APPS_DIR="$recovery_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline LAUNCH_MODE=reject-new LAUNCH_LEGACY_PROGRAM="$legacy_program" \
    run_install recovery2-user --attach > "$test_dir/recovery2-attach.log" 2>&1; then
    fail 'attach-only with a rejected new agent bootstrap unexpectedly succeeded'
fi
pass 'rejected attach-only bootstrap makes the command fail'
check 'rejected attach-only restores an absent wrapper' \
    test ! -e "$recovery2_home/.local/bin/rift" -a ! -L "$recovery2_home/.local/bin/rift"
check 'rejected attach-only restores the previous regular CLI file' \
    cmp -s "$recovery2_cli_snapshot" "$recovery2_cli"
check 'rejected attach-only restores the CLI as a regular file' \
    test -f "$recovery2_cli" -a ! -L "$recovery2_cli"
check 'rejected attach-only restores the previous plist symlink' \
    test -L "$recovery2_agent"
check 'rejected attach-only restores the previous plist symlink target' \
    test "$(readlink "$recovery2_agent")" = "$recovery2_agent_target"
check 'rejected attach-only re-bootstraps the previous agent' \
    test -f "$recovery2_home/.rift-agent-loaded"
check 'rejected attach-only starts the previous service' \
    test "$(tail -n 1 "$(account_started_log recovery2-user)")" = 'legacy-rift 0.0.1'
check 'rejected attach-only leaves the shared app unchanged' \
    test "$(tree_digest "$recovery_apps/Rift Fork.app")" = "$recovery_app_before"
check 'rejected attach-only leaves the shared app provenance unchanged' \
    test "$(path_state "$recovery_apps/.Rift Fork.app.release")" = "$recovery_release_before"
check_no_sudo 'rejected attach-only recovery' recovery2-user

# Failure before any launchd change leaves a loaded legacy service and account files untouched.
prelaunch_apps="$test_dir/prelaunch-apps"
mkdir -p "$prelaunch_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$prelaunch_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install prelaunch-seed --update || fail 'prelaunch seed install failed'
prelaunch_home="$test_dir/accounts/prelaunch-user"
prelaunch_agent="$(account_agent prelaunch-user)"
mkdir -p "$prelaunch_home/Library/LaunchAgents" "$prelaunch_home/.local/bin"
cat > "$prelaunch_agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
    <key>Label</key><string>git.acsandmann.rift</string>
    <key>ProgramArguments</key><array><string>$legacy_program</string></array>
    <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
prelaunch_agent_snapshot="$test_dir/prelaunch-agent.snapshot"
cp -p "$prelaunch_agent" "$prelaunch_agent_snapshot"
prelaunch_wrapper="$prelaunch_home/.local/bin/rift"
cat > "$prelaunch_wrapper" <<'SCRIPT'
#!/bin/bash
echo 'legacy prelaunch wrapper'
SCRIPT
chmod 755 "$prelaunch_wrapper"
ln -s "$legacy_program" "$prelaunch_home/.local/bin/rift-cli"
: > "$prelaunch_home/.rift-agent-loaded"
cp "$prelaunch_agent_snapshot" "$prelaunch_home/.rift-agent-loaded-plist"
printf 'not a directory\n' > "$prelaunch_home/Library/Logs"
prelaunch_agent_state="$(path_state "$prelaunch_agent")"
prelaunch_wrapper_state="$(path_state "$prelaunch_wrapper")"
prelaunch_cli_state="$(path_state "$prelaunch_home/.local/bin/rift-cli")"
if REQ_FIXTURE="$first" APPS_DIR="$prelaunch_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install prelaunch-user --attach \
    > "$test_dir/prelaunch-attach.log" 2>&1; then
    fail 'attach with a regular file at Library/Logs unexpectedly succeeded'
fi
pass 'attach failure before launchd changes makes the command fail'
check 'pre-launchd attach failure restores the previous LaunchAgent' \
    test "$(path_state "$prelaunch_agent")" = "$prelaunch_agent_state"
check 'pre-launchd attach failure restores the previous wrapper' \
    test "$(path_state "$prelaunch_wrapper")" = "$prelaunch_wrapper_state"
check 'pre-launchd attach failure restores the previous CLI link' \
    test "$(path_state "$prelaunch_home/.local/bin/rift-cli")" = "$prelaunch_cli_state"
check 'pre-launchd attach failure leaves no previous agent copy' \
    test ! -e "$prelaunch_agent.previous" -a ! -L "$prelaunch_agent.previous"
check 'pre-launchd attach failure leaves the service loaded' \
    test -f "$prelaunch_home/.rift-agent-loaded"
check 'pre-launchd attach failure keeps the loaded legacy plist' \
    cmp -s "$prelaunch_agent_snapshot" "$prelaunch_home/.rift-agent-loaded-plist"
check 'pre-launchd attach failure does not restart or reload launchd' \
    test "$(restart_count "$(account_launch_log prelaunch-user)")" = 0

# A loaded service with no restorable plist is not booted out and left unloaded.
noplist_apps="$test_dir/noplist-apps"
mkdir -p "$noplist_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$noplist_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install noplist-seed --update || fail 'noplist seed install failed'
noplist_home="$test_dir/accounts/noplist-user"
mkdir -p "$noplist_home"
: > "$noplist_home/.rift-agent-loaded"
if REQ_FIXTURE="$first" APPS_DIR="$noplist_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline LAUNCH_MODE=reject-bootout-once \
    run_install noplist-user --attach > "$test_dir/noplist-attach.log" 2>&1; then
    fail 'attach with a loaded service and no restorable plist unexpectedly succeeded'
fi
pass 'attach with a loaded service and no restorable plist fails'
check 'loaded service without restorable plist stays loaded' \
    test -f "$noplist_home/.rift-agent-loaded"
check 'loaded service without restorable plist is not double-booted-out' \
    test "$(grep -c '^bootout ' "$(account_launch_log noplist-user)" || true)" = 1
check 'failed no-plist attach leaves no LaunchAgent plist' \
    test ! -e "$(account_agent noplist-user)" -a ! -L "$(account_agent noplist-user)"
check 'failed no-plist attach leaves no wrapper' \
    test ! -e "$noplist_home/.local/bin/rift" -a ! -L "$noplist_home/.local/bin/rift"
check 'failed no-plist attach leaves no CLI link' \
    test ! -e "$noplist_home/.local/bin/rift-cli" -a ! -L "$noplist_home/.local/bin/rift-cli"

# An interrupt immediately after the atomic exchange preserves the previous active app in staging.
interrupt_apps="$test_dir/interrupt-apps"
mkdir -p "$interrupt_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$interrupt_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install interrupt-user --update || fail 'interrupt test seed failed'
if APP_SOURCE="$interrupt_swap/Rift Fork.app" SOURCE_REV="$third_revision" \
    REQ_FIXTURE="$first:$interrupt_swap" APPS_DIR="$interrupt_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install interrupt-user --update > "$test_dir/interrupt.log" 2>&1; then
    fail 'interrupted update unexpectedly succeeded'
fi
pass 'interrupted update exits with a failure status'
check 'interrupted exchange leaves the new fixed app in place' \
    test "$(app_revision "$interrupt_apps/Rift Fork.app")" = "$third_revision"
interrupt_stage="$(find "$interrupt_apps" -mindepth 1 -maxdepth 1 -type d -name '.rift-staging.*' | head -n 1)"
[[ -n "$interrupt_stage" ]] || fail 'interrupted exchange did not preserve a staging directory'
check 'interrupted exchange preserves the previous active app in staging' \
    test "$(app_revision "$interrupt_stage/Rift Fork.app")" = "$first_revision"
check 'interrupted exchange preserves the previous app provenance in staging' \
    check_provenance 'preserved recovery provenance' "$interrupt_stage/Rift Fork.app.release" "$first_revision" local -
check 'interrupted exchange leaves a pending restart marker' \
    test -f "$(account_restart_marker interrupt-user)"
rm -rf -- "$interrupt_stage"

# A stale provenance sidecar cannot authorize a different same-revision payload,
# and retrying the already active payload repairs provenance without rotating the distinct backup.
immutable_apps="$test_dir/immutable-apps"
mkdir -p "$immutable_apps"
immutable_a_digest="$(app_content_digest "$first_alt/Rift Fork.app")"
immutable_b_digest="$(app_content_digest "$first/Rift Fork.app")"
if [[ "$immutable_a_digest" == "$immutable_b_digest" ]]; then
    fail 'same-revision fixture content digests are identical'
fi
REQ_FIXTURE="$first:$first_alt" APPS_DIR="$immutable_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first_alt" TEST_RELEASES="$alt_releases" \
    run_install immutable-user --update || fail 'immutable sidecar setup failed'
/usr/bin/chflags uchg "$immutable_apps/.Rift Fork.app.release"
if REQ_FIXTURE="$first:$first_alt" APPS_DIR="$immutable_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" \
    run_install immutable-user --update > "$test_dir/immutable-update.log" 2>&1; then
    /usr/bin/chflags nouchg "$immutable_apps/.Rift Fork.app.release"
    fail 'update with an immutable provenance sidecar unexpectedly succeeded'
fi
/usr/bin/chflags nouchg "$immutable_apps/.Rift Fork.app.release"
pass 'update with an immutable provenance sidecar fails'
check 'failed provenance update leaves the new payload at the fixed path' \
    test "$(tree_digest "$immutable_apps/Rift Fork.app")" = "$first_tree"
check 'failed provenance update leaves the stale sidecar revision' \
    grep -Fxq "REVISION=$first_revision" "$immutable_apps/.Rift Fork.app.release"
check 'failed provenance update leaves the stale sidecar old pin' \
    grep -Fxq "PIN_SHA256=$first_alt_sha" "$immutable_apps/.Rift Fork.app.release"
check 'failed provenance update leaves the stale sidecar old payload digest' \
    grep -Fxq "APP_SHA256=$immutable_a_digest" "$immutable_apps/.Rift Fork.app.release"
check 'failed provenance update keeps the previous payload as distinct backup' \
    test "$(tree_digest "$immutable_apps/.Rift Fork.app.previous")" = "$first_alt_tree"
check_provenance 'failed provenance update writes matching backup provenance' \
    "$immutable_apps/.Rift Fork.app.previous.release" "$first_revision" release "$first_alt_sha"
immutable_backup_tree="$(tree_digest "$immutable_apps/.Rift Fork.app.previous")"
cp "$immutable_apps/.Rift Fork.app.previous.release" "$test_dir/immutable-backup-provenance.before"

immutable_curl_before_old="$(log_line_count "$(account_curl_log immutable-user)")"
if REQ_FIXTURE="$first:$first_alt" APPS_DIR="$immutable_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first_alt" TEST_RELEASES="$alt_releases" CURL_MODE=offline \
    run_install immutable-user --update > "$test_dir/immutable-old-offline.log" 2>&1; then
    fail 'stale sidecar authorized the old pin for a different payload offline'
fi
pass 'stale sidecar does not authorize an old pin for a different payload offline'
check 'old-pin offline retry attempts a download' \
    test "$(log_line_count "$(account_curl_log immutable-user)")" -gt "$immutable_curl_before_old"
check 'old-pin offline retry leaves the active payload unchanged' \
    test "$(tree_digest "$immutable_apps/Rift Fork.app")" = "$first_tree"

immutable_curl_before="$(log_line_count "$(account_curl_log immutable-user)")"
if REQ_FIXTURE="$first:$first_alt" APPS_DIR="$immutable_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" CURL_MODE=offline \
    run_install immutable-user --update > "$test_dir/immutable-offline.log" 2>&1; then
    fail 'stale sidecar authorized a different payload offline'
fi
pass 'stale sidecar does not authorize a different payload offline'
check 'new-pin offline retry attempts a download' \
    test "$(log_line_count "$(account_curl_log immutable-user)")" -gt "$immutable_curl_before"

immutable_curl_before="$(log_line_count "$(account_curl_log immutable-user)")"
REQ_FIXTURE="$first:$first_alt" APPS_DIR="$immutable_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" \
    run_install immutable-user --update || fail 'stale sidecar repair update failed'
check 'stale sidecar repair downloads the pinned payload' \
    test "$(log_line_count "$(account_curl_log immutable-user)")" -gt "$immutable_curl_before"
check_provenance 'stale sidecar repair rewrites matching app provenance' \
    "$immutable_apps/.Rift Fork.app.release" "$first_revision" release "$first_sha"
check 'stale sidecar repair keeps the repaired app payload' \
    test "$(tree_digest "$immutable_apps/Rift Fork.app")" = "$first_tree"
check 'stale sidecar repair preserves the distinct backup payload' \
    test "$(tree_digest "$immutable_apps/.Rift Fork.app.previous")" = "$immutable_backup_tree"
check 'stale sidecar repair leaves app and backup content distinct' \
    test "$(app_content_digest "$immutable_apps/Rift Fork.app")" != "$(app_content_digest "$immutable_apps/.Rift Fork.app.previous")"
check_provenance 'stale sidecar repair keeps distinct backup provenance' \
    "$immutable_apps/.Rift Fork.app.previous.release" "$first_revision" release "$first_alt_sha"
check 'stale sidecar repair preserves backup provenance bytes' \
    cmp -s "$test_dir/immutable-backup-provenance.before" "$immutable_apps/.Rift Fork.app.previous.release"
check 'stale sidecar repair leaves a valid signed backup' \
    /usr/bin/codesign --verify --deep --strict "$immutable_apps/.Rift Fork.app.previous"
check 'stale sidecar repair leaves a valid signed app' \
    /usr/bin/codesign --verify --deep --strict "$immutable_apps/Rift Fork.app"

# A failed backup rotation records a pending restart, so a same-pin retry restarts the daemon.
rotation_apps="$test_dir/rotation-apps"
mkdir -p "$rotation_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$rotation_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rotation-user --update || fail 'rotation seed install failed'
APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$rotation_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rotation-user --update || fail 'rotation second install failed'
/usr/bin/chflags uchg "$rotation_apps/.Rift Fork.app.previous"
if APP_SOURCE="$third/Rift Fork.app" SOURCE_REV="$third_revision" \
    REQ_FIXTURE="$second:$third" APPS_DIR="$rotation_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rotation-user --update > "$test_dir/rotation-fail.log" 2>&1; then
    /usr/bin/chflags nouchg "$rotation_apps/.Rift Fork.app.previous"
    fail 'backup rotation failure unexpectedly succeeded'
fi
/usr/bin/chflags nouchg "$rotation_apps/.Rift Fork.app.previous"
pass 'immutable backup makes rotation fail'
check 'failed rotation leaves the new app at the fixed path' \
    test "$(app_revision "$rotation_apps/Rift Fork.app")" = "$third_revision"
check 'failed rotation preserves the previous active app in staging' \
    test -n "$(find "$rotation_apps" -mindepth 1 -maxdepth 1 -type d -name '.rift-staging.*' -print -quit)"
check 'failed rotation records a pending restart marker' \
    test -f "$(account_restart_marker rotation-user)"
rotation_restarts_before="$(restart_count "$(account_launch_log rotation-user)")"
APP_SOURCE="$third/Rift Fork.app" SOURCE_REV="$third_revision" \
    REQ_FIXTURE="$second:$third" APPS_DIR="$rotation_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rotation-user --update || fail 'same-pin retry after rotation failure failed'
check 'same-pin retry restarts the pending agent' \
    test "$(restart_count "$(account_launch_log rotation-user)")" -gt "$rotation_restarts_before"
check 'same-pin retry clears the pending restart marker' \
    test ! -e "$(account_restart_marker rotation-user)"
check 'same-pin retry starts the installed revision' \
    test "$(tail -n 1 "$(account_started_log rotation-user)")" = "rift 0.8.2+${third_revision:0:12}"

# Apostrophe paths work through the JSON plist writer; symlinked CLI directories are replaced, not followed.
quote_apps="$test_dir/Alice's Apps"
mkdir -p "$quote_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$quote_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install quote-user --update || fail 'apostrophe applications path install failed'
quote_agent="$(account_agent quote-user)"
check 'apostrophe path installs the app' test "$(app_revision "$quote_apps/Rift Fork.app")" = "$first_revision"
check 'apostrophe path is written verbatim to the LaunchAgent' \
    test "$(plist_raw "$quote_agent" ProgramArguments.0)" = "$quote_apps/Rift Fork.app/Contents/MacOS/rift"
check 'apostrophe path CLI link targets the app' \
    test "$(readlink "$(account_bin quote-user)/rift-cli")" = "$quote_apps/Rift Fork.app/Contents/MacOS/rift-cli"

symlink_apps="$test_dir/symlink-apps"
mkdir -p "$symlink_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$symlink_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install symlink-seed --update || fail 'symlink CLI seed install failed'
symlink_home="$(account_home symlink-user)"
old_cli_dir="$test_dir/old-cli-dir"
mkdir -p "$symlink_home/.local/bin" "$old_cli_dir"
ln -s "$old_cli_dir" "$symlink_home/.local/bin/rift-cli"
REQ_FIXTURE="$first" APPS_DIR="$symlink_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install symlink-user --attach || fail 'symlink CLI attach failed'
check 'symlink to a directory is replaced by the app CLI link' \
    test -L "$symlink_home/.local/bin/rift-cli"
check 'replaced directory symlink points at the app CLI' \
    test "$(readlink "$symlink_home/.local/bin/rift-cli")" = "$symlink_apps/Rift Fork.app/Contents/MacOS/rift-cli"
check 'replacing a directory symlink does not write into the old directory' \
    test -z "$(find "$old_cli_dir" -mindepth 1 -print -quit)"

# Concurrent installers serialize on the shared applications lock and leave coherent state.
concurrent_apps="$test_dir/concurrent-apps"
mkdir -p "$concurrent_apps"
(
    APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
        REQ_FIXTURE="$second:$third" APPS_DIR="$concurrent_apps" \
        INSTALLER="$repo_first" CURL_MODE=offline run_install concurrent-one --update
) > "$test_dir/concurrent-one.log" 2>&1 &
concurrent_one=$!
(
    APP_SOURCE="$third/Rift Fork.app" SOURCE_REV="$third_revision" \
        REQ_FIXTURE="$second:$third" APPS_DIR="$concurrent_apps" \
        INSTALLER="$repo_first" CURL_MODE=offline run_install concurrent-two --update
) > "$test_dir/concurrent-two.log" 2>&1 &
concurrent_two=$!
concurrent_one_status=0
wait "$concurrent_one" || concurrent_one_status=$?
concurrent_two_status=0
wait "$concurrent_two" || concurrent_two_status=$?
if [[ "$concurrent_one_status" != 0 ]]; then
    cat "$test_dir/concurrent-one.log" >&2
    fail 'first concurrent installer failed'
fi
if [[ "$concurrent_two_status" != 0 ]]; then
    cat "$test_dir/concurrent-two.log" >&2
    fail 'second concurrent installer failed'
fi
pass 'both concurrent installers succeed'
concurrent_rev="$(app_revision "$concurrent_apps/Rift Fork.app")"
concurrent_backup_rev="$(app_revision "$concurrent_apps/.Rift Fork.app.previous")"
case "$concurrent_rev" in
    "$second_revision"|"$third_revision") ;;
    *) fail "concurrent install left an unexpected app revision: $concurrent_rev" ;;
esac
if [[ "$concurrent_backup_rev" == "$concurrent_rev" ]]; then
    fail 'concurrent install left the same revision in app and backup'
fi
case "$concurrent_backup_rev" in
    "$second_revision"|"$third_revision") ;;
    *) fail "concurrent install left an unexpected backup revision: $concurrent_backup_rev" ;;
esac
pass 'concurrent installers leave a valid app and the other revision as backup'
check 'concurrent install leaves a valid signed app' /usr/bin/codesign --verify --deep --strict "$concurrent_apps/Rift Fork.app"
check 'concurrent install leaves a valid signed backup' /usr/bin/codesign --verify --deep --strict "$concurrent_apps/.Rift Fork.app.previous"
check_provenance 'concurrent install writes matching app provenance' \
    "$concurrent_apps/.Rift Fork.app.release" "$concurrent_rev" local -
check_provenance 'concurrent install writes matching backup provenance' \
    "$concurrent_apps/.Rift Fork.app.previous.release" "$concurrent_backup_rev" local -
check_agent_attached 'first concurrent account is attached' concurrent-one "$concurrent_apps/Rift Fork.app"
check_agent_attached 'second concurrent account is attached' concurrent-two "$concurrent_apps/Rift Fork.app"
check_no_sudo 'first concurrent install' concurrent-one
check_no_sudo 'second concurrent install' concurrent-two
assert_no_leftovers "$concurrent_apps" 'concurrent install'

# TERM after replacement bootstrap restores the previous account files and loaded service.
signal_apps="$test_dir/signal-apps"
mkdir -p "$signal_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$signal_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install signal-seed --update || fail 'signal test seed failed'
signal_update_home="$(account_home signal-update)"
signal_update_agent="$(account_agent signal-update)"
mkdir -p "$signal_update_home/Library/LaunchAgents" "$signal_update_home/.local/bin"
cat > "$signal_update_agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
    <key>Label</key><string>git.acsandmann.rift</string>
    <key>ProgramArguments</key><array><string>$legacy_program</string></array>
    <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
signal_update_agent_snapshot="$test_dir/signal-update-agent.snapshot"
cp "$signal_update_agent" "$signal_update_agent_snapshot"
signal_update_wrapper="$signal_update_home/.local/bin/rift"
cp "$legacy_program" "$signal_update_wrapper"
signal_update_wrapper_snapshot="$test_dir/signal-update-wrapper.snapshot"
cp -p "$signal_update_wrapper" "$signal_update_wrapper_snapshot"
ln -s "$legacy_program" "$signal_update_home/.local/bin/rift-cli"
: > "$signal_update_home/.rift-agent-loaded"
cp "$signal_update_agent_snapshot" "$signal_update_home/.rift-agent-loaded-plist"
signal_update_rc=0
APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$signal_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline LAUNCH_SIGNAL=bootstrap \
    run_install signal-update --update > "$test_dir/signal-update.log" 2>&1 || signal_update_rc=$?
if [[ "$signal_update_rc" != 143 ]]; then
    cat "$test_dir/signal-update.log" >&2
    fail "TERM after replacement bootstrap returned $signal_update_rc instead of 143"
fi
pass 'TERM after replacement bootstrap during update exits with TERM status'
check 'TERM after replacement bootstrap keeps the updated shared app' \
    test "$(app_revision "$signal_apps/Rift Fork.app")" = "$second_revision"
check 'TERM after replacement bootstrap restores the previous LaunchAgent plist' \
    cmp -s "$signal_update_agent_snapshot" "$signal_update_agent"
check 'TERM after replacement bootstrap restores the previous wrapper' \
    cmp -s "$signal_update_wrapper_snapshot" "$signal_update_wrapper"
check 'TERM after replacement bootstrap restores the previous CLI link' \
    test "$(readlink "$signal_update_home/.local/bin/rift-cli")" = "$legacy_program"
check 'TERM after replacement bootstrap loads the previous service definition' \
    test -f "$signal_update_home/.rift-agent-loaded"
check 'TERM after replacement bootstrap loads the previous plist content' \
    cmp -s "$signal_update_agent_snapshot" "$signal_update_home/.rift-agent-loaded-plist"
check 'TERM after replacement bootstrap starts the previous service' \
    test "$(tail -n 1 "$(account_started_log signal-update)")" = 'legacy-rift 0.0.1'
check 'TERM after replacement bootstrap releases the install lock' \
    lock_is_free "$signal_apps/.Rift Fork.app.lock"

signal_fresh_home="$(account_home signal-fresh)"
signal_fresh_rc=0
REQ_FIXTURE="$first:$second" APPS_DIR="$signal_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline LAUNCH_SIGNAL=bootstrap \
    run_install signal-fresh --attach > "$test_dir/signal-fresh.log" 2>&1 || signal_fresh_rc=$?
if [[ "$signal_fresh_rc" != 143 ]]; then
    cat "$test_dir/signal-fresh.log" >&2
    fail "TERM after fresh replacement bootstrap returned $signal_fresh_rc instead of 143"
fi
pass 'TERM after fresh replacement bootstrap exits with TERM status'
check 'TERM after fresh replacement bootstrap leaves no LaunchAgent plist' \
    test ! -e "$(account_agent signal-fresh)" -a ! -L "$(account_agent signal-fresh)"
check 'TERM after fresh replacement bootstrap leaves no wrapper' \
    test ! -e "$signal_fresh_home/.local/bin/rift" -a ! -L "$signal_fresh_home/.local/bin/rift"
check 'TERM after fresh replacement bootstrap leaves no CLI link' \
    test ! -e "$signal_fresh_home/.local/bin/rift-cli" -a ! -L "$signal_fresh_home/.local/bin/rift-cli"
check 'TERM after fresh replacement bootstrap leaves no service loaded' \
    test ! -e "$signal_fresh_home/.rift-agent-loaded"
check 'TERM after fresh replacement bootstrap boots out the replacement service' \
    grep -q '^bootout ' "$(account_launch_log signal-fresh)"
check 'TERM after fresh replacement bootstrap does not bootstrap another agent' \
    test "$(grep -c '^bootstrap ' "$(account_launch_log signal-fresh)" || true)" = 1

# A failed first exchange restores the restart marker state instead of scheduling a restart.
swap_marker_apps="$test_dir/swap-marker-apps"
mkdir -p "$swap_marker_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$swap_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install swap-marker-user --update || fail 'swap marker seed failed'
swap_marker="$(account_restart_marker swap-marker-user)"
check 'swap marker seed leaves no pending restart marker' test ! -e "$swap_marker"
if APP_SOURCE="$failing_swap/Rift Fork.app" SOURCE_REV="$third_revision" \
    REQ_FIXTURE="$first:$failing_swap" APPS_DIR="$swap_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install swap-marker-user --update > "$test_dir/swap-marker-update.log" 2>&1; then
    fail 'failed first exchange unexpectedly succeeded'
fi
pass 'failed first exchange makes the update fail'
check 'failed first exchange leaves the app unchanged' \
    test "$(tree_digest "$swap_marker_apps/Rift Fork.app")" = "$first_tree"
check 'failed first exchange leaves no newly created restart marker' \
    test ! -e "$swap_marker" -a ! -L "$swap_marker"
swap_marker_restarts="$(restart_count "$(account_launch_log swap-marker-user)")"
REQ_FIXTURE="$first" APPS_DIR="$swap_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install swap-marker-user --attach || fail 'attach after failed first exchange failed'
check 'attach after failed first exchange does not restart the unchanged agent' \
    test "$(restart_count "$(account_launch_log swap-marker-user)")" = "$swap_marker_restarts"
check 'attach after failed first exchange leaves no restart marker' \
    test ! -e "$swap_marker"
mkdir -p "$(dirname "$swap_marker")"
printf 'preexisting restart\n' > "$swap_marker"
if APP_SOURCE="$failing_swap/Rift Fork.app" SOURCE_REV="$third_revision" \
    REQ_FIXTURE="$first:$failing_swap" APPS_DIR="$swap_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install swap-marker-user --update > "$test_dir/swap-marker-preexisting.log" 2>&1; then
    fail 'failed first exchange with a preexisting marker unexpectedly succeeded'
fi
check 'failed first exchange leaves a preexisting restart marker in place' \
    test -f "$swap_marker"
rm -f "$swap_marker"

rollback_marker_apps="$test_dir/rollback-marker-apps"
mkdir -p "$rollback_marker_apps"
APP_SOURCE="$failing_swap/Rift Fork.app" SOURCE_REV="$third_revision" \
    REQ_FIXTURE="$first:$failing_swap" APPS_DIR="$rollback_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rollback-marker-user --update || fail 'rollback marker seed failed'
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first:$failing_swap" APPS_DIR="$rollback_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rollback-marker-user --update || fail 'rollback marker second install failed'
check 'rollback marker setup leaves the failing helper in the backup' \
    test "$(app_revision "$rollback_marker_apps/.Rift Fork.app.previous")" = "$third_revision"
rollback_marker="$(account_restart_marker rollback-marker-user)"
if REQ_FIXTURE="$first:$failing_swap" APPS_DIR="$rollback_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rollback-marker-user --rollback > "$test_dir/rollback-marker-fail.log" 2>&1; then
    fail 'rollback with a failing first exchange unexpectedly succeeded'
fi
pass 'failed rollback exchange makes rollback fail'
check 'failed rollback exchange leaves no newly created restart marker' \
    test ! -e "$rollback_marker" -a ! -L "$rollback_marker"
check 'failed rollback exchange leaves the installed app unchanged' \
    test "$(app_revision "$rollback_marker_apps/Rift Fork.app")" = "$first_revision"
check 'failed rollback exchange leaves the backup unchanged' \
    test "$(app_revision "$rollback_marker_apps/.Rift Fork.app.previous")" = "$third_revision"
rollback_marker_restarts="$(restart_count "$(account_launch_log rollback-marker-user)")"
REQ_FIXTURE="$first:$failing_swap" APPS_DIR="$rollback_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rollback-marker-user --attach || fail 'attach after failed rollback failed'
check 'attach after failed rollback does not restart the unchanged agent' \
    test "$(restart_count "$(account_launch_log rollback-marker-user)")" = "$rollback_marker_restarts"
mkdir -p "$(dirname "$rollback_marker")"
printf 'preexisting restart\n' > "$rollback_marker"
if REQ_FIXTURE="$first:$failing_swap" APPS_DIR="$rollback_marker_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rollback-marker-user --rollback > "$test_dir/rollback-marker-preexisting.log" 2>&1; then
    fail 'failed rollback with a preexisting marker unexpectedly succeeded'
fi
check 'failed rollback exchange leaves a preexisting restart marker in place' \
    test -f "$rollback_marker"
rm -f "$rollback_marker"

# Non-ASCII application paths round-trip exactly through the JSON plist writer and CLI link.
unicode_apps="$test_dir/Café Apps"
mkdir -p "$unicode_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$unicode_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install unicode-user --update || fail 'non-ASCII applications path install failed'
unicode_agent="$(account_agent unicode-user)"
unicode_program="$unicode_apps/Rift Fork.app/Contents/MacOS/rift"
check 'non-ASCII path installs the app' \
    test "$(app_revision "$unicode_apps/Rift Fork.app")" = "$first_revision"
check 'non-ASCII path is written verbatim to the LaunchAgent' \
    test "$(plist_raw "$unicode_agent" ProgramArguments.0)" = "$unicode_program"
printf '%s\n' "$unicode_program" > "$test_dir/unicode-program.expected"
plist_raw "$unicode_agent" ProgramArguments.0 > "$test_dir/unicode-program.actual"
check 'non-ASCII LaunchAgent path round-trips exact UTF-8 bytes' \
    cmp -s "$test_dir/unicode-program.expected" "$test_dir/unicode-program.actual"
check 'non-ASCII path CLI link targets the app' \
    test "$(readlink "$(account_bin unicode-user)/rift-cli")" = "$unicode_apps/Rift Fork.app/Contents/MacOS/rift-cli"
check 'non-ASCII path agent starts the installed revision' \
    test "$(tail -n 1 "$(account_started_log unicode-user)")" = "rift 0.8.2+${first_revision:0:12}"

# TERM after the second exchange preserves matched provenance for app, backup, and staging.
second_exchange_apps="$test_dir/second-exchange-apps"
mkdir -p "$second_exchange_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$second_exchange_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install second-exchange-user --update || fail 'second-exchange first seed failed'
APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$second_exchange_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install second-exchange-user --update || fail 'second-exchange second seed failed'
second_exchange_rc=0
APP_SOURCE="$second_interrupt_swap/Rift Fork.app" SOURCE_REV="$third_revision" \
    REQ_FIXTURE="$second:$second_interrupt_swap" APPS_DIR="$second_exchange_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline \
    run_install second-exchange-user --update > "$test_dir/second-exchange.log" 2>&1 || second_exchange_rc=$?
if [[ "$second_exchange_rc" != 143 ]]; then
    cat "$test_dir/second-exchange.log" >&2
    fail "TERM after second exchange returned $second_exchange_rc instead of 143"
fi
pass 'TERM after the second exchange exits with TERM status'
check 'TERM after the second exchange leaves the new app active' \
    test "$(app_revision "$second_exchange_apps/Rift Fork.app")" = "$third_revision"
check 'TERM after the second exchange leaves the previous active app as backup' \
    test "$(app_revision "$second_exchange_apps/.Rift Fork.app.previous")" = "$second_revision"
second_exchange_stage="$(find "$second_exchange_apps" -mindepth 1 -maxdepth 1 -type d -name '.rift-staging.*' | head -n 1)"
[[ -n "$second_exchange_stage" ]] || fail 'second-exchange interruption did not preserve staging'
check 'TERM after the second exchange preserves the older backup in staging' \
    test "$(app_revision "$second_exchange_stage/Rift Fork.app")" = "$first_revision"
check_provenance 'second-exchange interruption keeps matching app provenance' \
    "$second_exchange_apps/.Rift Fork.app.release" "$third_revision" local -
check_provenance 'second-exchange interruption keeps matching backup provenance' \
    "$second_exchange_apps/.Rift Fork.app.previous.release" "$second_revision" local -
check_provenance 'second-exchange interruption keeps matching staged provenance' \
    "$second_exchange_stage/Rift Fork.app.release" "$first_revision" local -
check 'second-exchange recovery app, backup, and staging contents are distinct' \
    test "$(app_content_digest "$second_exchange_apps/Rift Fork.app")" != "$(app_content_digest "$second_exchange_apps/.Rift Fork.app.previous")" -a \
        "$(app_content_digest "$second_exchange_apps/.Rift Fork.app.previous")" != "$(app_content_digest "$second_exchange_stage/Rift Fork.app")"
rm -rf -- "$second_exchange_stage"

# Cleanup reconciles provenance matched to actual bundles when rollback stops between provenance writes.
rollback_recovery_apps="$test_dir/rollback-recovery-apps"
mkdir -p "$rollback_recovery_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$rollback_recovery_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rollback-recovery-user --update || fail 'rollback recovery first seed failed'
APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$rollback_recovery_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install rollback-recovery-user --update || fail 'rollback recovery second seed failed'
rollback_recovery_tmp="$test_dir/rollback-recovery-tmp"
mkdir -p "$rollback_recovery_tmp"
cp "$rollback_recovery_apps/.Rift Fork.app.release" "$rollback_recovery_tmp/rb.app.prov"
cp "$rollback_recovery_apps/.Rift Fork.app.previous.release" "$rollback_recovery_tmp/rb.backup.prov"
"$rollback_recovery_apps/Rift Fork.app/Contents/MacOS/rift-swap" \
    "$rollback_recovery_apps/Rift Fork.app" "$rollback_recovery_apps/.Rift Fork.app.previous" ||
    fail 'rollback recovery fixture swap failed'
cp "$rollback_recovery_tmp/rb.backup.prov" "$rollback_recovery_apps/.Rift Fork.app.release"
cp "$rollback_recovery_tmp/rb.backup.prov" "$rollback_recovery_apps/.Rift Fork.app.previous.release"
grep -Fxq "REVISION=$first_revision" "$rollback_recovery_apps/.Rift Fork.app.previous.release" ||
    fail 'rollback recovery fixture did not create a stale backup sidecar'
(
    export HOME="$test_dir/accounts/rollback-recovery-user"
    export RIFT_APPLICATIONS_DIR="$rollback_recovery_apps"
    source "$repo_first/rift-install.sh"
    tmp="$rollback_recovery_tmp"
    stage_root=""
    stage_old=0
    acquire_lock
    PROVENANCE_RECOVERY="rollback"
    cleanup
) > "$test_dir/rollback-recovery-cleanup.log" 2>&1 || true
check 'rollback provenance-phase cleanup leaves the restored backup app' \
    test "$(app_revision "$rollback_recovery_apps/Rift Fork.app")" = "$first_revision"
check 'rollback provenance-phase cleanup leaves the replaced app as backup' \
    test "$(app_revision "$rollback_recovery_apps/.Rift Fork.app.previous")" = "$second_revision"
check_provenance 'rollback provenance-phase cleanup writes matching app provenance' \
    "$rollback_recovery_apps/.Rift Fork.app.release" "$first_revision" local -
check_provenance 'rollback provenance-phase cleanup writes matching backup provenance' \
    "$rollback_recovery_apps/.Rift Fork.app.previous.release" "$second_revision" local -

# A normal failed rotation reconciles provenance under the lock and clears recovery state.
clear_recovery_apps="$test_dir/clear-recovery-apps"
mkdir -p "$clear_recovery_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$clear_recovery_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install clear-recovery-user --update || fail 'clear recovery seed first failed'
APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$clear_recovery_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install clear-recovery-user --update || fail 'clear recovery seed second failed'
/usr/bin/chflags uchg "$clear_recovery_apps/.Rift Fork.app.previous"
if ! (
    export HOME="$test_dir/accounts/clear-recovery-user"
    export RIFT_APPLICATIONS_DIR="$clear_recovery_apps"
    export RIFT_APP_SOURCE="$third/Rift Fork.app"
    export RIFT_SOURCE_REVISION="$third_revision"
    export RIFT_APP_BUNDLE_ID=local.rift-fork
    export RIFT_APP_REQUIREMENT="$(fixture_requirement app "$second:$third")"
    export RIFT_DAEMON_REQUIREMENT="$(fixture_requirement daemon "$second:$third")"
    export RIFT_CLI_REQUIREMENT="$(fixture_requirement cli "$second:$third")"
    export RIFT_SWAP_REQUIREMENT="$(fixture_requirement swap "$second:$third")"
    export PATH="$test_dir/commands:$PATH"
    source "$repo_first/rift-install.sh"
    tmp="$(mktemp -d "$test_dir/clear-recovery-tmp.XXXXXX")"
    if run_install; then exit 1; fi
    [[ -z "${PROVENANCE_RECOVERY:-}" ]]
) > "$test_dir/clear-recovery.log" 2>&1; then
    /usr/bin/chflags nouchg "$clear_recovery_apps/.Rift Fork.app.previous"
    cat "$test_dir/clear-recovery.log" >&2
    fail 'normal failed rotation left provenance recovery active'
fi
/usr/bin/chflags nouchg "$clear_recovery_apps/.Rift Fork.app.previous"
pass 'normal failed rotation clears provenance recovery before releasing the lock'
check_provenance 'normal failed rotation leaves matching app provenance' \
    "$clear_recovery_apps/.Rift Fork.app.release" "$third_revision" local -
check_provenance 'normal failed rotation leaves matching backup provenance' \
    "$clear_recovery_apps/.Rift Fork.app.previous.release" "$first_revision" local -

# Provenance recovery refuses to run without the install lock and leaves sidecars untouched.
lockfree_tmp="$test_dir/lockfree-recovery-tmp"
mkdir -p "$lockfree_tmp"
cp "$rollback_recovery_apps/.Rift Fork.app.release" "$lockfree_tmp/rb.app.prov"
cp "$rollback_recovery_apps/.Rift Fork.app.previous.release" "$lockfree_tmp/rb.backup.prov"
cp "$lockfree_tmp/rb.backup.prov" "$rollback_recovery_apps/.Rift Fork.app.release"
cp "$rollback_recovery_apps/.Rift Fork.app.release" "$test_dir/lockfree-stale.expected"
if (
    export HOME="$test_dir/accounts/rollback-recovery-user"
    export RIFT_APPLICATIONS_DIR="$rollback_recovery_apps"
    source "$repo_first/rift-install.sh"
    tmp="$lockfree_tmp"
    lock_held=0
    PROVENANCE_RECOVERY="rollback"
    reconcile_provenance_state rollback
) > "$test_dir/lockfree-reconcile.log" 2>&1; then
    fail 'provenance reconciliation succeeded without the lock'
fi
pass 'provenance reconciliation refuses to run without the lock'
check 'lock-free reconciliation leaves the stale sidecar untouched' \
    cmp -s "$test_dir/lockfree-stale.expected" "$rollback_recovery_apps/.Rift Fork.app.release"
(
    export HOME="$test_dir/accounts/rollback-recovery-user"
    export RIFT_APPLICATIONS_DIR="$rollback_recovery_apps"
    source "$repo_first/rift-install.sh"
    tmp="$lockfree_tmp"
    stage_root=""
    stage_old=0
    lock_held=0
    PROVENANCE_RECOVERY="rollback"
    cleanup
) > "$test_dir/lockfree-cleanup.log" 2>&1 || true
check 'lock-free cleanup leaves the stale sidecar untouched' \
    cmp -s "$test_dir/lockfree-stale.expected" "$rollback_recovery_apps/.Rift Fork.app.release"
check 'lock-free cleanup reports skipped provenance reconciliation' \
    grep -Fq 'skipping provenance reconciliation because the install lock is not held' \
    "$test_dir/lockfree-cleanup.log"

# A failed rotation's stale cleanup cannot overwrite a concurrent update's sidecar.
race_apps="$test_dir/race-apps"
mkdir -p "$race_apps"
APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" APPS_DIR="$race_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install race-user --update || fail 'race seed first failed'
APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$race_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install race-user --update || fail 'race seed second failed'
race_home="$test_dir/accounts/race-user"
race_held="$race_home/.rift-shasum-held"
race_release="$race_home/.rift-shasum-release"
rm -f "$race_held" "$race_release"
/usr/bin/chflags uchg "$race_apps/.Rift Fork.app.previous"
(
    APP_SOURCE="$third/Rift Fork.app" SOURCE_REV="$third_revision" \
        REQ_FIXTURE="$second:$third" APPS_DIR="$race_apps" INSTALLER="$repo_first" \
        CURL_MODE=offline SHASUM_HOLD_UNLOCKED=1 \
        run_install race-user --update
) > "$test_dir/race-fail.log" 2>&1 &
race_old_pid=$!
waited=0
while (( waited < 200 )) && [[ ! -e "$race_held" ]] && kill -0 "$race_old_pid" 2>/dev/null; do
    sleep 0.05
    waited=$((waited + 1))
done
if [[ -e "$race_held" ]]; then
    pass 'failed rotation paused in lock-free cleanup for the concurrent update'
else
    pass 'failed rotation left no lock-free provenance work to pause'
fi
if ! REQ_FIXTURE="$second:$third" APPS_DIR="$race_apps" INSTALLER="$repo_third" \
    RELEASE_PIN="$pin_third" TEST_RELEASES="$happy_releases" \
    run_install race-user --update > "$test_dir/race-concurrent.log" 2>&1; then
    : > "$race_release"
    wait "$race_old_pid" 2>/dev/null || true
    /usr/bin/chflags nouchg "$race_apps/.Rift Fork.app.previous"
    cat "$test_dir/race-concurrent.log" >&2
    fail 'concurrent update failed during provenance race test'
fi
: > "$race_release"
race_old_status=0
wait "$race_old_pid" || race_old_status=$?
/usr/bin/chflags nouchg "$race_apps/.Rift Fork.app.previous"
if [[ "$race_old_status" == 0 ]]; then
    cat "$test_dir/race-fail.log" >&2
    fail 'failed rotation unexpectedly succeeded during provenance race test'
fi
check_provenance 'concurrent update provenance survives old failed-rotation cleanup' \
    "$race_apps/.Rift Fork.app.release" "$third_revision" release "$third_sha"

# --all-accounts discovers local human accounts and attaches them with a per-account helper copy.
current_name="$(/usr/bin/id -un)"
current_uid="$(/usr/bin/id -u)"
all_apps="$test_dir/all-accounts-apps"
mkdir -p "$all_apps"
all_second_home="$test_dir/accounts/second-human"
all_third_home="$test_dir/accounts/third-human"
mkdir -p "$all_second_home" "$all_third_home"
: > "$all_second_home/.rift-gui-session"
all_ds_users="$test_dir/all-ds-users.tsv"
{
    printf '%s\t%s\t%s\n' "$current_name" "$current_uid" "$test_dir/accounts/all-current"
    printf '%s\t%s\t%s\n' second-human 5101 "$all_second_home"
    printf '%s\t%s\t%s\n' third-human 5102 "$all_third_home"
    printf '%s\t%s\t%s\n' root 0 /var/root
    printf '%s\t%s\t%s\n' daemon 1 /var/root
    printf '%s\t%s\t%s\n' _windowserver 88 /var/empty
    printf '%s\t%s\t%s\n' service-user 700 /var/empty
    printf '%s\t%s\t%s\n' _hidden 5103 "$test_dir/accounts/_hidden"
    printf '%s\t%s\t%s\n' missing-home 5104 "$test_dir/accounts/does-not-exist"
    printf '%s\t%s\t%s\n' nobody 65534 /var/empty
    printf '%s\t%s\t%s\n' high-uid 65535 "$test_dir/accounts/high-uid"
} > "$all_ds_users"
mkdir -p "$test_dir/accounts/_hidden" "$test_dir/accounts/high-uid"
all_output="$test_dir/all-accounts.log"
if ! APPS_DIR="$all_apps" APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" INSTALLER="$repo_first" CURL_MODE=offline \
    DS_USERS="$all_ds_users" SUDO_MODE=allow \
    run_install all-current --all-accounts > "$all_output" 2>&1; then
    cat "$all_output" >&2
    fail '--all-accounts did not attach all eligible local accounts'
fi
pass '--all-accounts installs the app and attaches local accounts without manual attach'
check_agent_attached '--all-accounts attaches the current account' all-current "$all_apps/Rift Fork.app"
check_agent_attached '--all-accounts attaches the active second account' second-human "$all_apps/Rift Fork.app"
check_agent_attached '--all-accounts writes attach files for the no-session account' third-human "$all_apps/Rift Fork.app"
check '--all-accounts writes the second account LaunchAgent in its own home' \
    test "$(plist_raw "$all_second_home/Library/LaunchAgents/git.acsandmann.rift.plist" ProgramArguments.0)" = "$all_apps/Rift Fork.app/Contents/MacOS/rift"
check '--all-accounts writes the no-session LaunchAgent in its own home' \
    test "$(plist_raw "$all_third_home/Library/LaunchAgents/git.acsandmann.rift.plist" ProgramArguments.0)" = "$all_apps/Rift Fork.app/Contents/MacOS/rift"
grep -Fq "bootstrap gui/5101 $all_second_home/Library/LaunchAgents/git.acsandmann.rift.plist" \
    "$(account_launch_log second-human)" ||
    fail '--all-accounts did not bootstrap the active second account in its gui domain'
pass '--all-accounts reloads launchd in the active account gui domain'
if grep -Eq '^(bootstrap|bootout|kickstart) ' "$(account_launch_log third-human)"; then
    fail '--all-accounts mutated launchd for an account without a GUI session'
fi
pass '--all-accounts skips live launchd changes without a GUI session'
grep -Fq 'no active GUI session (gui/5102)' "$all_output" ||
    fail '--all-accounts did not report the pending login for the no-session account'
grep -Fq 'will start at next login' "$all_output" ||
    fail '--all-accounts did not give a clear pending-login message'
pass '--all-accounts reports the pending login clearly for a no-session account'
all_sudo_log="$(account_sudo_log all-current)"
grep -Fq -- '-u second-human -H /usr/bin/env' "$all_sudo_log" ||
    fail '--all-accounts did not run the second attach as the target user'
grep -Fq -- '-u third-human -H /usr/bin/env' "$all_sudo_log" ||
    fail '--all-accounts did not run the no-session attach as the target user'
grep -Fq "HOME=$all_second_home" "$all_sudo_log" ||
    fail '--all-accounts did not preserve the second account HOME'
grep -Fq "HOME=$all_third_home" "$all_sudo_log" ||
    fail '--all-accounts did not preserve the no-session account HOME'
if grep -Eq -- '-u (root|daemon|_windowserver|_hidden|service-user|missing-home|nobody|high-uid) ' "$all_sudo_log"; then
    fail '--all-accounts attempted to attach a filtered system or service account'
fi
pass '--all-accounts filters system and service accounts'
grep -Fq 'rift-install.sh --attach' "$all_sudo_log" ||
    fail '--all-accounts did not invoke target accounts with --attach'
if grep -Fq -- '--all-accounts' "$all_sudo_log"; then
    fail '--all-accounts recursively invoked --all-accounts for a target account'
fi
pass '--all-accounts invokes target accounts with --attach and never recurses'
check '--all-accounts leaves no agent for filtered system accounts' \
    test ! -e "$test_dir/accounts/_hidden/Library/LaunchAgents/git.acsandmann.rift.plist" -a \
        ! -e "$test_dir/accounts/high-uid/Library/LaunchAgents/git.acsandmann.rift.plist"

# --all-accounts reports per-account sudo and attach failures and exits nonzero.
fail_apps="$test_dir/all-accounts-fail-apps"
mkdir -p "$fail_apps"
fail_denied_home="$test_dir/accounts/denied-human"
fail_broken_home="$test_dir/accounts/broken-human"
mkdir -p "$fail_denied_home" "$fail_broken_home"
: > "$fail_denied_home/.rift-gui-session"
: > "$fail_broken_home/.rift-gui-session"
fail_ds_users="$test_dir/all-fail-ds-users.tsv"
{
    printf '%s\t%s\t%s\n' "$current_name" "$current_uid" "$test_dir/accounts/all-fail-current"
    printf '%s\t%s\t%s\n' denied-human 5201 "$fail_denied_home"
    printf '%s\t%s\t%s\n' broken-human 5202 "$fail_broken_home"
} > "$fail_ds_users"
chmod 555 "$fail_broken_home"
fail_output="$test_dir/all-accounts-fail.log"
if APPS_DIR="$fail_apps" APP_SOURCE="$first/Rift Fork.app" SOURCE_REV="$first_revision" \
    REQ_FIXTURE="$first" INSTALLER="$repo_first" CURL_MODE=offline \
    DS_USERS="$fail_ds_users" SUDO_MODE=allow SUDO_FAIL_USER=denied-human \
    run_install all-fail-current --all-accounts > "$fail_output" 2>&1; then
    chmod 755 "$fail_broken_home"
    cat "$fail_output" >&2
    fail '--all-accounts succeeded despite per-account attach failures'
fi
chmod 755 "$fail_broken_home"
pass '--all-accounts fails nonzero when an account cannot be attached'
check '--all-accounts still attaches the current account before reporting errors' \
    test -f "$(account_agent all-fail-current)"
grep -Fq 'could not attach Rift for account denied-human' "$fail_output" ||
    fail '--all-accounts did not report the sudo failure for denied-human'
grep -Fq 'sudo stub: authentication failed for denied-human' "$fail_output" ||
    fail '--all-accounts did not surface the sudo failure details'
grep -Fq 'could not attach Rift for account broken-human' "$fail_output" ||
    fail '--all-accounts did not report the attach failure for broken-human'
grep -Fq -- '-u broken-human -H /usr/bin/env' "$(account_sudo_log all-fail-current)" ||
    fail '--all-accounts stopped after the first failing account'
pass '--all-accounts reports clear per-account sudo and attach errors and continues'
