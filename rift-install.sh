#!/bin/bash
# Install the pinned Rift build once per Mac and attach the current login session.
# RIFT_BINARY_DIR supplies a local build; use --update to install it.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
AGENT="$HOME/Library/LaunchAgents/git.acsandmann.rift.plist"
LOG_DIR="$HOME/Library/Logs"
SHARED_DIR="/usr/local/libexec/rift-fork"
APP_ID="local.rift-fork"
BREW_FORMULA="acsandmann/tap/rift"
ASSET="rift-fork-macos-arm64.tar.gz"

bundle_id() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null
}

resolve_release() {
    local mode type path
    read -r mode type release_revision path <<< "$(git -C "$DOTFILES_DIR" ls-tree HEAD -- vendor/rift)"
    release_repo="$(git -C "$DOTFILES_DIR" config --blob HEAD:.gitmodules --get submodule.vendor/rift.url)" || return 1
    if [[ "$mode" != 160000 || "$type" != commit || ! "$release_revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ || "$release_repo" != https://* ]]; then
        echo 'rift-install: expected a pinned Rift commit and an HTTPS release URL' >&2
        return 1
    fi
}

verify_pair() {
    local dir="$1" daemon_version cli_version binary
    for binary in rift rift-cli; do
        [[ -f "$dir/$binary" && ! -L "$dir/$binary" && -x "$dir/$binary" ]] &&
            /usr/bin/codesign --verify --strict "$dir/$binary" || return 1
    done
    daemon_version="$("$dir/rift" --version)" && cli_version="$("$dir/rift-cli" --version)" || return 1
    [[ "$daemon_version" == 'rift '* && "$cli_version" == "rift-cli ${daemon_version#rift }" ]] || return 1
    [[ -z "$release_revision" || "$daemon_version" == *"+${release_revision:0:12}" ]]
}

pair_digest() {
    (cd "$1" && shasum -a 256 rift rift-cli | shasum -a 256 | cut -d ' ' -f1)
}

ready_pair() {
    [[ -L "$current" && "$(readlink "$current")" =~ ^build\.[a-zA-Z0-9]+$ &&
        -d "$current" && -f "$current/revision" && -f "$current/digest" ]] &&
        [[ -z "$release_revision" || "$(cat "$current/revision")" == "$release_revision" ]] &&
        verify_pair "$current" && [[ "$(pair_digest "$current")" == "$(cat "$current/digest")" ]]
}

ensure_shared_lock() {
    local path="$SHARED_DIR/.install.lockfile"
    [[ ! -L "$SHARED_DIR" ]] || return 1
    if [[ ! -e "$path" ]]; then
        if [[ -w "$SHARED_DIR" ]]; then
            (set -o noclobber; : > "$path") 2>/dev/null || [[ -f "$path" ]] || return 1
            chmod 644 "$path" || return 1
        else
            in_shared /usr/bin/touch "$path" || return 1
            in_shared /bin/chmod 644 "$path" || return 1
        fi
    fi
    [[ -f "$path" && ! -L "$path" && -r "$path" ]] || return 1
    exec 9< "$path"
    /usr/bin/perl -e 'flock(STDIN, 2) or exit 1' <&9
}

transaction_transition() {
    local next="$1"
    case "$transaction_state:$next" in
        idle:prepared|prepared:switching|prepared:attaching|switching:attaching|\
        attaching:stopping_old|attaching:starting_new|stopping_old:old_stopped|\
        old_stopped:starting_new|starting_new:new_started|new_started:committed)
            transaction_state="$next" ;;
        *) echo "rift-install: invalid transaction transition $transaction_state -> $next" >&2; return 1 ;;
    esac
}

transaction_rollback() {
    [[ "${transaction_state:-idle}" != idle && "${transaction_state:-idle}" != prepared && "${transaction_state:-idle}" != committed ]] || return 0
    local service="gui/$(id -u)/git.acsandmann.rift" restore="$SHARED_DIR/.rollback.$$" failed=0
    case "$transaction_state" in
        stopping_old|old_stopped|starting_new|new_started) launchctl bootout "$service" >/dev/null 2>&1 || true ;;
    esac
    if [[ -z "$transaction_previous" ]]; then
        if [[ -L "$SHARED_DIR/current" ]]; then in_shared /bin/rm -f "$SHARED_DIR/current" || failed=1; fi
    elif [[ "$(readlink "$SHARED_DIR/current")" != "$transaction_previous" ]]; then
        in_shared /bin/ln -sfn "$transaction_previous" "$restore" &&
            in_shared /bin/mv -fh "$restore" "$SHARED_DIR/current" || failed=1
    fi
    if [[ -f "$transaction_agent_backup" ]]; then
        replace_agent_plist "$transaction_agent_backup" || failed=1
    else
        rm -f "$AGENT" || failed=1
    fi
    if [[ -e "$transaction_cli_backup" || -L "$transaction_cli_backup" ]]; then
        rm -f "$BIN_DIR/rift-cli" && cp -pP "$transaction_cli_backup" "$BIN_DIR/rift-cli" || failed=1
    elif [[ "$transaction_state" != switching ]]; then
        rm -f "$BIN_DIR/rift-cli" || failed=1
    fi
    if [[ -e "$transaction_launcher_backup" || -L "$transaction_launcher_backup" ]]; then
        rm -f "$BIN_DIR/rift" && cp -pP "$transaction_launcher_backup" "$BIN_DIR/rift" || failed=1
    elif [[ "$transaction_state" != switching ]]; then
        rm -f "$BIN_DIR/rift" || failed=1
    fi
    if [[ -f "$transaction_agent_backup" && ( "$transaction_state" == stopping_old || "$transaction_state" == old_stopped || "$transaction_state" == starting_new || "$transaction_state" == new_started ) ]]; then
        bootstrap_agent "gui/$(id -u)" || failed=1
    fi
    case "$transaction_brew_action" in
        run|start) brew services "$transaction_brew_action" "$BREW_FORMULA" 9<&- || failed=1 ;;
    esac
    if [[ "$failed" == 1 ]]; then
        echo "rift-install: rollback was incomplete; recovery files are at $tmp" >&2
        return 1
    fi
    transaction_state=rolled_back
}

cleanup_transaction() {
    local result=$?
    if [[ "$result" != 0 ]] && ! transaction_rollback; then return "$result"; fi
    rm -rf -- "$tmp"
    return "$result"
}

download_release() {
    local sha base expected actual
    sha="${release_revision:0:12}"
    base="${release_repo%.git}/releases/download/build-$sha"
    echo "Downloading the Rift fork build-$sha ..."
    curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 120 -fsSL -o "$tmp/$ASSET" "$base/$ASSET" || return 1
    curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 120 -fsSL -o "$tmp/$ASSET.sha256" "$base/$ASSET.sha256" || return 1
    expected="$(awk 'NR == 1 { print $1 } END { if (NR != 1) exit 1 }' "$tmp/$ASSET.sha256")" || return 1
    actual="$(shasum -a 256 "$tmp/$ASSET" | awk '{print $1}')" || return 1
    if [[ ! "$expected" =~ ^[0-9a-f]{64}$ || "$expected" != "$actual" ]]; then
        echo 'rift-install: the Rift release archive failed its checksum' >&2
        return 1
    fi
    mkdir "$tmp/release" && tar -xzf "$tmp/$ASSET" -C "$tmp/release"
}

prepare_pair() {
    local source="${RIFT_BINARY_DIR:-$tmp/release}" daemon=rift app binary
    if [[ -z "${RIFT_BINARY_DIR:-}" ]]; then
        download_release || return 1
        app="$source/Rift Fork.app"
        if [[ -d "$app" && ! -L "$app" ]]; then
            [[ "$(bundle_id "$app")" == "$APP_ID" &&
                "$(/usr/libexec/PlistBuddy -c 'Print :RiftBuildRevision' "$app/Contents/Info.plist")" == "$release_revision" ]] &&
                /usr/bin/codesign --verify --deep --strict "$app" || return 1
            source="$app/Contents/MacOS"
        elif [[ -f "$source/rift" ]]; then
            [[ -f "$source/revision" && ! -L "$source/revision" &&
                "$(cat "$source/revision")" == "$release_revision" ]] || return 1
        fi
    fi
    if [[ ! -e "$source/rift" && ! -L "$source/rift" ]]; then daemon=rift-fork; fi

    mkdir "$staged" || return 1
    [[ -f "$source/$daemon" && ! -L "$source/$daemon" && -x "$source/$daemon" &&
        -f "$source/rift-cli" && ! -L "$source/rift-cli" && -x "$source/rift-cli" ]] || return 1
    install -m 755 "$source/$daemon" "$staged/rift" &&
        install -m 755 "$source/rift-cli" "$staged/rift-cli" || return 1
    for binary in rift rift-cli; do
        if ! /usr/bin/codesign --verify --strict "$staged/$binary" 2>/dev/null; then
            /usr/bin/codesign --force --sign - --identifier "local.rift-fork.$binary" "$staged/$binary" || return 1
        fi
    done
    if ! verify_pair "$staged"; then
        echo 'rift-install: the executable pair does not match the requested Rift build' >&2
        return 1
    fi
    printf '%s\n' "$release_revision" > "$staged/revision" && pair_digest "$staged" > "$staged/digest"
}

in_shared() {
    if [[ -w "$SHARED_DIR" ]]; then "$@" 9>&-; else sudo "$@" 9>&-; fi
}

launchctl() {
    command launchctl "$@" 9>&-
}

publish_pair() {
    local next
    if ready_pair && cmp -s "$staged/digest" "$current/digest"; then return 0; fi
    next="$(in_shared /usr/bin/mktemp -d "$SHARED_DIR/build.XXXXXXXX")" || return 1
    if ! in_shared /bin/chmod 755 "$next" ||
        ! in_shared /usr/bin/install -m 755 "$staged/rift" "$staged/rift-cli" "$next/" ||
        ! in_shared /usr/bin/install -m 644 "$staged/revision" "$staged/digest" "$next/" ||
        ! verify_pair "$next" || ! cmp -s "$staged/digest" "$next/digest" ||
        [[ "$(pair_digest "$next")" != "$(cat "$next/digest")" ]] ||
        ! in_shared /bin/ln -s "${next##*/}" "$next/current-link" ||
        ! in_shared /bin/mv -fh "$next/current-link" "$current"; then
        in_shared /bin/rm -rf "$next"
        return 1
    fi
    echo "Rift executables installed at $current"
}

bootstrap_agent() {
    local domain="$1" attempt result
    for attempt in 1 2 3 4; do
        if launchctl bootstrap "$domain" "$AGENT" 2>"$tmp/bootstrap.err"; then
            return 0
        else
            result=$?
        fi
        if [[ "$attempt" == 4 || "$result" != 5 ]]; then break; fi
        sleep 0.5
    done
    cat "$tmp/bootstrap.err" >&2
    return 1
}

replace_agent_plist() {
    local staged
    staged="$(mktemp "$(dirname "$AGENT")/.rift-agent.XXXXXX")" || return 1
    if ! install -m 644 "$1" "$staged" || ! mv -f "$staged" "$AGENT"; then
        rm -f "$staged"
        return 1
    fi
}

stop_unmanaged_rift() {
    local cli="$current/rift-cli" response
    response="$("$cli" query workspaces 2>/dev/null)" || return 0
    [[ "$response" == \[* ]] || return 0

    "$cli" execute save-and-exit >"$tmp/quit-rift.log" 2>&1 || true
    if "$cli" query workspaces >/dev/null 2>&1; then
        cat "$tmp/quit-rift.log" >&2
        echo 'rift-install: the previous Rift is still running in this login session' >&2
        return 1
    fi
}

reload_agent() {
    local domain="$1" service="$2"
    replace_agent_plist "$tmp/agent.plist" || return 1

    transaction_transition stopping_old || return 1
    if launchctl print "$service" >/dev/null 2>&1 && ! launchctl bootout "$service"; then return 1; fi
    transaction_transition old_stopped || return 1
    stop_unmanaged_rift || return 1
    transaction_transition starting_new || return 1
    bootstrap_agent "$domain" && transaction_transition new_started
}

install_agent() {
    local domain service digest
    domain="gui/$(id -u)"
    service="$domain/git.acsandmann.rift"
    digest="$(cat "$current/digest")" || return 1
    mkdir -p "$BIN_DIR" "$(dirname "$AGENT")" "$LOG_DIR" || return 1

    cat > "$tmp/rift" <<'SCRIPT'
#!/bin/sh
set -eu

if [ "$#" -ne 0 ]; then
    echo 'Usage: rift' >&2
    exit 2
fi

domain="gui/$(id -u)"
service="$domain/git.acsandmann.rift"
if launchctl print "$service" >/dev/null 2>&1; then
    exec launchctl kickstart "$service"
fi
exec launchctl bootstrap "$domain" "$HOME/Library/LaunchAgents/git.acsandmann.rift.plist"
SCRIPT
    cat > "$tmp/agent.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>git.acsandmann.rift</string>
    <key>ProgramArguments</key><array><string/></array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key><string/>
        <key>RUST_LOG</key><string>error,warn,info</string>
        <key>RIFT_PAIR_DIGEST</key><string/>
    </dict>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>Crashed</key><true/></dict>
    <key>StandardOutPath</key><string/>
    <key>StandardErrorPath</key><string/>
    <key>ProcessType</key><string>Interactive</string>
    <key>LimitLoadToSessionType</key><string>Aqua</string>
    <key>Nice</key><integer>-20</integer>
</dict>
</plist>
PLIST

    /usr/libexec/PlistBuddy -c "Set :ProgramArguments:0 $current/rift" "$tmp/agent.plist" &&
        /usr/bin/plutil -replace EnvironmentVariables.PATH -string "$BIN_DIR:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$tmp/agent.plist" &&
        /usr/bin/plutil -replace EnvironmentVariables.RIFT_PAIR_DIGEST -string "$digest" "$tmp/agent.plist" &&
        /usr/bin/plutil -replace StandardOutPath -string "$LOG_DIR/rift-fork.out.log" "$tmp/agent.plist" &&
        /usr/bin/plutil -replace StandardErrorPath -string "$LOG_DIR/rift-fork.err.log" "$tmp/agent.plist" || return 1
    if ! cmp -s "$tmp/rift" "$BIN_DIR/rift" || [[ ! -x "$BIN_DIR/rift" ]]; then
        install -m 755 "$tmp/rift" "$BIN_DIR/rift" || return 1
    fi

    ln -sfn "$current/rift-cli" "$BIN_DIR/rift-cli" || return 1
    if ! cmp -s "$tmp/agent.plist" "$AGENT"; then
        reload_agent "$domain" "$service" || return 1
    else
        transaction_transition starting_new || return 1
        "$BIN_DIR/rift" 9>&- || return 1
        transaction_transition new_started || return 1
    fi
    echo 'Rift agent configured for this login. Check it with: rift-cli query workspaces'
    echo "If this build requests Accessibility, approve $current/rift in System Settings, then run: rift"
}

suspend_legacy_brew_rift() {
    local installed loaded registered
    command -v brew >/dev/null || return 0
    installed="$(brew list --formula --full-name 9<&-)" || return 1
    grep -Fxq "$BREW_FORMULA" <<< "$installed" || return 0
    brew services info "$BREW_FORMULA" --json 9<&- > "$tmp/brew-service.json" || return 1
    loaded="$(/usr/bin/plutil -extract 0.loaded raw -expect bool "$tmp/brew-service.json")" || return 1
    registered="$(/usr/bin/plutil -extract 0.registered raw -expect bool "$tmp/brew-service.json")" || return 1
    if [[ "$loaded" != true ]]; then
        if [[ "$registered" == true ]]; then transaction_brew_action=unregister; fi
        return 0
    fi

    transaction_brew_action=run
    if [[ "$registered" == true ]]; then transaction_brew_action=start; fi
    brew services stop "$BREW_FORMULA" 9<&-
}

main() {
    local update=0 release_revision="" release_repo="" current="$SHARED_DIR/current" staged previous=""
    case "$#:${1:-}" in
        0:) ;;
        1:--update|1:--update-app) update=1 ;;
        *) echo 'Usage: rift-install.sh [--update]' >&2; return 2 ;;
    esac
    [[ "$(uname -m)" == arm64 ]] || { echo 'rift-install: the prebuilt fork is Apple Silicon only' >&2; return 1; }
    tmp="$(mktemp -d)"
    trap cleanup_transaction EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    staged="$tmp/pair"

    if [[ -z "${RIFT_BINARY_DIR:-}" ]]; then resolve_release || return 1; fi
    if [[ "${RIFT_INSTALL_DRY_RUN:-}" == 1 ]]; then
        prepare_pair || return 1
        echo 'Dry run: verified the Rift executable pair.'
        return
    fi
    [[ ! -L "$SHARED_DIR" ]] || return 1
    if [[ ! -d "$SHARED_DIR" ]]; then
        if [[ -w "$(dirname "$SHARED_DIR")" ]]; then mkdir -p "$SHARED_DIR" || return 1
        else sudo mkdir -p "$SHARED_DIR" || return 1; fi
    fi
    ensure_shared_lock || { echo 'rift-install: cannot acquire shared install lock' >&2; return 1; }
    if [[ -e "$current" || -L "$current" ]]; then
        [[ -L "$current" ]] || { echo 'rift-install: shared current path is not a symlink' >&2; return 1; }
        previous="$(readlink "$current")"
        [[ "$previous" =~ ^build\.[a-zA-Z0-9]+$ ]] || { echo 'rift-install: refusing an unknown shared current target' >&2; return 1; }
    fi
    transaction_previous="$previous"
    transaction_brew_action=none
    transaction_agent_backup="$tmp/transaction-agent.plist"
    transaction_cli_backup="$tmp/transaction-rift-cli"
    transaction_launcher_backup="$tmp/transaction-rift"
    [[ ! -e "$AGENT" ]] || cp -pP "$AGENT" "$transaction_agent_backup" || return 1
    [[ ! -e "$BIN_DIR/rift-cli" && ! -L "$BIN_DIR/rift-cli" ]] || cp -pP "$BIN_DIR/rift-cli" "$transaction_cli_backup" || return 1
    [[ ! -e "$BIN_DIR/rift" && ! -L "$BIN_DIR/rift" ]] || cp -pP "$BIN_DIR/rift" "$transaction_launcher_backup" || return 1
    transaction_state=idle
    transaction_transition prepared || return 1
    if [[ "$update" == 1 ]] || ! ready_pair; then
        prepare_pair || return 1
        transaction_transition switching || return 1
        publish_pair || return 1
    fi
    transaction_transition attaching || return 1
    suspend_legacy_brew_rift || return 1
    install_agent || return 1
    transaction_transition committed || return 1
    if [[ "$transaction_brew_action" == unregister ]]; then
        brew services stop "$BREW_FORMULA" 9<&- || return 1
    fi
    if ! "$current/rift-cli" query workspaces >/dev/null 2>&1; then
        echo 'Rift is attached; readiness may be pending Accessibility approval. Approve the executable, then run: rift' >&2
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
