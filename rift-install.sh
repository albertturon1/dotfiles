#!/bin/bash
# Install or update one signed Rift Fork.app at a fixed path and attach it to the current account.
# Usage: rift-install.sh [--update | --attach | --rollback | --status]
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$DOTFILES_DIR/rift-app/signing.env"

APPLICATIONS_DIR="${RIFT_APPLICATIONS_DIR:-/Applications}"
[[ "$APPLICATIONS_DIR" == / ]] || APPLICATIONS_DIR="${APPLICATIONS_DIR%/}"
APP="$APPLICATIONS_DIR/Rift Fork.app"
BACKUP="$APPLICATIONS_DIR/.Rift Fork.app.previous"
LEGACY="$APPLICATIONS_DIR/.Rift Fork.app.legacy"
LOCK="$APPLICATIONS_DIR/.Rift Fork.app.lock"
RELEASE_PIN="${RIFT_RELEASE_PIN:-$DOTFILES_DIR/rift-release.pin}"
APP_SOURCE="${RIFT_APP_SOURCE:-}"
SOURCE_REVISION="${RIFT_SOURCE_REVISION:-}"
FORCE_INSTALL="${RIFT_FORCE_INSTALL:-0}"
DRY_RUN="${RIFT_INSTALL_DRY_RUN:-0}"

BIN_DIR="$HOME/.local/bin"
AGENT="$HOME/Library/LaunchAgents/git.acsandmann.rift.plist"
LOG_DIR="$HOME/Library/Logs"
ASSET="rift-fork-macos-arm64.tar.gz"

tmp=""
stage_root=""
lock_held=0
APP_UPDATED=0
CANDIDATE_SOURCE=""
EXPECTED_REVISION=""
PIN_REVISION=""
PIN_SHA256=""
SUBMODULE_REVISION=""
RELEASE_URL=""

bundle_id() { /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null; }
bundle_revision() { /usr/libexec/PlistBuddy -c 'Print :RiftBuildRevision' "$1/Contents/Info.plist" 2>/dev/null; }

verify_app() {
    local app="$1" revision="$2" id stored_revision daemon_version cli_version
    [[ "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || return 1
    [[ -d "$app" && ! -L "$app" && -d "$app/Contents" && ! -L "$app/Contents" ]] || return 1
    [[ -d "$app/Contents/MacOS" && ! -L "$app/Contents/MacOS" ]] || return 1
    [[ -f "$app/Contents/Info.plist" && ! -L "$app/Contents/Info.plist" ]] || return 1
    [[ -f "$app/Contents/MacOS/rift" && ! -L "$app/Contents/MacOS/rift" && -x "$app/Contents/MacOS/rift" ]] || return 1
    [[ -f "$app/Contents/MacOS/rift-cli" && ! -L "$app/Contents/MacOS/rift-cli" && -x "$app/Contents/MacOS/rift-cli" ]] || return 1
    id="$(bundle_id "$app")" || return 1
    [[ "$id" == "$RIFT_APP_BUNDLE_ID" ]] || return 1
    stored_revision="$(bundle_revision "$app")" || return 1
    [[ "$stored_revision" == "$revision" ]] || return 1
    /usr/bin/codesign --verify --deep --strict "$app" >/dev/null 2>&1 || return 1
    /usr/bin/codesign --verify --strict -R="$RIFT_APP_REQUIREMENT" "$app" >/dev/null 2>&1 || return 1
    /usr/bin/codesign --verify --strict -R="$RIFT_DAEMON_REQUIREMENT" "$app/Contents/MacOS/rift" >/dev/null 2>&1 || return 1
    /usr/bin/codesign --verify --strict -R="$RIFT_CLI_REQUIREMENT" "$app/Contents/MacOS/rift-cli" >/dev/null 2>&1 || return 1
    [[ "$(/usr/bin/lipo -archs "$app/Contents/MacOS/rift" 2>/dev/null)" == arm64 ]] || return 1
    [[ "$(/usr/bin/lipo -archs "$app/Contents/MacOS/rift-cli" 2>/dev/null)" == arm64 ]] || return 1
    daemon_version="$("$app/Contents/MacOS/rift" --version 2>/dev/null)" || return 1
    cli_version="$("$app/Contents/MacOS/rift-cli" --version 2>/dev/null)" || return 1
    [[ "$daemon_version" =~ ^rift\ ([0-9]+\.[0-9]+\.[0-9]+)\+([0-9a-f]{12})$ ]] || return 1
    [[ "${BASH_REMATCH[2]}" == "${revision:0:12}" ]] || return 1
    [[ "$cli_version" =~ ^rift-cli\ ([0-9]+\.[0-9]+\.[0-9]+)\+([0-9a-f]{12})$ ]] || return 1
    [[ "${BASH_REMATCH[2]}" == "${revision:0:12}" ]] || return 1
    [[ "$cli_version" == "rift-cli ${daemon_version#rift }" ]]
}

valid_app_any_rev() {
    local app="$1" revision
    [[ -d "$app" && ! -L "$app" ]] || return 1
    revision="$(bundle_revision "$app")" || return 1
    [[ "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || return 1
    verify_app "$app" "$revision"
}

resolve_submodule() {
    local line mode type revision path
    line="$(git -C "$DOTFILES_DIR" ls-tree HEAD -- vendor/rift)" || return 1
    read -r mode type revision path <<< "$line"
    if [[ "$mode" != 160000 || "$type" != commit || ! "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
        echo 'rift-install: expected a pinned vendor/rift commit' >&2
        return 1
    fi
    SUBMODULE_REVISION="$revision"
}

resolve_release_repo() {
    local url
    url="$(git -C "$DOTFILES_DIR" config --blob HEAD:.gitmodules --get submodule.vendor/rift.url)" || return 1
    if [[ "$url" != https://* ]]; then
        echo 'rift-install: expected an HTTPS Rift release URL' >&2
        return 1
    fi
    RELEASE_URL="${url%.git}"
}

parse_pin() {
    if [[ ! -f "$RELEASE_PIN" || -L "$RELEASE_PIN" || ! -r "$RELEASE_PIN" ]]; then
        echo "rift-install: missing release pin $RELEASE_PIN" >&2
        return 1
    fi
    local line pin_rev="" pin_sha=""
    while IFS= read -r line || [[ -n "$line" ]]; do
        case "$line" in
            REVISION=*)
                if [[ -n "$pin_rev" ]]; then echo 'rift-install: malformed release pin: duplicate REVISION' >&2; return 1; fi
                pin_rev="${line#REVISION=}"
                ;;
            SHA256=*)
                if [[ -n "$pin_sha" ]]; then echo 'rift-install: malformed release pin: duplicate SHA256' >&2; return 1; fi
                pin_sha="${line#SHA256=}"
                ;;
            *)
                echo 'rift-install: malformed release pin' >&2
                return 1
                ;;
        esac
    done < "$RELEASE_PIN"
    if [[ ! "$pin_rev" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
        echo 'rift-install: malformed release pin REVISION' >&2
        return 1
    fi
    if [[ ! "$pin_sha" =~ ^[0-9a-f]{64}$ ]]; then
        echo 'rift-install: malformed release pin SHA256' >&2
        return 1
    fi
    PIN_REVISION="$pin_rev"
    PIN_SHA256="$pin_sha"
}

check_downloaded_archive() {
    local archive="$1" line member
    tar -tvzf "$archive" > "$tmp/archive.verbose" || return 1
    tar -tzf "$archive" > "$tmp/archive.names" || return 1
    [[ -s "$tmp/archive.names" ]] || return 1
    while IFS= read -r line; do
        case "${line:0:1}" in
            -|d) ;;
            *) return 1 ;;
        esac
    done < "$tmp/archive.verbose"
    while IFS= read -r member; do
        [[ -n "$member" ]] || return 1
        [[ "$member" != /* ]] || return 1
        [[ "$member" == "Rift Fork.app" || "$member" == "Rift Fork.app/" || "$member" == "Rift Fork.app/"* ]] || return 1
        case "/$member/" in */../*|*/./*) return 1 ;; esac
        [[ "$member" != *//* ]] || return 1
    done < "$tmp/archive.names"
}

download_remote_candidate() {
    local archive="$tmp/$ASSET" extract="$tmp/extract" actual
    local url="$RELEASE_URL/releases/download/build-${EXPECTED_REVISION:0:12}/$ASSET"
    echo "Downloading the Rift fork build-${EXPECTED_REVISION:0:12} ..."
    if ! curl --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 120 -fsSL -o "$archive" "$url"; then
        echo 'rift-install: could not download the Rift release archive' >&2
        return 1
    fi
    actual="$(shasum -a 256 "$archive" | awk '{print $1}')" || return 1
    if [[ "$actual" != "$PIN_SHA256" ]]; then
        echo 'rift-install: the Rift release archive does not match the pinned SHA256' >&2
        return 1
    fi
    if ! check_downloaded_archive "$archive"; then
        echo 'rift-install: the Rift release archive contains disallowed members' >&2
        return 1
    fi
    mkdir -p "$extract" || return 1
    if ! tar -xzf "$archive" -C "$extract"; then
        echo 'rift-install: could not extract the Rift release archive' >&2
        return 1
    fi
    CANDIDATE_SOURCE="$extract/Rift Fork.app"
    if ! verify_app "$CANDIDATE_SOURCE" "$EXPECTED_REVISION"; then
        echo 'rift-install: the downloaded Rift Fork.app failed verification' >&2
        return 1
    fi
}

resolve_local_source() {
    local revision
    revision="$SOURCE_REVISION"
    if [[ -z "$revision" ]]; then
        resolve_submodule || return 1
        revision="$SUBMODULE_REVISION"
    fi
    if [[ ! "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
        echo 'rift-install: invalid local source revision' >&2
        return 1
    fi
    EXPECTED_REVISION="$revision"
    if ! verify_app "$APP_SOURCE" "$revision"; then
        echo "rift-install: $APP_SOURCE is not a valid Rift Fork.app for revision $revision" >&2
        return 1
    fi
    CANDIDATE_SOURCE="$APP_SOURCE"
}

in_shared() {
    if [[ -w "$APPLICATIONS_DIR" ]]; then "$@"; else sudo "$@" 9>&-; fi
}

ensure_applications_dir() {
    if [[ -L "$APPLICATIONS_DIR" ]]; then
        echo "rift-install: applications directory is a symlink: $APPLICATIONS_DIR" >&2
        return 1
    fi
    if [[ -d "$APPLICATIONS_DIR" ]]; then return 0; fi
    if [[ -e "$APPLICATIONS_DIR" ]]; then
        echo "rift-install: applications path is not a directory: $APPLICATIONS_DIR" >&2
        return 1
    fi
    local parent
    parent="$(dirname "$APPLICATIONS_DIR")"
    if [[ -w "$parent" ]]; then
        /bin/mkdir -p "$APPLICATIONS_DIR" || return 1
    else
        sudo /bin/mkdir -p "$APPLICATIONS_DIR" || return 1
    fi
}

acquire_lock() {
    ensure_applications_dir || return 1
    if [[ -L "$LOCK" ]]; then
        echo "rift-install: install lock is a symlink: $LOCK" >&2
        return 1
    fi
    if [[ ! -e "$LOCK" ]]; then
        if [[ -w "$APPLICATIONS_DIR" ]]; then
            (set -o noclobber; : > "$LOCK") 2>/dev/null || [[ -f "$LOCK" ]] || return 1
        else
            in_shared /usr/bin/touch "$LOCK" || return 1
            in_shared /bin/chmod 644 "$LOCK" || return 1
        fi
    fi
    if [[ ! -f "$LOCK" || -L "$LOCK" ]]; then
        echo "rift-install: cannot use install lock: $LOCK" >&2
        return 1
    fi
    if [[ ! -r "$LOCK" ]]; then
        in_shared /bin/chmod 644 "$LOCK" || return 1
    fi
    exec 9< "$LOCK"
    if ! /usr/bin/perl -e 'flock(STDIN, 2) or exit 1' <&9; then
        exec 9<&- 2>/dev/null || true
        echo 'rift-install: cannot acquire the install lock' >&2
        return 1
    fi
    lock_held=1
}

release_lock() {
    if [[ "${lock_held:-0}" == 1 ]]; then
        exec 9<&- 2>/dev/null || true
        lock_held=0
    fi
}

remove_stage() {
    if [[ -n "${stage_root:-}" ]]; then
        in_shared /bin/rm -rf -- "$stage_root" 2>/dev/null || true
        stage_root=""
    fi
}

install_candidate() {
    local source="$1" revision="$2" staged prior preserved_legacy saved_legacy
    if [[ "$FORCE_INSTALL" != 1 ]] && verify_app "$APP" "$revision" >/dev/null 2>&1; then
        APP_UPDATED=0
        return 0
    fi
    ensure_applications_dir || return 1
    acquire_lock || return 1
    if [[ "$FORCE_INSTALL" != 1 ]] && verify_app "$APP" "$revision" >/dev/null 2>&1; then
        release_lock
        APP_UPDATED=0
        return 0
    fi
    stage_root="$(in_shared /usr/bin/mktemp -d "$APPLICATIONS_DIR/.rift-staging.XXXXXX")" || {
        release_lock
        return 1
    }
    if ! in_shared /bin/chmod 755 "$stage_root"; then
        remove_stage
        release_lock
        return 1
    fi
    staged="$stage_root/Rift Fork.app"
    if ! in_shared /usr/bin/ditto "$source" "$staged"; then
        echo 'rift-install: could not stage the Rift Fork.app copy' >&2
        remove_stage
        release_lock
        return 1
    fi
    if ! verify_app "$staged" "$revision"; then
        echo 'rift-install: the staged Rift Fork.app failed verification' >&2
        remove_stage
        release_lock
        return 1
    fi
    prior=none
    preserved_legacy=""
    if [[ -e "$APP" || -L "$APP" ]]; then
        if valid_app_any_rev "$APP"; then
            if [[ -e "$BACKUP" || -L "$BACKUP" ]]; then
                if ! in_shared /bin/rm -rf -- "$BACKUP"; then
                    echo 'rift-install: could not remove the older app backup' >&2
                    remove_stage
                    release_lock
                    return 1
                fi
            fi
            if ! in_shared /bin/mv -- "$APP" "$BACKUP"; then
                echo 'rift-install: could not move the installed app to backup' >&2
                remove_stage
                release_lock
                return 1
            fi
            prior=backup
        else
            if [[ -e "$LEGACY" || -L "$LEGACY" ]]; then
                saved_legacy="${LEGACY}.$(date +%Y%m%d%H%M%S).$$"
                if ! in_shared /bin/mv -- "$LEGACY" "$saved_legacy"; then
                    echo 'rift-install: could not preserve the existing legacy recovery copy' >&2
                    remove_stage
                    release_lock
                    return 1
                fi
                preserved_legacy="$saved_legacy"
            fi
            if ! in_shared /bin/mv -- "$APP" "$LEGACY"; then
                [[ -z "$preserved_legacy" ]] || in_shared /bin/mv -- "$preserved_legacy" "$LEGACY" || true
                echo 'rift-install: could not move the invalid app to legacy recovery' >&2
                remove_stage
                release_lock
                return 1
            fi
            prior=legacy
        fi
    fi
    if ! in_shared /bin/mv -- "$staged" "$APP"; then
        if [[ "$prior" == backup ]]; then
            in_shared /bin/mv -- "$BACKUP" "$APP" || echo "rift-install: the previous app is preserved at $BACKUP" >&2
        elif [[ "$prior" == legacy ]]; then
            in_shared /bin/mv -- "$LEGACY" "$APP" || echo "rift-install: the previous app is preserved at $LEGACY" >&2
        fi
        if [[ -n "$preserved_legacy" ]]; then
            in_shared /bin/mv -- "$preserved_legacy" "$LEGACY" || echo "rift-install: the older legacy copy is preserved at $preserved_legacy" >&2
        fi
        echo 'rift-install: could not move the staged Rift Fork.app into place' >&2
        remove_stage
        release_lock
        return 1
    fi
    remove_stage
    release_lock
    APP_UPDATED=1
    echo "Rift Fork.app installed at $APP"
}

make_wrapper() {
    cat > "$1" <<'SCRIPT'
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
}

write_launch_agent_plist() {
    local dest="$1"
    cat > "$dest" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>git.acsandmann.rift</string>
    <key>ProgramArguments</key><array><string></string></array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key><string></string>
        <key>RUST_LOG</key><string>error,warn,info</string>
    </dict>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>Crashed</key><true/></dict>
    <key>StandardOutPath</key><string></string>
    <key>StandardErrorPath</key><string></string>
    <key>ProcessType</key><string>Interactive</string>
    <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PLIST
    /usr/libexec/PlistBuddy -c "Set :ProgramArguments:0 \"$APP/Contents/MacOS/rift\"" "$dest" &&
        /usr/bin/plutil -replace EnvironmentVariables.PATH -string "$BIN_DIR:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$dest" &&
        /usr/bin/plutil -replace StandardOutPath -string "$LOG_DIR/rift-fork.out.log" "$dest" &&
        /usr/bin/plutil -replace StandardErrorPath -string "$LOG_DIR/rift-fork.err.log" "$dest" &&
        /usr/bin/plutil -lint "$dest" >/dev/null
}

atomic_install_file() {
    local source="$1" dest="$2" mode="$3" dir tempfile
    dir="$(dirname "$dest")"
    /bin/mkdir -p "$dir" || return 1
    tempfile="$(mktemp "$dir/.rift-tmp.XXXXXX")" || return 1
    if ! /usr/bin/install -m "$mode" "$source" "$tempfile" || ! /bin/mv -f -- "$tempfile" "$dest"; then
        rm -f -- "$tempfile"
        return 1
    fi
}

restore_agent_plist() {
    local changed="$1" had_old="$2"
    [[ "$changed" == 1 ]] || return 0
    if [[ "$had_old" == 1 ]]; then
        atomic_install_file "$tmp/agent.previous" "$AGENT" 644
    else
        rm -f -- "$AGENT"
    fi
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

stop_unmanaged_rift() {
    local cli="$APP/Contents/MacOS/rift-cli" response
    response="$("$cli" query workspaces 2>/dev/null)" || return 0
    [[ "$response" == \[* ]] || return 0
    "$cli" execute save-and-exit >"$tmp/quit-rift.log" 2>&1 || true
    if "$cli" query workspaces >/dev/null 2>&1; then
        cat "$tmp/quit-rift.log" >&2
        echo 'rift-install: the previous Rift is still running in this login session' >&2
        return 1
    fi
}

attach_current() {
    local app_updated="${1:-0}" domain service changed=0 had_old=0 loaded=0
    if ! valid_app_any_rev "$APP"; then
        echo "rift-install: no valid Rift Fork.app is installed at $APP" >&2
        return 1
    fi
    if [[ "$DRY_RUN" == 1 ]]; then
        echo "Dry run: would attach the installed Rift Fork.app at $APP."
        return 0
    fi
    domain="gui/$(id -u)"
    service="$domain/git.acsandmann.rift"
    /bin/mkdir -p "$BIN_DIR" "$(dirname "$AGENT")" "$LOG_DIR" || return 1
    make_wrapper "$tmp/rift" || return 1
    if [[ ! -f "$BIN_DIR/rift" || -L "$BIN_DIR/rift" ]] || ! /usr/bin/cmp -s "$tmp/rift" "$BIN_DIR/rift" || [[ ! -x "$BIN_DIR/rift" ]]; then
        atomic_install_file "$tmp/rift" "$BIN_DIR/rift" 755 || return 1
    fi
    if [[ ! -L "$BIN_DIR/rift-cli" || "$(readlink "$BIN_DIR/rift-cli")" != "$APP/Contents/MacOS/rift-cli" ]]; then
        /bin/ln -sfn "$APP/Contents/MacOS/rift-cli" "$BIN_DIR/rift-cli" || return 1
    fi
    write_launch_agent_plist "$tmp/agent.plist" || return 1
    if [[ ! -f "$AGENT" || -L "$AGENT" ]] || ! /usr/bin/cmp -s "$tmp/agent.plist" "$AGENT"; then changed=1; fi
    if [[ -f "$AGENT" && ! -L "$AGENT" ]]; then had_old=1; fi
    if launchctl print "$service" >/dev/null 2>&1; then loaded=1; fi

    if [[ "$changed" == 1 || "$loaded" == 0 ]]; then
        if [[ "$changed" == 1 && "$had_old" == 1 ]]; then
            /bin/cp -p -- "$AGENT" "$AGENT.previous" || return 1
            /bin/cp -p -- "$AGENT" "$tmp/agent.previous" || return 1
        fi
        if [[ "$changed" == 1 ]]; then
            atomic_install_file "$tmp/agent.plist" "$AGENT" 644 || return 1
        fi
        if [[ "$loaded" == 1 ]]; then
            if ! launchctl bootout "$service"; then
                restore_agent_plist "$changed" "$had_old" || true
                echo 'rift-install: could not unload the existing Rift agent' >&2
                return 1
            fi
        fi
        if ! stop_unmanaged_rift; then
            restore_agent_plist "$changed" "$had_old" || true
            return 1
        fi
        if ! bootstrap_agent "$domain"; then
            restore_agent_plist "$changed" "$had_old" || true
            echo 'rift-install: could not start the Rift agent' >&2
            return 1
        fi
    elif [[ "$app_updated" == 1 ]]; then
        if ! launchctl kickstart -k "$service"; then
            echo 'rift-install: could not restart the Rift agent' >&2
            return 1
        fi
    fi

    echo 'Rift agent configured for this login. Check it with: rift-cli query workspaces'
    if ! "$APP/Contents/MacOS/rift-cli" query workspaces >/dev/null 2>&1; then
        echo "If this build requests Accessibility, approve $APP/Contents/MacOS/rift in System Settings, then run: rift"
    fi
}

run_install() {
    APP_UPDATED=0
    CANDIDATE_SOURCE=""
    if [[ -n "$APP_SOURCE" ]]; then
        resolve_local_source || return 1
        if [[ "$FORCE_INSTALL" != 1 ]] && verify_app "$APP" "$EXPECTED_REVISION" >/dev/null 2>&1; then
            CANDIDATE_SOURCE=""
        fi
    else
        resolve_submodule || return 1
        parse_pin || return 1
        if [[ "$PIN_REVISION" != "$SUBMODULE_REVISION" ]]; then
            echo "rift-install: release pin REVISION $PIN_REVISION does not match the vendor/rift commit $SUBMODULE_REVISION" >&2
            return 1
        fi
        EXPECTED_REVISION="$SUBMODULE_REVISION"
        resolve_release_repo || return 1
        if [[ "$FORCE_INSTALL" != 1 ]] && verify_app "$APP" "$EXPECTED_REVISION" >/dev/null 2>&1; then
            CANDIDATE_SOURCE=""
        else
            download_remote_candidate || return 1
        fi
    fi
    if [[ "$DRY_RUN" == 1 ]]; then
        echo "Dry run: verified the Rift Fork.app for revision $EXPECTED_REVISION; nothing installed or attached."
        return 0
    fi
    if [[ -n "$CANDIDATE_SOURCE" ]]; then
        install_candidate "$CANDIDATE_SOURCE" "$EXPECTED_REVISION" || return 1
    else
        APP_UPDATED=0
    fi
    attach_current "$APP_UPDATED"
}

run_rollback() {
    local swap
    if [[ ! -d "$BACKUP" || -L "$BACKUP" ]]; then
        echo "rift-install: no previous Rift Fork.app backup to roll back to" >&2
        return 1
    fi
    if ! valid_app_any_rev "$BACKUP"; then
        echo "rift-install: the backup at $BACKUP is not a valid Rift Fork.app" >&2
        return 1
    fi
    if [[ "$DRY_RUN" == 1 ]]; then
        echo "Dry run: would roll back $APP to the previous valid app at $BACKUP."
        return 0
    fi
    ensure_applications_dir || return 1
    acquire_lock || return 1
    if ! valid_app_any_rev "$BACKUP"; then
        release_lock
        echo "rift-install: the backup at $BACKUP is not a valid Rift Fork.app" >&2
        return 1
    fi
    swap="$APPLICATIONS_DIR/.Rift Fork.app.rollback.$$"
    if [[ -e "$swap" || -L "$swap" ]]; then
        release_lock
        echo "rift-install: rollback path already exists: $swap" >&2
        return 1
    fi
    if [[ -e "$APP" || -L "$APP" ]]; then
        if ! in_shared /bin/mv -- "$APP" "$swap"; then
            release_lock
            return 1
        fi
        if ! in_shared /bin/mv -- "$BACKUP" "$APP"; then
            in_shared /bin/mv -- "$swap" "$APP" || true
            release_lock
            echo 'rift-install: could not put the backup app into place' >&2
            return 1
        fi
        if ! in_shared /bin/mv -- "$swap" "$BACKUP"; then
            in_shared /bin/mv -- "$APP" "$BACKUP" || true
            in_shared /bin/mv -- "$swap" "$APP" || true
            release_lock
            echo 'rift-install: could not preserve the replaced app as backup' >&2
            return 1
        fi
    else
        if ! in_shared /bin/mv -- "$BACKUP" "$APP"; then
            release_lock
            return 1
        fi
    fi
    release_lock
    if ! valid_app_any_rev "$APP"; then
        echo "rift-install: the restored app at $APP failed verification" >&2
        return 1
    fi
    echo "Rolled back $APP to the previous valid app."
    attach_current 1
}

show_status() {
    local app_bundle=none app_rev=none backup_rev=none program=none cli_target=none value
    if [[ -e "$APP" || -L "$APP" ]]; then
        value="$(bundle_id "$APP" 2>/dev/null || true)"
        [[ -n "$value" ]] && app_bundle="$value"
        value="$(bundle_revision "$APP" 2>/dev/null || true)"
        [[ -n "$value" ]] && app_rev="$value"
    fi
    if [[ -e "$BACKUP" || -L "$BACKUP" ]]; then
        value="$(bundle_revision "$BACKUP" 2>/dev/null || true)"
        [[ -n "$value" ]] && backup_rev="$value"
    fi
    if [[ -f "$AGENT" && ! -L "$AGENT" ]]; then
        value="$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$AGENT" 2>/dev/null || true)"
        [[ -n "$value" ]] && program="$value"
    fi
    if [[ -L "$BIN_DIR/rift-cli" ]]; then
        value="$(readlink "$BIN_DIR/rift-cli" 2>/dev/null || true)"
        [[ -n "$value" ]] && cli_target="$value"
    fi
    printf 'App: %s\n' "$APP"
    printf 'Bundle: %s\n' "$app_bundle"
    printf 'Revision: %s\n' "$app_rev"
    printf 'Backup: %s\n' "$BACKUP"
    printf 'BackupRevision: %s\n' "$backup_rev"
    printf 'Agent: %s\n' "$AGENT"
    printf 'Program: %s\n' "$program"
    printf 'CLI: %s\n' "$cli_target"
}

cleanup() {
    local rc=$?
    trap - EXIT INT TERM
    if [[ -n "${stage_root:-}" ]]; then
        if [[ -d "$APPLICATIONS_DIR" ]]; then
            in_shared /bin/rm -rf -- "$stage_root" || true
        fi
        stage_root=""
    fi
    if [[ -n "${tmp:-}" ]]; then
        /bin/rm -rf -- "$tmp" || true
        tmp=""
    fi
    release_lock || true
    exit "$rc"
}

main() {
    local mode=default
    case "$#:${1:-}" in
        0:) mode=default ;;
        1:--update) mode=update ;;
        1:--attach) mode=attach ;;
        1:--rollback) mode=rollback ;;
        1:--status) mode=status ;;
        1:-h|1:--help)
            echo 'Usage: rift-install.sh [--update] [--attach] [--rollback] [--status]'
            return 0
            ;;
        *)
            echo 'Usage: rift-install.sh [--update] [--attach] [--rollback] [--status]' >&2
            return 2
            ;;
    esac
    if [[ "$(id -u)" == 0 ]]; then
        echo 'rift-install: run as the account user, not root' >&2
        return 1
    fi
    if [[ "$mode" != status && "$(uname -m)" != arm64 ]]; then
        echo 'rift-install: the Rift fork is Apple Silicon only' >&2
        return 1
    fi
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap cleanup EXIT
    if [[ "$mode" == status ]]; then
        show_status
        return 0
    fi
    tmp="$(mktemp -d)" || return 1
    case "$mode" in
        default|update) run_install ;;
        attach) attach_current 0 ;;
        rollback) run_rollback ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
