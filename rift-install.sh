#!/bin/bash
# Install the pinned Rift build once per Mac and attach the current login session.
# RIFT_BINARY_DIR supplies a local build; use --update-app to install it.
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
AGENT="$HOME/Library/LaunchAgents/git.acsandmann.rift.plist"
LOG_DIR="$HOME/Library/Logs"
APPLICATIONS_DIR="/Applications"
USER_APPLICATIONS_DIR="$HOME/Applications"
APP_PATH="$APPLICATIONS_DIR/Rift Fork.app"
APP_ID="local.rift-fork"
ASSET="rift-fork-macos-arm64.tar.gz"

bundle_id() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null
}

bundle_revision() {
    /usr/libexec/PlistBuddy -c 'Print :RiftBuildRevision' "$1/Contents/Info.plist" 2>/dev/null
}

verify_app() {
    [[ ! -L "$1" && -x "$1/Contents/MacOS/rift" && "$(bundle_id "$1")" == "$APP_ID" ]] &&
        /usr/bin/codesign --verify --deep --strict "$1"
}

ready_app() {
    [[ -x "$1/Contents/MacOS/rift-cli" ]] && verify_app "$1"
}

check_destination() {
    if [[ -e "$APP_PATH" || -L "$APP_PATH" ]]; then
        [[ ! -L "$APP_PATH" && "$(bundle_id "$APP_PATH")" == "$APP_ID" ]] || {
            echo "rift-install: another application already exists at $APP_PATH" >&2
            return 1
        }
    fi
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

prepare_app() {
    local source_dir sha base expected actual
    if [[ -n "${RIFT_BINARY_DIR:-}" ]]; then
        source_dir="$RIFT_BINARY_DIR"
    else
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
        tar -xzf "$tmp/$ASSET" -C "$tmp" || return 1
        source_dir="$tmp"
    fi

    if [[ -e "$source_dir/Rift Fork.app" || -L "$source_dir/Rift Fork.app" ]]; then
        staged_app="$source_dir/Rift Fork.app"
    else
        staged_app="$tmp/Rift Fork.app"
        RIFT_SIGN_IDENTITY=- bash "$DOTFILES_DIR/rift-app/package.sh" "$source_dir" "$staged_app" "$release_revision" || return 1
    fi
    ready_app "$staged_app" || return 1
    if [[ -n "$release_revision" && "$(bundle_revision "$staged_app")" != "$release_revision" ]]; then
        echo "rift-install: the package does not contain Rift revision $release_revision" >&2
        return 1
    fi
}

app_signature() {
    /usr/bin/codesign -d --verbose=4 "$1" 2>&1 | sed -n 's/^CDHash=//p'
}

in_applications() {
    if [[ -w "$APPLICATIONS_DIR" ]]; then "$@"; else sudo "$@"; fi
}

install_app() {
    local lock="$APPLICATIONS_DIR/.rift-fork-install" next previous staged_hash attempt
    next="$lock/incoming.app"
    previous="$lock/previous.app"
    for attempt in {1..20}; do
        if [[ ! -d "$lock" ]] && in_applications /bin/mkdir -m 755 "$lock" 2>/dev/null; then break; fi
        if [[ ! -d "$lock" || "$attempt" == 20 ]]; then
            echo "rift-install: cannot acquire the installation directory $lock" >&2
            return 1
        fi
        sleep 0.25
    done
    # Keep the old bundle recoverable until the validated replacement is in place.
    if ! check_destination; then
        in_applications /bin/rmdir "$lock"
        return 1
    fi
    staged_hash="$(app_signature "$staged_app")"
    if ready_app "$APP_PATH" && [[ -n "$staged_hash" && "$staged_hash" == "$(app_signature "$APP_PATH")" ]]; then
        in_applications /bin/rmdir "$lock"
        return $?
    fi
    if ! in_applications /usr/bin/ditto "$staged_app" "$next" || ! ready_app "$next"; then
        in_applications /bin/rm -rf "$lock"
        return 1
    fi
    if [[ -e "$APP_PATH" ]] && ! in_applications /bin/mv "$APP_PATH" "$previous"; then
        in_applications /bin/rm -rf "$lock"
        return 1
    fi
    if ! in_applications /bin/mv "$next" "$APP_PATH"; then
        if [[ -d "$previous" ]] && ! in_applications /bin/mv "$previous" "$APP_PATH"; then
            echo "rift-install: previous app is recoverable at $previous" >&2
            return 1
        fi
        in_applications /bin/rm -rf "$lock"
        return 1
    fi
    in_applications /bin/rm -rf "$lock"
    echo "Rift application installed at $APP_PATH"
}

register_app() {
    local launch_services="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework"
    "$launch_services/Support/lsregister" -f "$APP_PATH"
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
    local cli="$APP_PATH/Contents/MacOS/rift-cli" response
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
    local domain="$1" service="$2" previous="$tmp/previous-agent.plist"
    if [[ -f "$AGENT" ]]; then cp "$AGENT" "$previous" || return 1; fi
    replace_agent_plist "$tmp/agent.plist" || return 1

    if launchctl print "$service" >/dev/null 2>&1 && ! launchctl bootout "$service"; then
        if [[ -f "$previous" ]]; then replace_agent_plist "$previous"; else rm -f "$AGENT"; fi
        return 1
    fi
    if stop_unmanaged_rift && bootstrap_agent "$domain"; then return 0; fi

    if [[ -f "$previous" ]]; then
        replace_agent_plist "$previous" && bootstrap_agent "$domain" || true
    else
        rm -f "$AGENT"
    fi
    return 1
}

install_agent() {
    local domain service app_hash
    domain="gui/$(id -u)"
    service="$domain/git.acsandmann.rift"
    app_hash="$(app_signature "$APP_PATH")"
    [[ -n "$app_hash" ]] || return 1
    mkdir -p "$BIN_DIR" "$(dirname "$AGENT")" "$LOG_DIR"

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
    cat > "$tmp/agent.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>git.acsandmann.rift</string>
    <key>ProgramArguments</key><array><string>$APP_PATH/Contents/MacOS/rift</string></array>
    <key>AssociatedBundleIdentifiers</key><array><string>$APP_ID</string></array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key><string>$BIN_DIR:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
        <key>RUST_LOG</key><string>error,warn,info</string>
        <key>RIFT_APP_SIGNATURE</key><string>$app_hash</string>
    </dict>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>Crashed</key><true/></dict>
    <key>StandardOutPath</key><string>$LOG_DIR/rift-fork.out.log</string>
    <key>StandardErrorPath</key><string>$LOG_DIR/rift-fork.err.log</string>
    <key>ProcessType</key><string>Interactive</string>
    <key>LimitLoadToSessionType</key><string>Aqua</string>
    <key>Nice</key><integer>-20</integer>
</dict>
</plist>
PLIST

    /usr/bin/plutil -lint "$tmp/agent.plist" >/dev/null
    if ! cmp -s "$tmp/rift" "$BIN_DIR/rift" || [[ ! -x "$BIN_DIR/rift" ]]; then
        install -m 755 "$tmp/rift" "$BIN_DIR/rift"
    fi
    ln -sfn "$APP_PATH/Contents/MacOS/rift-cli" "$BIN_DIR/rift-cli"
    register_app

    if ! cmp -s "$tmp/agent.plist" "$AGENT"; then
        reload_agent "$domain" "$service" || return 1
    else
        "$BIN_DIR/rift"
    fi

    remove_legacy_apps || return 1

    echo 'Rift agent configured for this login. Check it with: rift-cli query workspaces'
    echo 'If this build requests Accessibility, approve Rift Fork in System Settings, then run: rift'
}

remove_legacy_apps() {
    local app
    rm -f "$BIN_DIR/rift-fork" || return 1
    app="$USER_APPLICATIONS_DIR/Rift Fork.app"
    if [[ "$(bundle_id "$app")" == "$APP_ID" ]]; then rm -rf "$app" || return 1; fi
    app="$USER_APPLICATIONS_DIR/Rift.app"
    case "$(bundle_id "$app")" in
        local.rift.launcher|"$APP_ID") rm -rf "$app" || return 1 ;;
    esac
    app="$APPLICATIONS_DIR/Rift.app"
    case "$(bundle_id "$app")" in
        local.rift.launcher|"$APP_ID") in_applications /bin/rm -rf "$app" || return 1 ;;
    esac
}

remove_legacy_brew_rift() {
    local formula=acsandmann/tap/rift installed
    command -v brew >/dev/null || return 0
    installed="$(brew list --formula --full-name)" || return 1
    grep -Fxq "$formula" <<< "$installed" || return 0
    brew services stop "$formula" || return 1
    brew uninstall --force --formula "$formula"
}

main() {
    local update_app=0 staged_app release_revision="" release_repo=""
    case "$#:${1:-}" in
        0:) ;;
        1:--update-app) update_app=1 ;;
        *) echo 'Usage: rift-install.sh [--update-app]' >&2; return 2 ;;
    esac
    [[ "$(uname -m)" == arm64 ]] || { echo 'rift-install: the prebuilt fork is Apple Silicon only' >&2; return 1; }
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' EXIT

    if [[ -z "${RIFT_BINARY_DIR:-}" ]]; then resolve_release || return 1; fi
    if [[ "${RIFT_INSTALL_DRY_RUN:-}" == 1 ]]; then
        prepare_app || return 1
        echo "Dry run: verified $staged_app; nothing installed."
        return
    fi
    check_destination || return 1
    if ! ready_app "$APP_PATH" || [[ "$update_app" == 1 ]] ||
        [[ -n "$release_revision" && "$(bundle_revision "$APP_PATH")" != "$release_revision" ]]; then
        prepare_app || return 1
        install_app || return 1
    fi
    remove_legacy_brew_rift || return 1
    install_agent
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
