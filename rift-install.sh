#!/bin/bash
# Install or update one signed Rift Fork.app at a fixed path and attach it to local accounts.
# Usage: rift-install.sh [--update | --attach | --all-accounts | --rollback | --status]
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$DOTFILES_DIR/rift-app/signing.env"

APPLICATIONS_DIR="${RIFT_APPLICATIONS_DIR:-/Applications}"
[[ "$APPLICATIONS_DIR" == / ]] || APPLICATIONS_DIR="${APPLICATIONS_DIR%/}"
APP="$APPLICATIONS_DIR/Rift Fork.app"
BACKUP="$APPLICATIONS_DIR/.Rift Fork.app.previous"
LEGACY="$APPLICATIONS_DIR/.Rift Fork.app.legacy"
PROVENANCE="$APPLICATIONS_DIR/.Rift Fork.app.release"
BACKUP_PROVENANCE="$APPLICATIONS_DIR/.Rift Fork.app.previous.release"
LOCK="$APPLICATIONS_DIR/.Rift Fork.app.lock"
RELEASE_PIN="${RIFT_RELEASE_PIN:-$DOTFILES_DIR/rift-release.pin}"
APP_SOURCE="${RIFT_APP_SOURCE:-}"
SOURCE_REVISION="${RIFT_SOURCE_REVISION:-}"
FORCE_INSTALL="${RIFT_FORCE_INSTALL:-0}"
DRY_RUN="${RIFT_INSTALL_DRY_RUN:-0}"

BIN_DIR="$HOME/.local/bin"
AGENT="$HOME/Library/LaunchAgents/git.acsandmann.rift.plist"
LOG_DIR="$HOME/Library/Logs"
RESTART_MARKER="$HOME/Library/Application Support/Rift Fork/restart-required"
ASSET="rift-fork-macos-arm64.tar.gz"

tmp=""
stage_root=""
stage_old=0
lock_held=0
APP_UPDATED=0
CANDIDATE_SOURCE=""
EXPECTED_REVISION=""
PIN_REVISION=""
PIN_SHA256=""
SUBMODULE_REVISION=""
RELEASE_URL=""
SOURCE_KIND=""
SOURCE_PIN=""
SNAPSHOT_PRESENT=0
ATTACH_ACTIVE=0
ATTACH_SNAPSHOT_READY=0
ATTACH_LOADED=0
ATTACH_DOMAIN=""
ATTACH_LAUNCHD_MUTATED=0
RESTORE_AGENT_OK=0
PROVENANCE_RECOVERY=""
OTHER_ACCOUNTS=()
helper_root=""

validate_applications_dir() {
    if [[ -z "$APPLICATIONS_DIR" || "$APPLICATIONS_DIR" != /* ]]; then
        echo 'rift-install: RIFT_APPLICATIONS_DIR must be an absolute path' >&2
        return 1
    fi
    if [[ "$APPLICATIONS_DIR" == *$'\n'* || "$APPLICATIONS_DIR" == *$'\r'* ]]; then
        echo 'rift-install: RIFT_APPLICATIONS_DIR contains a disallowed character' >&2
        return 1
    fi
}

app_digest() {
    local app="$1"
    (cd "$app" && find . -type f -print | LC_ALL=C sort | while IFS= read -r file; do
        printf '%s ' "$file"
        shasum -a 256 "$file" | awk '{print $1}'
    done) | shasum -a 256 | awk '{print $1}'
}

bundle_id() { /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null; }
bundle_revision() { /usr/libexec/PlistBuddy -c 'Print :RiftBuildRevision' "$1/Contents/Info.plist" 2>/dev/null; }

verify_app() {
    local app="$1" revision="$2" id stored_revision daemon_version cli_version
    [[ "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || return 1
    [[ -d "$app" && ! -L "$app" && -d "$app/Contents" && ! -L "$app/Contents" ]] || return 1
    [[ -d "$app/Contents/MacOS" && ! -L "$app/Contents/MacOS" ]] || return 1
    [[ -d "$app/Contents/Resources" && ! -L "$app/Contents/Resources" ]] || return 1
    [[ -f "$app/Contents/Info.plist" && ! -L "$app/Contents/Info.plist" ]] || return 1
    [[ -f "$app/Contents/Resources/Rift.icns" && ! -L "$app/Contents/Resources/Rift.icns" ]] || return 1
    [[ -f "$app/Contents/Resources/Assets.car" && ! -L "$app/Contents/Resources/Assets.car" ]] || return 1
    [[ -f "$app/Contents/MacOS/rift" && ! -L "$app/Contents/MacOS/rift" && -x "$app/Contents/MacOS/rift" ]] || return 1
    [[ -f "$app/Contents/MacOS/rift-cli" && ! -L "$app/Contents/MacOS/rift-cli" && -x "$app/Contents/MacOS/rift-cli" ]] || return 1
    [[ -f "$app/Contents/MacOS/rift-swap" && ! -L "$app/Contents/MacOS/rift-swap" && -x "$app/Contents/MacOS/rift-swap" ]] || return 1
    id="$(bundle_id "$app")" || return 1
    [[ "$id" == "$RIFT_APP_BUNDLE_ID" ]] || return 1
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$app/Contents/Info.plist" 2>/dev/null)" == Rift ]] || return 1
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$app/Contents/Info.plist" 2>/dev/null)" == Rift ]] || return 1
    stored_revision="$(bundle_revision "$app")" || return 1
    [[ "$stored_revision" == "$revision" ]] || return 1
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

valid_app_any_rev() {
    local app="$1" revision
    [[ -d "$app" && ! -L "$app" ]] || return 1
    revision="$(bundle_revision "$app")" || return 1
    [[ "$revision" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || return 1
    verify_app "$app" "$revision"
}

read_provenance() {
    local file="$1" line
    local seen_rev=0 seen_source=0 seen_pin=0 seen_digest=0
    PROV_REVISION=""
    PROV_SOURCE=""
    PROV_PIN=""
    PROV_DIGEST=""
    [[ -f "$file" && ! -L "$file" && -r "$file" ]] || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        case "$line" in
            REVISION=*)
                [[ "$seen_rev" == 0 ]] || return 1
                seen_rev=1
                PROV_REVISION="${line#REVISION=}"
                ;;
            SOURCE=*)
                [[ "$seen_source" == 0 ]] || return 1
                seen_source=1
                PROV_SOURCE="${line#SOURCE=}"
                ;;
            PIN_SHA256=*)
                [[ "$seen_pin" == 0 ]] || return 1
                seen_pin=1
                PROV_PIN="${line#PIN_SHA256=}"
                ;;
            APP_SHA256=*)
                [[ "$seen_digest" == 0 ]] || return 1
                seen_digest=1
                PROV_DIGEST="${line#APP_SHA256=}"
                ;;
            *) return 1 ;;
        esac
    done < "$file"
    [[ "$seen_rev" == 1 && "$seen_source" == 1 && "$seen_pin" == 1 && "$seen_digest" == 1 ]] || return 1
    [[ "$PROV_REVISION" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || return 1
    [[ "$PROV_SOURCE" == release || "$PROV_SOURCE" == local ]] || return 1
    [[ "$PROV_PIN" == - || "$PROV_PIN" =~ ^[0-9a-f]{64}$ ]] || return 1
    [[ "$PROV_DIGEST" =~ ^[0-9a-f]{64}$ ]]
}

provenance_matches() {
    local file="$1" expected_rev="$2" expected_source="$3" expected_pin="$4" expected_digest="$5"
    read_provenance "$file" || return 1
    [[ "$PROV_REVISION" == "$expected_rev" && "$PROV_SOURCE" == "$expected_source" && "$PROV_PIN" == "$expected_pin" && "$PROV_DIGEST" == "$expected_digest" ]]
}

provenance_digest() {
    read_provenance "$1" || return 1
    printf '%s\n' "$PROV_DIGEST"
}

reconcile_provenance_file() {
    local dest="$1" app="$2" candidate digest actual
    shift 2
    if [[ ! -d "$app" || -L "$app" ]]; then
        if [[ -e "$dest" || -L "$dest" ]]; then
            in_shared /bin/rm -f -- "$dest" 2>/dev/null || return 1
        fi
        return 0
    fi
    actual="$(app_digest "$app")" || return 1
    for candidate in "$@"; do
        [[ -f "$candidate" && ! -L "$candidate" ]] || continue
        digest="$(provenance_digest "$candidate")" || continue
        [[ "$digest" == "$actual" ]] || continue
        if [[ -f "$dest" && ! -L "$dest" ]] && /usr/bin/cmp -s "$candidate" "$dest"; then
            return 0
        fi
        write_shared_file_atomic "$candidate" "$dest" || return 1
        return 0
    done
    if read_provenance "$dest" && [[ "$PROV_DIGEST" == "$actual" ]]; then
        return 0
    fi
    if [[ -e "$dest" || -L "$dest" ]]; then
        in_shared /bin/rm -f -- "$dest" 2>/dev/null || return 1
    fi
    return 0
}

reconcile_provenance_state() {
    local mode="$1" rc=0
    if [[ "${lock_held:-0}" != 1 ]]; then
        echo 'rift-install: refusing to reconcile provenance without the install lock' >&2
        return 1
    fi
    [[ -n "${tmp:-}" && -d "$tmp" ]] || return 0
    case "$mode" in
        install)
            reconcile_provenance_file "$PROVENANCE" "$APP" \
                "$tmp/provenance.new" "$tmp/old.provenance" "$tmp/old.backup.provenance" || rc=1
            reconcile_provenance_file "$BACKUP_PROVENANCE" "$BACKUP" \
                "$tmp/old.provenance" "$tmp/old.backup.provenance" "$tmp/provenance.new" || rc=1
            if [[ -n "${stage_root:-}" && -d "$stage_root/Rift Fork.app" ]]; then
                reconcile_provenance_file "$stage_root/Rift Fork.app.release" "$stage_root/Rift Fork.app" \
                    "$tmp/provenance.new" "$tmp/old.provenance" "$tmp/old.backup.provenance" || rc=1
            fi
            ;;
        rollback|rollback-restored)
            if [[ "$mode" == rollback ]]; then
                reconcile_provenance_file "$PROVENANCE" "$APP" \
                    "$tmp/rb.backup.prov" "$tmp/rb.app.prov" || rc=1
                reconcile_provenance_file "$BACKUP_PROVENANCE" "$BACKUP" \
                    "$tmp/rb.app.prov" "$tmp/rb.backup.prov" || rc=1
            else
                reconcile_provenance_file "$PROVENANCE" "$APP" \
                    "$tmp/rb.app.prov" "$tmp/rb.backup.prov" || rc=1
                reconcile_provenance_file "$BACKUP_PROVENANCE" "$BACKUP" \
                    "$tmp/rb.backup.prov" "$tmp/rb.app.prov" || rc=1
            fi
            ;;
    esac
    return "$rc"
}

reconcile_recovery_provenance() {
    local mode="${PROVENANCE_RECOVERY:-}"
    [[ -n "$mode" ]] || return 0
    if [[ "${lock_held:-0}" != 1 ]]; then
        echo 'rift-install: skipping provenance reconciliation because the install lock is not held' >&2
        PROVENANCE_RECOVERY=""
        return 0
    fi
    if ! reconcile_provenance_state "$mode"; then
        echo 'rift-install: could not reconcile recovery provenance' >&2
        PROVENANCE_RECOVERY=""
        return 1
    fi
    PROVENANCE_RECOVERY=""
    return 0
}

installed_matches() {
    local revision="$1" source="$2" pin="$3" digest
    verify_app "$APP" "$revision" >/dev/null 2>&1 || return 1
    digest="$(app_digest "$APP")" || return 1
    provenance_matches "$PROVENANCE" "$revision" "$source" "$pin" "$digest"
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
    local line pin_rev="" pin_sha="" seen_rev=0 seen_sha=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        case "$line" in
            REVISION=*)
                if [[ "$seen_rev" == 1 ]]; then echo 'rift-install: malformed release pin: duplicate REVISION' >&2; return 1; fi
                seen_rev=1
                pin_rev="${line#REVISION=}"
                ;;
            SHA256=*)
                if [[ "$seen_sha" == 1 ]]; then echo 'rift-install: malformed release pin: duplicate SHA256' >&2; return 1; fi
                seen_sha=1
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
        exec 9<&- || true
        echo 'rift-install: cannot acquire the install lock' >&2
        return 1
    fi
    lock_held=1
}

release_lock() {
    if [[ "${lock_held:-0}" == 1 ]]; then
        if [[ -n "${PROVENANCE_RECOVERY:-}" ]]; then
            reconcile_recovery_provenance || true
        fi
        exec 9<&- || true
        lock_held=0
    elif [[ -n "${PROVENANCE_RECOVERY:-}" ]]; then
        reconcile_recovery_provenance || true
    fi
}

remove_stage() {
    if [[ -n "${stage_root:-}" && "${stage_old:-0}" != 1 ]]; then
        in_shared /bin/rm -rf -- "$stage_root" 2>/dev/null || true
        stage_root=""
    fi
}

dispose_stage() {
    stage_old=0
    remove_stage
}

write_shared_file_atomic() {
    local source="$1" dest="$2" dir temp
    dir="$(dirname "$dest")"
    temp="$(in_shared /usr/bin/mktemp "$dir/.rift-tmp.XXXXXX")" || return 1
    if ! in_shared /usr/bin/install -m 644 "$source" "$temp" ||
        ! in_shared /usr/bin/perl -e 'rename($ARGV[0], $ARGV[1]) or exit 1' "$temp" "$dest"; then
        in_shared /bin/rm -f -- "$temp" 2>/dev/null || true
        return 1
    fi
}

snapshot_shared_file() {
    local source="$1" dest="$2"
    SNAPSHOT_PRESENT=0
    if [[ -f "$source" && ! -L "$source" ]]; then
        if in_shared /bin/cat -- "$source" > "$dest"; then
            SNAPSHOT_PRESENT=1
        else
            return 1
        fi
    fi
}

preserve_install_failure() {
    local message="$1"
    echo "$message" >&2
    if ! reconcile_provenance_state install; then
        echo 'rift-install: could not reconcile recovery provenance' >&2
    fi
    PROVENANCE_RECOVERY=""
    echo "rift-install: the previous app is preserved at $stage_root/Rift Fork.app" >&2
    stage_old=1
}

install_candidate() {
    local source="$1" revision="$2" kind="$3" pin="$4"
    local staged old_valid=0 old_prov=0 had_marker=0 helper new_digest new_prov="$tmp/provenance.new"
    ensure_applications_dir || return 1
    stage_root="$(in_shared /usr/bin/mktemp -d "$APPLICATIONS_DIR/.rift-staging.XXXXXX")" || {
        stage_root=""
        return 1
    }
    stage_old=1
    if ! in_shared /bin/chmod 755 "$stage_root"; then
        dispose_stage
        return 1
    fi
    staged="$stage_root/Rift Fork.app"
    if ! in_shared /usr/bin/ditto "$source" "$staged"; then
        echo 'rift-install: could not stage the Rift Fork.app copy' >&2
        dispose_stage
        return 1
    fi
    if ! in_shared /bin/chmod -R a+rX "$staged"; then
        echo 'rift-install: could not normalize staged app permissions' >&2
        dispose_stage
        return 1
    fi
    if ! verify_app "$staged" "$revision"; then
        echo 'rift-install: the staged Rift Fork.app failed verification' >&2
        dispose_stage
        return 1
    fi
    new_digest="$(app_digest "$staged")" || {
        dispose_stage
        return 1
    }
    if ! printf 'REVISION=%s\nSOURCE=%s\nPIN_SHA256=%s\nAPP_SHA256=%s\n' \
        "$revision" "$kind" "$pin" "$new_digest" > "$new_prov"; then
        dispose_stage
        return 1
    fi

    if [[ ! -e "$APP" && ! -L "$APP" ]]; then
        if ! in_shared /bin/mv -- "$staged" "$APP"; then
            echo 'rift-install: could not move the staged Rift Fork.app into place' >&2
            dispose_stage
            return 1
        fi
        if ! write_shared_file_atomic "$new_prov" "$PROVENANCE"; then
            echo 'rift-install: could not record the installed app provenance' >&2
            dispose_stage
            return 1
        fi
        dispose_stage
        APP_UPDATED=1
        echo "Rift Fork.app installed at $APP"
        return 0
    fi

    if valid_app_any_rev "$APP"; then
        old_valid=1
    fi
    snapshot_shared_file "$PROVENANCE" "$tmp/old.provenance" || {
        dispose_stage
        return 1
    }
    old_prov="$SNAPSHOT_PRESENT"
    snapshot_shared_file "$BACKUP_PROVENANCE" "$tmp/old.backup.provenance" || {
        dispose_stage
        return 1
    }
    PROVENANCE_RECOVERY="install"

    if [[ -e "$RESTART_MARKER" || -L "$RESTART_MARKER" ]]; then had_marker=1; fi
    if ! write_restart_marker; then
        echo 'rift-install: could not mark the Rift agent for restart' >&2
        dispose_stage
        return 1
    fi
    if ! in_shared "$staged/Contents/MacOS/rift-swap" "$staged" "$APP"; then
        echo 'rift-install: could not atomically exchange the staged Rift Fork.app with the installed app' >&2
        restore_restart_marker_state "$had_marker"
        dispose_stage
        return 1
    fi
    stage_old=1
    helper="$APP/Contents/MacOS/rift-swap"

    if [[ "$old_valid" == 1 ]]; then
        if [[ -e "$BACKUP" || -L "$BACKUP" ]]; then
            if ! in_shared "$helper" "$staged" "$BACKUP"; then
                preserve_install_failure 'rift-install: could not exchange the installed app with the backup'
                return 1
            fi
        else
            if ! in_shared /bin/mv -- "$staged" "$BACKUP"; then
                preserve_install_failure 'rift-install: could not move the installed app to backup'
                return 1
            fi
        fi
        if [[ "$old_prov" == 1 ]]; then
            if ! write_shared_file_atomic "$tmp/old.provenance" "$BACKUP_PROVENANCE"; then
                echo 'rift-install: could not record the backup app provenance' >&2
                in_shared /bin/rm -f -- "$BACKUP_PROVENANCE" 2>/dev/null || true
                dispose_stage
                return 1
            fi
        else
            if ! in_shared /bin/rm -f -- "$BACKUP_PROVENANCE"; then
                echo 'rift-install: could not clear the backup app provenance' >&2
                dispose_stage
                return 1
            fi
        fi
        if ! write_shared_file_atomic "$new_prov" "$PROVENANCE"; then
            echo 'rift-install: could not record the installed app provenance' >&2
            dispose_stage
            return 1
        fi
        PROVENANCE_RECOVERY=""
        dispose_stage
        APP_UPDATED=1
        echo "Rift Fork.app installed at $APP"
        return 0
    fi

    if [[ -e "$LEGACY" || -L "$LEGACY" ]]; then
        if ! in_shared "$helper" "$staged" "$LEGACY"; then
            preserve_install_failure 'rift-install: could not exchange the invalid app with the legacy recovery copy'
            return 1
        fi
    else
        if ! in_shared /bin/mv -- "$staged" "$LEGACY"; then
            preserve_install_failure 'rift-install: could not move the invalid app to legacy recovery'
            return 1
        fi
    fi
    if ! write_shared_file_atomic "$new_prov" "$PROVENANCE"; then
        echo 'rift-install: could not record the installed app provenance' >&2
        dispose_stage
        return 1
    fi
    PROVENANCE_RECOVERY=""
    dispose_stage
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
    local args_json
    args_json="$(/usr/bin/perl -MEncode=decode -MJSON::PP -e 'print encode_json([decode("UTF-8", $ARGV[0], Encode::FB_CROAK)])' "$APP/Contents/MacOS/rift")" || return 1
    /usr/bin/plutil -replace ProgramArguments -json "$args_json" "$dest" &&
        /usr/bin/plutil -replace EnvironmentVariables.PATH -string "$BIN_DIR:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$dest" &&
        /usr/bin/plutil -replace StandardOutPath -string "$LOG_DIR/rift-fork.out.log" "$dest" &&
        /usr/bin/plutil -replace StandardErrorPath -string "$LOG_DIR/rift-fork.err.log" "$dest" &&
        /usr/bin/plutil -lint "$dest" >/dev/null
}

rename_replace() {
    local source="$1" dest="$2" message="$3"
    if ! /usr/bin/perl -e 'rename($ARGV[0], $ARGV[1]) or exit 1' "$source" "$dest"; then
        echo "${message}: $dest" >&2
        return 1
    fi
}

atomic_install_file() {
    local source="$1" dest="$2" mode="$3" dir tempfile
    dir="$(dirname "$dest")"
    /bin/mkdir -p "$dir" || return 1
    tempfile="$(mktemp "$dir/.rift-tmp.XXXXXX")" || return 1
    if ! /usr/bin/install -m "$mode" "$source" "$tempfile" ||
        ! rename_replace "$tempfile" "$dest" 'rift-install: cannot replace'; then
        rm -f -- "$tempfile"
        return 1
    fi
}

install_symlink_atomic() {
    local target="$1" dest="$2" dir tempfile
    dir="$(dirname "$dest")"
    /bin/mkdir -p "$dir" || return 1
    tempfile="$(mktemp "$dir/.rift-link.XXXXXX")" || return 1
    rm -f -- "$tempfile"
    if ! /bin/ln -s "$target" "$tempfile" ||
        ! rename_replace "$tempfile" "$dest" 'rift-install: cannot replace link'; then
        rm -f -- "$tempfile"
        return 1
    fi
}

snapshot_user_path() {
    local name="$1" path="$2" dir="$tmp/snap"
    if [[ -L "$path" ]]; then
        printf 'symlink\n' > "$dir/$name.kind" || return 1
        /usr/bin/readlink "$path" > "$dir/$name.target" || return 1
    elif [[ -f "$path" ]]; then
        printf 'file\n' > "$dir/$name.kind" || return 1
        /bin/cp -p -- "$path" "$dir/$name.file" || return 1
    elif [[ -e "$path" ]]; then
        echo "rift-install: unsupported existing path type: $path" >&2
        return 1
    else
        printf 'absent\n' > "$dir/$name.kind" || return 1
    fi
}

restore_user_path() {
    local name="$1" path="$2" dir="$tmp/snap" kind target tempfile
    kind="$(cat "$dir/$name.kind")" || return 1
    case "$kind" in
        absent)
            if [[ -e "$path" || -L "$path" ]]; then
                rm -f -- "$path"
            fi
            ;;
        symlink)
            target="$(cat "$dir/$name.target")" || return 1
            install_symlink_atomic "$target" "$path"
            ;;
        file)
            /bin/mkdir -p "$(dirname "$path")" || return 1
            tempfile="$(mktemp "$(dirname "$path")/.rift-restore.XXXXXX")" || return 1
            if ! /bin/cp -p -- "$dir/$name.file" "$tempfile" ||
                ! rename_replace "$tempfile" "$path" 'rift-install: cannot restore'; then
                rm -f -- "$tempfile"
                return 1
            fi
            ;;
        *)
            return 1
            ;;
    esac
}

snapshot_copy_atomic() {
    local name="$1" dest="$2" dir="$tmp/snap" kind target tempfile
    kind="$(cat "$dir/$name.kind")" || return 1
    /bin/mkdir -p "$(dirname "$dest")" || return 1
    tempfile="$(mktemp "$(dirname "$dest")/.rift-tmp.XXXXXX")" || return 1
    case "$kind" in
        file)
            if ! /bin/cp -p -- "$dir/$name.file" "$tempfile" ||
                ! rename_replace "$tempfile" "$dest" 'rift-install: cannot restore'; then
                rm -f -- "$tempfile"
                return 1
            fi
            ;;
        symlink)
            target="$(cat "$dir/$name.target")" || { rm -f -- "$tempfile"; return 1; }
            rm -f -- "$tempfile"
            if ! /bin/ln -s "$target" "$tempfile" ||
                ! rename_replace "$tempfile" "$dest" 'rift-install: cannot restore link'; then
                rm -f -- "$tempfile"
                return 1
            fi
            ;;
        *)
            rm -f -- "$tempfile"
            return 1
            ;;
    esac
}

restore_attach_snapshots() {
    local rc=0
    RESTORE_AGENT_OK=0
    restore_user_path wrapper "$BIN_DIR/rift" || rc=1
    restore_user_path cli "$BIN_DIR/rift-cli" || rc=1
    if restore_user_path agent "$AGENT"; then RESTORE_AGENT_OK=1; else rc=1; fi
    restore_user_path agent_previous "$AGENT.previous" || rc=1
    return "$rc"
}

previous_agent_restorable() {
    local kind
    [[ "${RESTORE_AGENT_OK:-0}" == 1 && -n "${tmp:-}" ]] || return 1
    kind="$(cat "$tmp/snap/agent.kind" 2>/dev/null)" || return 1
    case "$kind" in
        file) [[ -f "$tmp/snap/agent.file" ]] ;;
        symlink) [[ -f "$tmp/snap/agent.target" && -L "$AGENT" ]] ;;
        *) return 1 ;;
    esac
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

reattach_previous_agent() {
    local domain="$1" agent_kind
    agent_kind="$(cat "$tmp/snap/agent.kind")"
    if [[ "$agent_kind" == absent ]]; then
        echo 'rift-install: the previous Rift agent was loaded but had no plist to restore' >&2
        return 1
    fi
    if bootstrap_agent "$domain"; then
        echo 'rift-install: restored the previous Rift agent' >&2
        return 0
    fi
    echo 'rift-install: could not restore the previous Rift agent' >&2
    return 1
}

recover_attach_state() {
    local domain="$1" loaded="$2" service rc=0
    service="$domain/git.acsandmann.rift"
    if ! restore_attach_snapshots; then
        echo 'rift-install: could not restore all previous Rift account files' >&2
        rc=1
    fi
    if [[ "${ATTACH_LAUNCHD_MUTATED:-0}" == 1 ]]; then
        if [[ "$loaded" == 1 ]]; then
            if ! previous_agent_restorable; then
                echo 'rift-install: the previous Rift agent plist cannot be restored; leaving the current service loaded' >&2
                rc=1
            else
                if launchctl print "$service" >/dev/null 2>&1; then
                    if ! launchctl bootout "$service" >/dev/null 2>&1; then
                        echo 'rift-install: could not unload the Rift agent before restoring the previous one' >&2
                        rc=1
                    fi
                fi
                if launchctl print "$service" >/dev/null 2>&1; then
                    echo 'rift-install: the Rift agent is still loaded; cannot restore the previous agent' >&2
                    rc=1
                elif ! reattach_previous_agent "$domain"; then
                    rc=1
                fi
            fi
        elif launchctl print "$service" >/dev/null 2>&1; then
            if ! launchctl bootout "$service" >/dev/null 2>&1; then
                echo 'rift-install: could not unload the replacement Rift agent' >&2
                rc=1
            fi
        fi
    fi
    ATTACH_ACTIVE=0
    ATTACH_SNAPSHOT_READY=0
    ATTACH_LAUNCHD_MUTATED=0
    ATTACH_LOADED=0
    ATTACH_DOMAIN=""
    RESTORE_AGENT_OK=0
    return "$rc"
}

attach_fail() {
    local domain="$1" loaded="$2" message="$3"
    echo "$message" >&2
    recover_attach_state "$domain" "$loaded" || true
    return 0
}

recover_attach_on_exit() {
    [[ "${ATTACH_ACTIVE:-0}" == 1 && "${ATTACH_SNAPSHOT_READY:-0}" == 1 ]] || return 0
    echo 'rift-install: interrupted while attaching; restoring the previous Rift account files' >&2
    recover_attach_state "${ATTACH_DOMAIN:-gui/$(id -u)}" "${ATTACH_LOADED:-0}" || true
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

write_restart_marker() {
    local dir temp
    dir="$(dirname "$RESTART_MARKER")"
    /bin/mkdir -p "$dir" || return 1
    temp="$(mktemp "$dir/.restart-required.XXXXXX")" || return 1
    if ! printf 'Rift Fork.app was updated; restart the Rift agent.\n' > "$temp" ||
        ! /bin/mv -f -- "$temp" "$RESTART_MARKER"; then
        rm -f -- "$temp"
        return 1
    fi
}

remove_restart_marker() {
    if [[ -e "$RESTART_MARKER" || -L "$RESTART_MARKER" ]]; then
        rm -f -- "$RESTART_MARKER" || return 1
    fi
}

restore_restart_marker_state() {
    local existed="$1"
    if [[ "$existed" == 0 ]] && ! remove_restart_marker; then
        echo 'rift-install: could not restore the restart marker state' >&2
    fi
}

attach_current() {
    local app_updated="${1:-0}" domain service changed=0 loaded=0 agent_kind uid offline=0
    if ! valid_app_any_rev "$APP"; then
        echo "rift-install: no valid Rift Fork.app is installed at $APP" >&2
        return 1
    fi
    if [[ "$DRY_RUN" == 1 ]]; then
        echo "Dry run: would attach the installed Rift Fork.app at $APP."
        return 0
    fi
    uid="$(id -u)"
    domain="gui/$uid"
    service="$domain/git.acsandmann.rift"
    if [[ "${RIFT_ATTACH_OFFLINE_OK:-0}" == 1 ]]; then
        if ! launchctl print "gui/$uid" >/dev/null 2>&1; then offline=1; fi
    fi
    /bin/mkdir -p "$tmp/snap" || return 1
    snapshot_user_path wrapper "$BIN_DIR/rift" || return 1
    snapshot_user_path cli "$BIN_DIR/rift-cli" || return 1
    snapshot_user_path agent "$AGENT" || return 1
    snapshot_user_path agent_previous "$AGENT.previous" || return 1
    if [[ "$offline" == 0 ]] && launchctl print "$service" >/dev/null 2>&1; then loaded=1; fi
    ATTACH_ACTIVE=1
    ATTACH_SNAPSHOT_READY=1
    ATTACH_LOADED="$loaded"
    ATTACH_DOMAIN="$domain"
    ATTACH_LAUNCHD_MUTATED=0
    /bin/mkdir -p "$BIN_DIR" "$(dirname "$AGENT")" "$LOG_DIR" || {
        attach_fail "$domain" "$loaded" 'rift-install: could not create Rift account directories'
        return 1
    }
    make_wrapper "$tmp/rift" || return 1
    if [[ ! -f "$BIN_DIR/rift" || -L "$BIN_DIR/rift" ]] || ! /usr/bin/cmp -s "$tmp/rift" "$BIN_DIR/rift" || [[ ! -x "$BIN_DIR/rift" ]]; then
        if ! atomic_install_file "$tmp/rift" "$BIN_DIR/rift" 755; then
            attach_fail "$domain" "$loaded" 'rift-install: could not install the rift wrapper'
            return 1
        fi
    fi
    if [[ ! -L "$BIN_DIR/rift-cli" || "$(readlink "$BIN_DIR/rift-cli")" != "$APP/Contents/MacOS/rift-cli" ]]; then
        if ! install_symlink_atomic "$APP/Contents/MacOS/rift-cli" "$BIN_DIR/rift-cli"; then
            attach_fail "$domain" "$loaded" 'rift-install: could not install the rift-cli link'
            return 1
        fi
    fi
    write_launch_agent_plist "$tmp/agent.plist" || {
        attach_fail "$domain" "$loaded" 'rift-install: could not prepare the Rift agent plist'
        return 1
    }
    if [[ ! -f "$AGENT" || -L "$AGENT" ]] || ! /usr/bin/cmp -s "$tmp/agent.plist" "$AGENT"; then changed=1; fi
    if [[ "$changed" == 1 ]]; then
        agent_kind="$(cat "$tmp/snap/agent.kind")"
        if [[ "$agent_kind" == file || "$agent_kind" == symlink ]]; then
            if ! snapshot_copy_atomic agent "$AGENT.previous"; then
                attach_fail "$domain" "$loaded" 'rift-install: could not preserve the previous Rift agent plist'
                return 1
            fi
        fi
        if ! atomic_install_file "$tmp/agent.plist" "$AGENT" 644; then
            attach_fail "$domain" "$loaded" 'rift-install: could not write the Rift agent plist'
            return 1
        fi
    fi
    if [[ "$offline" == 1 ]]; then
        ATTACH_ACTIVE=0
        ATTACH_SNAPSHOT_READY=0
        echo "Rift agent configured for this account; no active GUI session (gui/$uid), so it will start at next login."
        echo "If this build requests Accessibility, approve $APP/Contents/MacOS/rift after login."
        return 0
    fi

    if [[ "$changed" == 1 || "$loaded" == 0 ]]; then
        if [[ "$loaded" == 1 ]]; then
            ATTACH_LAUNCHD_MUTATED=1
            if ! launchctl bootout "$service"; then
                attach_fail "$domain" "$loaded" 'rift-install: could not unload the existing Rift agent'
                return 1
            fi
        fi
        if ! stop_unmanaged_rift; then
            attach_fail "$domain" "$loaded" 'rift-install: could not stop the unmanaged Rift process'
            return 1
        fi
        ATTACH_LAUNCHD_MUTATED=1
        if ! bootstrap_agent "$domain"; then
            attach_fail "$domain" "$loaded" 'rift-install: could not start the Rift agent'
            return 1
        fi
        if ! remove_restart_marker; then
            echo 'rift-install: could not clear the pending restart marker' >&2
        fi
    elif [[ "$app_updated" == 1 || -e "$RESTART_MARKER" || -L "$RESTART_MARKER" ]]; then
        if ! write_restart_marker; then
            attach_fail "$domain" "$loaded" 'rift-install: could not mark the Rift agent for restart'
            return 1
        fi
        if ! launchctl kickstart -k "$service"; then
            echo 'rift-install: could not restart the Rift agent' >&2
            return 1
        fi
        if ! remove_restart_marker; then
            echo 'rift-install: could not clear the pending restart marker' >&2
        fi
    fi

    ATTACH_ACTIVE=0
    ATTACH_SNAPSHOT_READY=0
    echo 'Rift agent configured for this login. Check it with: rift-cli query workspaces'
    if ! "$APP/Contents/MacOS/rift-cli" query workspaces >/dev/null 2>&1; then
        echo "If this build requests Accessibility, approve $APP/Contents/MacOS/rift in System Settings, then run: rift"
    fi
}

active_app_matches_candidate() {
    local source="$1" installed_digest candidate_digest
    verify_app "$APP" "$EXPECTED_REVISION" >/dev/null 2>&1 || return 1
    [[ -d "$source" && ! -L "$source" ]] || return 1
    installed_digest="$(app_digest "$APP")" || return 1
    candidate_digest="$(app_digest "$source")" || return 1
    [[ "$installed_digest" == "$candidate_digest" ]]
}

repair_installed_provenance() {
    local revision="$1" kind="$2" pin="$3" digest new_prov="$tmp/provenance.repair"
    digest="$(app_digest "$APP")" || return 1
    if ! printf 'REVISION=%s\nSOURCE=%s\nPIN_SHA256=%s\nAPP_SHA256=%s\n' \
        "$revision" "$kind" "$pin" "$digest" > "$new_prov" ||
        ! write_shared_file_atomic "$new_prov" "$PROVENANCE"; then
        echo 'rift-install: could not record the installed app provenance' >&2
        return 1
    fi
    echo "Rift Fork.app provenance repaired at $APP"
}

run_install() {
    APP_UPDATED=0
    CANDIDATE_SOURCE=""
    local kind pin rc=0
    if [[ -n "$APP_SOURCE" ]]; then
        resolve_local_source || return 1
        kind=local
        pin=-
        if [[ "$FORCE_INSTALL" != 1 ]] && installed_matches "$EXPECTED_REVISION" "$kind" "$pin"; then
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
        kind=release
        pin="$PIN_SHA256"
        if [[ "$FORCE_INSTALL" != 1 ]] && installed_matches "$EXPECTED_REVISION" "$kind" "$pin"; then
            CANDIDATE_SOURCE=""
        else
            download_remote_candidate || return 1
        fi
    fi
    SOURCE_KIND="$kind"
    SOURCE_PIN="$pin"
    if [[ "$DRY_RUN" == 1 ]]; then
        echo "Dry run: verified the Rift Fork.app for revision $EXPECTED_REVISION; nothing installed or attached."
        return 0
    fi
    acquire_lock || return 1
    if [[ "$FORCE_INSTALL" != 1 ]] && installed_matches "$EXPECTED_REVISION" "$kind" "$pin"; then
        APP_UPDATED=0
        CANDIDATE_SOURCE=""
    else
        if [[ "$kind" == release && -z "$CANDIDATE_SOURCE" ]]; then
            if ! download_remote_candidate; then
                release_lock
                return 1
            fi
        elif [[ "$kind" == local && -z "$CANDIDATE_SOURCE" ]]; then
            CANDIDATE_SOURCE="$APP_SOURCE"
        fi
        if [[ "$FORCE_INSTALL" != 1 ]] && active_app_matches_candidate "$CANDIDATE_SOURCE"; then
            if ! repair_installed_provenance "$EXPECTED_REVISION" "$kind" "$pin"; then
                release_lock
                return 1
            fi
            APP_UPDATED=0
        elif ! install_candidate "$CANDIDATE_SOURCE" "$EXPECTED_REVISION" "$kind" "$pin"; then
            release_lock
            return 1
        fi
    fi
    attach_current "$APP_UPDATED" || rc=$?
    release_lock
    return "$rc"
}

discover_other_accounts() {
    local current_uid output line name uid home
    OTHER_ACCOUNTS=()
    current_uid="$(id -u)" || return 1
    output="$(dscl . -list /Users UniqueID)" || return 1
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        name="${line%%[[:space:]]*}"
        uid="${line##*[[:space:]]}"
        [[ -n "$name" && -n "$uid" && "$name" != "$uid" ]] || continue
        [[ "$uid" =~ ^[0-9]+$ ]] || continue
        (( 10#$uid >= 500 && 10#$uid < 65535 )) || continue
        [[ "$uid" != "$current_uid" ]] || continue
        case "$name" in
            _*|root|daemon|nobody) continue ;;
        esac
        [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || continue
        home="$(dscl . -read "/Users/$name" NFSHomeDirectory 2>/dev/null)" || continue
        home="${home#NFSHomeDirectory:}"
        home="${home#"${home%%[![:space:]]*}"}"
        [[ -n "$home" && "$home" == /* && "$home" != /var/empty ]] || continue
        [[ -d "$home" ]] || continue
        OTHER_ACCOUNTS+=("$name|$uid|$home")
    done <<< "$output"
}

prepare_attach_helper() {
    local helper="$1"
    /bin/mkdir -p "$helper/rift-app" || return 1
    /usr/bin/install -m 644 "$DOTFILES_DIR/rift-app/signing.env" "$helper/rift-app/signing.env" || return 1
    /bin/chmod 755 "$helper" "$helper/rift-app" || return 1
    /usr/bin/install -m 755 "$DOTFILES_DIR/rift-install.sh" "$helper/rift-install.sh"
}

attach_other_accounts() {
    local rc=0 account name home status
    if ! discover_other_accounts; then
        echo 'rift-install: could not discover local accounts with dscl' >&2
        return 1
    fi
    if [[ "${#OTHER_ACCOUNTS[@]}" == 0 ]]; then
        echo 'rift-install: no other local accounts found to attach'
        return 0
    fi
    helper_root="$(/usr/bin/mktemp -d /tmp/rift-install.XXXXXX)" || {
        helper_root=""
        return 1
    }
    if ! prepare_attach_helper "$helper_root"; then
        echo 'rift-install: could not prepare the per-account attach helper' >&2
        return 1
    fi
    for account in "${OTHER_ACCOUNTS[@]}"; do
        IFS='|' read -r name _ home <<< "$account"
        if ! command -v sudo >/dev/null 2>&1; then
            echo "rift-install: could not attach Rift for account $name: sudo is not available" >&2
            rc=1
            continue
        fi
        echo "Attaching Rift for account $name ($home) ..."
        if sudo -u "$name" -H /usr/bin/env \
            "HOME=$home" "USER=$name" "LOGNAME=$name" "TMPDIR=/tmp" \
            "RIFT_ATTACH_OFFLINE_OK=1" "RIFT_APPLICATIONS_DIR=$APPLICATIONS_DIR" \
            "$helper_root/rift-install.sh" --attach; then
            echo "Rift attached for account $name."
        else
            status=$?
            echo "rift-install: could not attach Rift for account $name (exit $status)" >&2
            rc=1
        fi
    done
    return "$rc"
}

run_all_accounts() {
    local rc=0
    if ! run_install; then
        echo 'rift-install: the current account install or attach failed' >&2
        rc=1
    fi
    if [[ "$DRY_RUN" == 1 ]]; then
        return "$rc"
    fi
    if ! valid_app_any_rev "$APP"; then
        echo "rift-install: no valid Rift Fork.app is installed at $APP; other accounts were not attached" >&2
        return 1
    fi
    if ! attach_other_accounts; then
        rc=1
    fi
    return "$rc"
}

rollback_failed() {
    local helper="$1" had_app="$2" message="$3" mode="rollback-restored"
    echo "$message" >&2
    if [[ "$had_app" == 1 ]]; then
        if ! in_shared "$helper" "$APP" "$BACKUP"; then
            echo 'rift-install: could not restore the app paths after a provenance failure' >&2
            mode="rollback"
        fi
    else
        if ! in_shared /bin/mv -- "$APP" "$BACKUP"; then
            echo 'rift-install: could not restore the backup path after a provenance failure' >&2
            mode="rollback"
        fi
    fi
    PROVENANCE_RECOVERY="$mode"
    if ! reconcile_provenance_state "$mode"; then
        echo 'rift-install: could not reconcile the previous provenance after a rollback failure' >&2
    fi
    PROVENANCE_RECOVERY=""
}

run_rollback() {
    local had_app=0 app_prov=0 backup_prov=0 had_marker=0 helper rc=0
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
    acquire_lock || return 1
    if ! valid_app_any_rev "$BACKUP"; then
        release_lock
        echo "rift-install: the backup at $BACKUP is not a valid Rift Fork.app" >&2
        return 1
    fi
    if [[ -e "$APP" || -L "$APP" ]]; then had_app=1; fi
    if [[ "$had_app" == 1 ]]; then
        snapshot_shared_file "$PROVENANCE" "$tmp/rb.app.prov" || {
            release_lock
            return 1
        }
        app_prov="$SNAPSHOT_PRESENT"
    fi
    snapshot_shared_file "$BACKUP_PROVENANCE" "$tmp/rb.backup.prov" || {
        release_lock
        return 1
    }
    backup_prov="$SNAPSHOT_PRESENT"
    PROVENANCE_RECOVERY="rollback"
    if [[ -e "$RESTART_MARKER" || -L "$RESTART_MARKER" ]]; then had_marker=1; fi
    if ! write_restart_marker; then
        release_lock
        echo 'rift-install: could not mark the Rift agent for restart' >&2
        return 1
    fi
    if [[ "$had_app" == 1 ]]; then
        if ! in_shared "$BACKUP/Contents/MacOS/rift-swap" "$APP" "$BACKUP"; then
            restore_restart_marker_state "$had_marker"
            release_lock
            echo 'rift-install: could not atomically exchange the installed app with the backup' >&2
            return 1
        fi
    else
        if ! in_shared /bin/mv -- "$BACKUP" "$APP"; then
            restore_restart_marker_state "$had_marker"
            release_lock
            echo 'rift-install: could not move the backup app into place' >&2
            return 1
        fi
    fi
    helper="$APP/Contents/MacOS/rift-swap"
    if [[ "$backup_prov" == 1 ]]; then
        if ! write_shared_file_atomic "$tmp/rb.backup.prov" "$PROVENANCE"; then
            rollback_failed "$helper" "$had_app" 'rift-install: could not record the restored app provenance'
            release_lock
            return 1
        fi
    else
        if ! in_shared /bin/rm -f -- "$PROVENANCE"; then
            rollback_failed "$helper" "$had_app" 'rift-install: could not clear the restored app provenance'
            release_lock
            return 1
        fi
    fi
    if [[ "$app_prov" == 1 ]]; then
        if ! write_shared_file_atomic "$tmp/rb.app.prov" "$BACKUP_PROVENANCE"; then
            rollback_failed "$helper" "$had_app" 'rift-install: could not record the replaced app provenance'
            release_lock
            return 1
        fi
    else
        if ! in_shared /bin/rm -f -- "$BACKUP_PROVENANCE"; then
            rollback_failed "$helper" "$had_app" 'rift-install: could not clear the replaced app provenance'
            release_lock
            return 1
        fi
    fi
    PROVENANCE_RECOVERY=""
    if ! valid_app_any_rev "$APP"; then
        release_lock
        echo "rift-install: the restored app at $APP failed verification" >&2
        return 1
    fi
    echo "Rolled back $APP to the previous valid app."
    attach_current 1 || rc=$?
    release_lock
    return "$rc"
}

show_status() {
    local app_bundle=none app_rev=none backup_rev=none program=none cli_target=none
    local provenance_source=none provenance_pin=none value
    if [[ -e "$APP" || -L "$APP" ]]; then
        value="$(bundle_id "$APP" 2>/dev/null || true)"
        [[ -n "$value" ]] && app_bundle="$value"
        value="$(bundle_revision "$APP" 2>/dev/null || true)"
        [[ -n "$value" ]] && app_rev="$value"
    fi
    if [[ -f "$PROVENANCE" && ! -L "$PROVENANCE" ]]; then
        value="$(sed -n 's/^SOURCE=//p' "$PROVENANCE" | head -n 1)"
        [[ -n "$value" ]] && provenance_source="$value"
        value="$(sed -n 's/^PIN_SHA256=//p' "$PROVENANCE" | head -n 1)"
        [[ -n "$value" ]] && provenance_pin="$value"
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
    printf 'Source: %s\n' "$provenance_source"
    printf 'Pin: %s\n' "$provenance_pin"
    printf 'Backup: %s\n' "$BACKUP"
    printf 'BackupRevision: %s\n' "$backup_rev"
    printf 'Agent: %s\n' "$AGENT"
    printf 'Program: %s\n' "$program"
    printf 'CLI: %s\n' "$cli_target"
}

cleanup() {
    local rc=$?
    trap - EXIT INT TERM
    recover_attach_on_exit || true
    reconcile_recovery_provenance || true
    if [[ -n "${stage_root:-}" ]]; then
        if [[ "${stage_old:-0}" == 1 ]]; then
            echo "rift-install: the previous app and staged files are preserved at $stage_root" >&2
        elif [[ -d "$APPLICATIONS_DIR" ]]; then
            in_shared /bin/rm -rf -- "$stage_root" 2>/dev/null || true
        fi
        stage_root=""
    fi
    if [[ -n "${helper_root:-}" ]]; then
        /bin/rm -rf -- "$helper_root" || true
        helper_root=""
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
        1:--all-accounts) mode=all-accounts ;;
        1:--rollback) mode=rollback ;;
        1:--status) mode=status ;;
        1:-h|1:--help)
            echo 'Usage: rift-install.sh [--update] [--attach] [--all-accounts] [--rollback] [--status]'
            return 0
            ;;
        *)
            echo 'Usage: rift-install.sh [--update] [--attach] [--all-accounts] [--rollback] [--status]' >&2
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
    validate_applications_dir || return 1
    if [[ "$mode" == status ]]; then
        show_status
        return 0
    fi
    tmp="$(mktemp -d)" || return 1
    case "$mode" in
        default|update) run_install ;;
        attach) attach_current 0 ;;
        all-accounts) run_all_accounts ;;
        rollback) run_rollback ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
