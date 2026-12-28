#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d)"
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

cat > "$test_dir/commands/launchctl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
home="${HOME:?}"
printf '%s\n' "$*" >> "$home/.rift-launchctl.log"
case "${1:-}" in
    print)
        [[ -f "$home/.rift-agent-loaded" ]]
        ;;
    bootstrap)
        if [[ "${RIFT_TEST_LAUNCH_MODE:-}" == transient && ! -e "$home/.rift-launchctl.retried" ]]; then
            : > "$home/.rift-launchctl.retried"
            echo 'Bootstrap failed: 5: Input/output error' >&2
            exit 5
        fi
        if [[ "${RIFT_TEST_LAUNCH_MODE:-}" == reject ]]; then
            echo 'Bootstrap failed: permission denied' >&2
            exit 1
        fi
        plist="${3:-}"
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
        rm -f "$home/.rift-agent-loaded" "$home/.rift-agent-loaded-plist"
        ;;
    kickstart)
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
printf '%s\n' "$*" >> "${HOME:?}/.rift-sudo.log"
echo 'sudo stub: unexpected privilege escalation' >&2
exit 1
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
    "$test_dir/commands/brew"

cdhash_of() {
    /usr/bin/codesign -dv --verbose=4 "$1" 2>&1 | sed -n 's/^CDHash=//p'
}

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
    mkdir -p "$app/Contents/MacOS"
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
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>rift</string>
    <key>CFBundleIdentifier</key><string>$bundle_id</string>
    <key>CFBundleName</key><string>Rift Fork</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>RiftBuildRevision</key><string>$revision</string>
</dict>
</plist>
PLIST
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
}

make_broken_copy() {
    local name="$1" source="$2"
    local fixture="$test_dir/fixtures/$name"
    rm -rf "$fixture"
    mkdir -p "$fixture"
    cp -R "$source/Rift Fork.app" "$fixture/Rift Fork.app"
    cp "$source/app.cdhash" "$source/daemon.cdhash" "$source/cli.cdhash" "$fixture/"
}

make_app_fixture first "$first_revision"
make_app_fixture second "$second_revision"
make_app_fixture third "$third_revision"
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
wrong_bundle="$test_dir/fixtures/wrong_bundle"
dirty="$test_dir/fixtures/dirty"
extra="$test_dir/fixtures/extra"
mismatch="$test_dir/fixtures/mismatch"
wrong_binary_revision="$test_dir/fixtures/wrong_binary_revision"
wrong_arch="$test_dir/fixtures/wrong_arch"

make_broken_copy mutated "$first"
printf 'x' >> "$test_dir/fixtures/mutated/Rift Fork.app/Contents/MacOS/rift"
mutated="$test_dir/fixtures/mutated"

make_broken_copy missing_cli "$first"
rm -f "$test_dir/fixtures/missing_cli/Rift Fork.app/Contents/MacOS/rift-cli"
missing_cli="$test_dir/fixtures/missing_cli"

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
pin_first="$test_dir/pins/first.pin"
pin_second="$test_dir/pins/second.pin"
pin_third="$test_dir/pins/third.pin"
write_release_pin "$pin_first" "$happy_releases" "$first_revision"
write_release_pin "$pin_second" "$happy_releases" "$second_revision"
write_release_pin "$pin_third" "$happy_releases" "$third_revision"
third_sha="$(cat "$happy_releases/build-${third_revision:0:12}/archive.sha")"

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
    local force_install="${FORCE_INSTALL:-}"
    local dry_run="${DRY_RUN:-}"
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
        )
    fi
    [[ -z "$app_source" ]] || env_args+=("RIFT_APP_SOURCE=$app_source")
    [[ -z "$source_revision" ]] || env_args+=("RIFT_SOURCE_REVISION=$source_revision")
    [[ -z "$curl_mode" ]] || env_args+=("RIFT_TEST_CURL_MODE=$curl_mode")
    [[ -z "$launch_mode" ]] || env_args+=("RIFT_TEST_LAUNCH_MODE=$launch_mode")
    [[ -z "$force_install" ]] || env_args+=("RIFT_FORCE_INSTALL=$force_install")
    [[ -z "$dry_run" ]] || env_args+=("RIFT_INSTALL_DRY_RUN=$dry_run")

    (
        unset RIFT_APP_REQUIREMENT RIFT_DAEMON_REQUIREMENT RIFT_CLI_REQUIREMENT \
            RIFT_APP_SOURCE RIFT_SOURCE_REVISION RIFT_FORCE_INSTALL \
            RIFT_INSTALL_DRY_RUN RIFT_TEST_CURL_MODE RIFT_TEST_LAUNCH_MODE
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

tree_digest() {
    local dir="$1"
    if [[ ! -e "$dir" ]]; then
        printf 'ABSENT\n'
        return 0
    fi
    (
        cd "$dir"
        find . -type f -print | LC_ALL=C sort | while IFS= read -r file; do
            printf '%s ' "$file"
            shasum -a 256 "$file" | awk '{print $1}'
        done
    ) | shasum -a 256 | awk '{print $1}'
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
baseline_work_agent=""
baseline_albert_agent=""
baseline_work_restarts=""

capture_baseline() {
    baseline_app="$(tree_digest "$main_app")"
    baseline_backup="$(tree_digest "$main_backup")"
    baseline_legacy="$(tree_digest "$main_legacy")"
    baseline_work_agent="$(file_digest "$(account_agent work)")"
    baseline_albert_agent="$(file_digest "$(account_agent albert)")"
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
    [[ "$(file_digest "$(account_agent work)")" == "$baseline_work_agent" ]] ||
        fail "$description changed the work LaunchAgent"
    [[ "$(file_digest "$(account_agent albert)")" == "$baseline_albert_agent" ]] ||
        fail "$description changed the albert LaunchAgent"
    [[ "$(restart_count "$(account_launch_log work)")" == "$baseline_work_restarts" ]] ||
        fail "$description restarted the work LaunchAgent"
    pass "$description leaves the installed app, backup, and agents intact"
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
check 'ad hoc fixture rejection does not attach the account' test ! -e "$(account_agent default-policy)"
check_no_sudo 'ad hoc fixture rejection' default-policy

# First install from a pinned release, then attach the first account.
REQ_FIXTURE="$first" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" \
    run_install work || fail 'first remote install failed'
check 'first install creates the signed app at the fixed path' test -d "$main_app"
check 'first install sets the bundle identifier' test "$(plist_raw "$main_app/Contents/Info.plist" CFBundleIdentifier)" = local.rift-fork
check 'first install pins the app revision' test "$(app_revision "$main_app")" = "$first_revision"
check 'first install installs a valid signed app' /usr/bin/codesign --verify --deep --strict "$main_app"
check 'first install leaves no backup' test ! -e "$main_backup"
check 'first install leaves no legacy recovery app' test ! -e "$main_legacy"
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
    REQ_FIXTURE="$first" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
        RELEASE_PIN="$pin_first" TEST_RELEASES="$happy_releases" \
        run_install "$account" || fail "idempotent repeat failed for $account"
    check "idempotent repeat keeps the $account LaunchAgent unchanged" cmp -s "$agent_copy" "$(account_agent "$account")"
    check "idempotent repeat does not restart the $account agent" test "$(restart_count "$(account_launch_log "$account")")" = "$restart_before"
    check "idempotent repeat does not download for $account" test "$(log_line_count "$(account_curl_log "$account")")" = "$curl_before"
    check "idempotent repeat preserves the installed app for $account" test "$(tree_digest "$main_app")" = "$app_before"
done
check 'idempotent repeat leaves no backup' test ! -e "$main_backup"
check 'idempotent repeat leaves no legacy app' test ! -e "$main_legacy"

# Attach-only does not download or use admin privileges and leaves the shared app alone.
app_digest_before="$(tree_digest "$main_app")"
REQ_FIXTURE="$first" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    RELEASE_PIN="$test_dir/missing.pin" TEST_RELEASES="$happy_releases" \
    CURL_MODE=offline run_install attach-only --attach || fail 'attach-only failed'
check_agent_attached 'attach-only configures its account' attach-only "$main_app"
check 'attach-only does not download or contact the network' test "$(log_line_count "$(account_curl_log attach-only)")" = 0
check_no_sudo 'attach-only' attach-only
check 'attach-only leaves the installed app unchanged' test "$(tree_digest "$main_app")" = "$app_digest_before"
check 'attach-only leaves the backup absent' test ! -e "$main_backup"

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
DRY_RUN=1 APP_SOURCE="$second/Rift Fork.app" SOURCE_REV="$second_revision" \
    REQ_FIXTURE="$first:$second" APPS_DIR="$main_apps" INSTALLER="$repo_first" \
    CURL_MODE=offline run_install dry-run --update || fail 'dry-run failed'
check 'dry-run leaves the installed app unchanged' test "$(tree_digest "$main_app")" = "$app_before"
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
expect_local_failure 'app that does not satisfy the pinned requirements' "$first" "$first_revision" "$second"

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
for pin_name in empty missing-sha missing-revision bad-revision-format revision-mismatch bad-checksum-format short-checksum wrong-checksum; do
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
check_agent_attached 'first concurrent account is attached' concurrent-one "$concurrent_apps/Rift Fork.app"
check_agent_attached 'second concurrent account is attached' concurrent-two "$concurrent_apps/Rift Fork.app"
check_no_sudo 'first concurrent install' concurrent-one
check_no_sudo 'second concurrent install' concurrent-two
concurrent_leftovers="$(find "$concurrent_apps" -mindepth 1 -maxdepth 1 \
    ! -name 'Rift Fork.app' \
    ! -name '.Rift Fork.app.previous' \
    ! -name '.Rift Fork.app.legacy' \
    ! -name '.Rift Fork.app.lock' -print)"
if [[ -n "$concurrent_leftovers" ]]; then
    printf '%s\n' "$concurrent_leftovers" >&2
    fail 'concurrent install left staging or temporary files behind'
fi
pass 'concurrent installs clean up staging files'
