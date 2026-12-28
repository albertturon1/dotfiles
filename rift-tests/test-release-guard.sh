#!/bin/bash
set -euo pipefail

for local_env_variable in $(git rev-parse --local-env-vars); do
    unset "$local_env_variable"
done

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
real_git="$(command -v git)"
fixture="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf -- "$fixture"' EXIT

pass() { printf 'PASS %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; exit 1; }

command_bin="$fixture/bin"
hook_repo="$fixture/hook-repo"
curl_log="$fixture/curl.log"
test_log="$fixture/test.log"
hook_output="$fixture/hook-output"
good_archive="$fixture/good-release.tar.gz"
tampered_archive="$fixture/tampered-release.tar.gz"
printf 'release payload one\n' > "$good_archive"
printf 'release payload tampered\n' > "$tampered_archive"
good_sha="$(shasum -a 256 "$good_archive" | awk '{print $1}')"
tampered_sha="$(shasum -a 256 "$tampered_archive" | awk '{print $1}')"
[[ "$good_sha" != "$tampered_sha" ]] || fail 'fixture archives have identical digests'

mkdir -p "$command_bin"
cat > "$command_bin/curl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
output=""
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
    esac
    url="$arg"
    index=$((index + 1))
done
printf '%s\n' "$url" >> "${RIFT_HOOK_CURL_LOG:?}"
case "${RIFT_HOOK_CURL_MODE:-ok}" in
    missing-asset) exit 22 ;;
    unreachable) exit 6 ;;
esac
[[ -n "$output" ]] || { echo 'curl stub: missing output file' >&2; exit 2; }
cp "${RIFT_HOOK_SERVE_ARCHIVE:?}" "$output"
SCRIPT
chmod +x "$command_bin/curl"

"$real_git" -C "$fixture" init -q "$hook_repo"
"$real_git" -C "$hook_repo" symbolic-ref HEAD refs/heads/main
"$real_git" -C "$hook_repo" config user.email test@example.test
"$real_git" -C "$hook_repo" config user.name 'Hook Test'
"$real_git" -C "$hook_repo" config protocol.file.allow always
printf 'root\n' > "$hook_repo/root.txt"
"$real_git" -C "$hook_repo" add root.txt
"$real_git" -C "$hook_repo" -c commit.gpgsign=false commit -q -m root
root_oid="$("$real_git" -C "$hook_repo" rev-parse HEAD)"

mkdir -p "$hook_repo/vendor/rift"
"$real_git" -C "$hook_repo/vendor/rift" init -q
"$real_git" -C "$hook_repo/vendor/rift" symbolic-ref HEAD refs/heads/main
"$real_git" -C "$hook_repo/vendor/rift" config user.email test@example.test
"$real_git" -C "$hook_repo/vendor/rift" config user.name 'Rift Test'
printf 'submodule payload\n' > "$hook_repo/vendor/rift/file"
"$real_git" -C "$hook_repo/vendor/rift" add file
"$real_git" -C "$hook_repo/vendor/rift" -c commit.gpgsign=false commit -q -m submodule
submodule_revision="$("$real_git" -C "$hook_repo/vendor/rift" rev-parse HEAD)"
build_name="build-${submodule_revision:0:12}"
release_base="https://example.test/owner/rift/releases/download/$build_name"
archive_url="$release_base/rift-fork-macos-arm64.tar.gz"

mkdir -p "$hook_repo/.githooks" "$hook_repo/rift-tests"
cp "$repo/.githooks/pre-push" "$hook_repo/.githooks/pre-push"
chmod 755 "$hook_repo/.githooks/pre-push"
cat > "$hook_repo/.githooks/check-local" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
printf 'check-local\n' >> "${RIFT_HOOK_TEST_LOG:?}"
SCRIPT
chmod 644 "$hook_repo/.githooks/check-local"
cat > "$hook_repo/rift-tests/test-install.sh" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
printf 'test-install\n' >> "${RIFT_HOOK_TEST_LOG:?}"
if [[ -n "${GIT_DIR:-}${GIT_WORK_TREE:-}${GIT_INDEX_FILE:-}" ]]; then
    echo 'test-install stub: leaked Git repository environment' >&2
    exit 1
fi
if [[ -n "${RIFT_HOOK_CHILD_DIR:-}" ]]; then
    child="$RIFT_HOOK_CHILD_DIR/test-install-fixture"
    /bin/rm -rf -- "$child"
    mkdir -p "$child"
    git -C "$child" init -q
    git -C "$child" config user.email child@example.test
    git -C "$child" config user.name 'Child Test'
    printf 'child fixture\n' > "$child/file"
    git -C "$child" add file
    git -C "$child" -c commit.gpgsign=false commit -q -m fixture
    [[ "$(git -C "$child" rev-parse --show-toplevel)" == "$child" ]] || exit 1
    printf 'test-install-fixture\n' >> "$RIFT_HOOK_TEST_LOG"
fi
if [[ "${RIFT_HOOK_FAIL_TEST:-}" == install ]]; then
    echo 'fake install test failed' >&2
    exit 1
fi
SCRIPT
chmod 644 "$hook_repo/rift-tests/test-install.sh"
cat > "$hook_repo/rift-tests/test-release-guard.sh" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
printf 'test-release-guard\n' >> "${RIFT_HOOK_TEST_LOG:?}"
if [[ -n "${GIT_DIR:-}${GIT_WORK_TREE:-}${GIT_INDEX_FILE:-}" ]]; then
    echo 'test-release-guard stub: leaked Git repository environment' >&2
    exit 1
fi
SCRIPT
chmod 644 "$hook_repo/rift-tests/test-release-guard.sh"
printf '#!/bin/bash\nexit 0\n' > "$hook_repo/rift-install.sh"
chmod 755 "$hook_repo/rift-install.sh"
cat > "$hook_repo/.gitmodules" <<'GITMOD'
[submodule "vendor/rift"]
	path = vendor/rift
	url = https://example.test/owner/rift.git
GITMOD
"$real_git" -C "$hook_repo" update-index --add --cacheinfo "160000,$submodule_revision,vendor/rift"
"$real_git" -C "$hook_repo" add .gitmodules .githooks rift-tests rift-install.sh
"$real_git" -C "$hook_repo" -c commit.gpgsign=false commit -q -m base
base_oid="$("$real_git" -C "$hook_repo" rev-parse HEAD)"

git_dir="$(dirname "$real_git")"
hook_path="$command_bin:$git_dir:/usr/bin:/bin:/usr/sbin:/sbin"
serve_archive="$good_archive"
curl_mode="ok"
hook_fail_test=""
hook_status=0

reset_hook_repo() {
    local target="$1"
    "$real_git" -C "$hook_repo" reset -q --hard "$target"
    "$real_git" -C "$hook_repo/vendor/rift" reset -q --hard "$submodule_revision"
    rm -f -- "$hook_repo/vendor/rift/dirty-untracked"
}

invoke_hook() {
    local local_oid="$1" remote_oid="$2" skip_tests="$3"
    local status=0
    (
        cd "$hook_repo"
        unset RIFT_HOOK_REAL_GIT
        if [[ "$skip_tests" == 1 ]]; then
            export RIFT_HOOK_REAL_GIT="$real_git"
        fi
        printf 'refs/heads/main %s refs/heads/main %s\n' "$local_oid" "$remote_oid" |
            env PATH="$hook_path" \
                RIFT_HOOK_CURL_LOG="$curl_log" \
                RIFT_HOOK_SERVE_ARCHIVE="$serve_archive" \
                RIFT_HOOK_CURL_MODE="$curl_mode" \
                RIFT_HOOK_TEST_LOG="$test_log" \
                RIFT_HOOK_CHILD_DIR="$fixture/children" \
                RIFT_HOOK_FAIL_TEST="$hook_fail_test" \
                bash .githooks/pre-push
    ) > "$hook_output" 2>&1 || status=$?
    hook_status="$status"
}

assert_no_install_tests() {
    local description="$1"
    if grep -Eq '^(test-install|test-install-fixture|test-release-guard)$' "$test_log" 2>/dev/null; then
        cat "$test_log" >&2
        fail "$description ran the installer or release-guard tests"
    fi
}

expect_blocked_without_network() {
    local description="$1" pattern="$2"
    [[ "$hook_status" == 1 ]] || {
        cat "$hook_output" >&2
        fail "$description: expected hook rejection with status 1, got $hook_status"
    }
    [[ ! -s "$curl_log" ]] || {
        cat "$curl_log" >&2
        fail "$description: blocked push still contacted the release URL"
    }
    assert_no_install_tests "$description"
    grep -q "$pattern" "$hook_output" || {
        cat "$hook_output" >&2
        fail "$description: missing expected diagnostic"
    }
    pass "$description"
}

# Missing pin blocks before any download or tests.
reset_hook_repo "$base_oid"
: > "$curl_log"
: > "$test_log"
invoke_hook "$base_oid" "$root_oid" 1
expect_blocked_without_network 'pre-push blocks main without rift-release.pin' 'no rift-release.pin'

commit_pin_commit() {
    "$real_git" -C "$hook_repo" add rift-release.pin
    "$real_git" -C "$hook_repo" -c commit.gpgsign=false commit -q -m scenario
    "$real_git" -C "$hook_repo" rev-parse HEAD
}

write_invalid_pin() {
    local name="$1"
    case "$name" in
        empty)
            : > "$hook_repo/rift-release.pin"
            ;;
        missing-sha)
            printf 'REVISION=%s\n' "$submodule_revision" > "$hook_repo/rift-release.pin"
            ;;
        missing-revision)
            printf 'SHA256=%s\n' "$good_sha" > "$hook_repo/rift-release.pin"
            ;;
        bad-revision-format)
            printf 'REVISION=not-a-revision\nSHA256=%s\n' "$good_sha" > "$hook_repo/rift-release.pin"
            ;;
        bad-sha-format)
            printf 'REVISION=%s\nSHA256=not-a-checksum\n' "$submodule_revision" > "$hook_repo/rift-release.pin"
            ;;
        short-sha)
            printf 'REVISION=%s\nSHA256=%s\n' "$submodule_revision" "${good_sha%?}" > "$hook_repo/rift-release.pin"
            ;;
        duplicate-revision-empty)
            printf 'REVISION=\nREVISION=%s\nSHA256=%s\n' "$submodule_revision" "$good_sha" > "$hook_repo/rift-release.pin"
            ;;
        duplicate-revision)
            printf 'REVISION=%s\nREVISION=%s\nSHA256=%s\n' "$submodule_revision" "$submodule_revision" "$good_sha" > "$hook_repo/rift-release.pin"
            ;;
        duplicate-sha256-empty)
            printf 'REVISION=%s\nSHA256=\nSHA256=%s\n' "$submodule_revision" "$good_sha" > "$hook_repo/rift-release.pin"
            ;;
        duplicate-sha256)
            printf 'REVISION=%s\nSHA256=%s\nSHA256=%s\n' "$submodule_revision" "$good_sha" "$good_sha" > "$hook_repo/rift-release.pin"
            ;;
        extra-line)
            printf 'REVISION=%s\nSHA256=%s\nEXTRA=1\n' "$submodule_revision" "$good_sha" > "$hook_repo/rift-release.pin"
            ;;
        *)
            fail "unknown invalid pin fixture $name"
            ;;
    esac
}

for pin_case in empty missing-sha missing-revision bad-revision-format bad-sha-format \
    short-sha duplicate-revision-empty duplicate-revision duplicate-sha256-empty \
    duplicate-sha256 extra-line; do
    reset_hook_repo "$base_oid"
    write_invalid_pin "$pin_case"
    scenario_tip="$(commit_pin_commit)"
    : > "$curl_log"
    : > "$test_log"
    invoke_hook "$scenario_tip" "$base_oid" 1
    expect_blocked_without_network "pre-push rejects malformed pin $pin_case" 'rift-release.pin'
done

# Valid pin format whose revision does not match the outgoing gitlink blocks without download.
reset_hook_repo "$base_oid"
printf 'REVISION=%s\nSHA256=%s\n' 1111111111111111111111111111111111111111 "$good_sha" > "$hook_repo/rift-release.pin"
wrong_revision_tip="$(commit_pin_commit)"
: > "$curl_log"
: > "$test_log"
invoke_hook "$wrong_revision_tip" "$base_oid" 1
expect_blocked_without_network 'pre-push blocks a pin revision that differs from the gitlink' 'does not match the vendor/rift commit'

# Wrong digest in the pin: download actual archive, compare bytes, block.
reset_hook_repo "$base_oid"
printf 'REVISION=%s\nSHA256=%064d\n' "$submodule_revision" 0 > "$hook_repo/rift-release.pin"
wrong_digest_tip="$(commit_pin_commit)"
: > "$curl_log"
: > "$test_log"
invoke_hook "$wrong_digest_tip" "$base_oid" 1
[[ "$hook_status" == 1 ]] || { cat "$hook_output" >&2; fail 'pre-push accepted a wrong pin digest'; }
[[ "$(wc -l < "$curl_log" | tr -d ' ')" == 1 ]] || { cat "$curl_log" >&2; fail 'pre-push did not download the archive to verify the pin digest'; }
assert_no_install_tests 'pre-push wrong pin digest'
grep -q 'does not match the SHA256 in rift-release.pin' "$hook_output" || { cat "$hook_output" >&2; fail 'pre-push did not explain the digest mismatch'; }
pass 'pre-push rejects a pin whose SHA256 does not match the downloaded archive'

# Valid pin digest but tampered archive bytes: proves the hook hashes downloaded bytes.
reset_hook_repo "$base_oid"
printf 'REVISION=%s\nSHA256=%s\n' "$submodule_revision" "$good_sha" > "$hook_repo/rift-release.pin"
good_tip="$(commit_pin_commit)"
serve_archive="$tampered_archive"
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 1
[[ "$hook_status" == 1 ]] || { cat "$hook_output" >&2; fail 'pre-push accepted a tampered downloaded archive'; }
[[ "$(wc -l < "$curl_log" | tr -d ' ')" == 1 ]] || fail 'pre-push did not download the archive for tampered-archive check';
grep -q 'does not match the SHA256 in rift-release.pin' "$hook_output" || { cat "$hook_output" >&2; fail 'pre-push did not reject tampered archive bytes'; }
serve_archive="$good_archive"
pass 'pre-push verifies the downloaded archive bytes against the pin digest'

# Missing or unreachable asset blocks after attempting the real asset URL.
curl_mode="missing-asset"
reset_hook_repo "$good_tip"
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 1
curl_mode="ok"
[[ "$hook_status" == 1 ]] || { cat "$hook_output" >&2; fail 'pre-push accepted an unreachable release asset'; }
[[ "$(wc -l < "$curl_log" | tr -d ' ')" == 1 ]] || { cat "$curl_log" >&2; fail 'pre-push did not request the release archive'; }
grep -Fxq "$archive_url" "$curl_log" || { cat "$curl_log" >&2; fail 'pre-push requested an unexpected release URL'; }
grep -q 'could not reach' "$hook_output" || { cat "$hook_output" >&2; fail 'pre-push missing unreachable-asset diagnostic'; }
assert_no_install_tests 'pre-push failed release download'
pass 'pre-push blocks when the release archive cannot be downloaded'

# Existing local-work and installer dirty guards remain ahead of network access.
reset_hook_repo "$good_tip"
printf 'dirty\n' >> "$hook_repo/vendor/rift/file"
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 1
expect_blocked_without_network 'pre-push blocks uncommitted vendor/rift work' 'does not include the local Rift work'
reset_hook_repo "$good_tip"

printf 'unpinned\n' >> "$hook_repo/vendor/rift/file"
"$real_git" -C "$hook_repo/vendor/rift" add file
"$real_git" -C "$hook_repo/vendor/rift" -c commit.gpgsign=false commit -q -m unpinned
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 1
expect_blocked_without_network 'pre-push blocks a vendor/rift commit not pinned in main' 'does not include the local Rift work'
reset_hook_repo "$good_tip"

printf 'dirty installer\n' >> "$hook_repo/rift-install.sh"
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 1
expect_blocked_without_network 'pre-push blocks uncommitted installer changes' 'commit the current Rift installer'
reset_hook_repo "$good_tip"

# Valid pin, matching downloaded archive, and both child test scripts run through bash.
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 1
if [[ "$hook_status" != 0 ]]; then
    cat "$hook_output" >&2
    fail 'pre-push rejected a valid pin and matching release archive in hook test mode'
fi
assert_no_install_tests 'pre-push test mode'
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 0
if [[ "$hook_status" != 0 ]]; then
    cat "$hook_output" >&2
    fail 'pre-push rejected a valid pin and matching release archive'
fi
[[ "$(wc -l < "$curl_log" | tr -d ' ')" == 1 ]] || { cat "$curl_log" >&2; fail 'pre-push did not download one archive for a valid push'; }
grep -Fxq "$archive_url" "$curl_log" || { cat "$curl_log" >&2; fail 'pre-push used an unexpected release URL'; }
for marker in check-local test-install test-install-fixture test-release-guard; do
    grep -Fxq "$marker" "$test_log" || { cat "$test_log" >&2; fail "pre-push did not run $marker"; }
done
pass 'pre-push accepts a valid pin and matching archive and runs both tests via bash'

# A failing installer test still blocks the push and stops before the next test.
hook_fail_test="install"
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 0
hook_fail_test=""
[[ "$hook_status" != 0 ]] || fail 'pre-push ignored a failing install test'
grep -Fxq 'test-install' "$test_log" || fail 'pre-push did not run the failing install test'
if grep -Fxq 'test-release-guard' "$test_log"; then
    fail 'pre-push continued to test-release-guard after test-install failed'
fi
pass 'pre-push blocks pushes when an installer test fails'

# The hook validates the outgoing tip's pin and gitlink, not the checkout's files.
reset_hook_repo "$base_oid"
printf 'not a valid pin\n' > "$hook_repo/rift-release.pin"
: > "$curl_log"
: > "$test_log"
invoke_hook "$good_tip" "$base_oid" 1
if [[ "$hook_status" != 0 ]]; then
    cat "$hook_output" >&2
    fail 'pre-push read the worktree pin instead of the outgoing commit pin'
fi
[[ "$(wc -l < "$curl_log" | tr -d ' ')" == 1 ]] || fail 'pre-push did not use the outgoing commit pin for the non-HEAD tip';
grep -Fxq "$archive_url" "$curl_log" || fail 'pre-push resolved the wrong release URL for a non-HEAD tip';
pass 'pre-push reads the release pin from the outgoing commit rather than the worktree'
rm -f -- "$hook_repo/rift-release.pin"
reset_hook_repo "$good_tip"

# Hostile Git repository environment must not redirect hook or test fixture writes.
sacrifice="$fixture/sacrifice"
"$real_git" -C "$fixture" init -q "$sacrifice"
"$real_git" -C "$sacrifice" symbolic-ref HEAD refs/heads/main
"$real_git" -C "$sacrifice" config user.email test@example.test
"$real_git" -C "$sacrifice" config user.name 'Sacrifice'
printf 'sentinel\n' > "$sacrifice/sentinel.txt"
"$real_git" -C "$sacrifice" add sentinel.txt
"$real_git" -C "$sacrifice" -c commit.gpgsign=false commit -q -m sentinel

dir_digest() {
    local dir="$1"
    (
        cd "$dir"
        find . -type f -print | LC_ALL=C sort | while IFS= read -r file; do
            printf '%s ' "$file"
            shasum -a 256 "$file" | awk '{print $1}'
        done
    ) | shasum -a 256 | awk '{print $1}'
}

real_repo_snapshot() {
    (
        cd "$repo"
        git rev-parse HEAD
        git symbolic-ref HEAD
        git ls-files -s
        git for-each-ref
    ) | shasum -a 256 | awk '{print $1}'
}

reset_hook_repo "$good_tip"
sacrifice_before="$(dir_digest "$sacrifice")"
real_repo_before="$(real_repo_snapshot)"
: > "$curl_log"
: > "$test_log"
status=0
(
    cd "$hook_repo"
    unset RIFT_HOOK_REAL_GIT
    printf 'refs/heads/main %s refs/heads/main %s\n' "$good_tip" "$base_oid" |
        env PATH="$hook_path" \
            GIT_DIR="$sacrifice/.git" \
            GIT_WORK_TREE="$sacrifice" \
            GIT_INDEX_FILE="$sacrifice/.git/index" \
            RIFT_HOOK_CURL_LOG="$curl_log" \
            RIFT_HOOK_SERVE_ARCHIVE="$good_archive" \
            RIFT_HOOK_CURL_MODE=ok \
            RIFT_HOOK_TEST_LOG="$test_log" \
            RIFT_HOOK_CHILD_DIR="$fixture/children" \
            bash .githooks/pre-push
) > "$fixture/env-output" 2>&1 || status=$?
if [[ "$status" != 0 ]]; then
    cat "$fixture/env-output" >&2
    fail 'pre-push failed when invoked with hostile Git repository environment'
fi
for marker in check-local test-install test-install-fixture test-release-guard; do
    grep -Fxq "$marker" "$test_log" || { cat "$test_log" >&2; fail "pre-push env test missing $marker"; }
done
[[ "$(dir_digest "$sacrifice")" == "$sacrifice_before" ]] || fail 'pre-push or test scripts wrote to the sacrificial repository';
[[ "$(real_repo_snapshot)" == "$real_repo_before" ]] || fail 'pre-push or test scripts changed the real repository';
pass 'pre-push clears hostile Git repository environment for itself and child tests'

# test-release-guard.sh itself clears hostile Git repository environment on direct runs.
if [[ "${RIFT_GUARD_ENV_SELF_TEST:-}" != 1 ]]; then
    sacrifice_before="$(dir_digest "$sacrifice")"
    status=0
    (
        env GIT_DIR="$sacrifice/.git" \
            GIT_WORK_TREE="$sacrifice" \
            GIT_INDEX_FILE="$sacrifice/.git/index" \
            RIFT_GUARD_ENV_SELF_TEST=1 \
            bash "$repo/rift-tests/test-release-guard.sh"
    ) > "$fixture/self-test-output" 2>&1 || status=$?
    if [[ "$status" != 0 ]]; then
        cat "$fixture/self-test-output" >&2
        fail 'test-release-guard.sh failed when started with hostile Git repository environment'
    fi
    [[ "$(dir_digest "$sacrifice")" == "$sacrifice_before" ]] || fail 'test-release-guard.sh wrote to the sacrificial repository';
    pass 'test-release-guard.sh clears hostile Git repository environment on direct runs'
fi

# check-local must reject scripts that are invoked directly without an executable bit.
check_repo="$fixture/check-repo"
mkdir -p "$check_repo/.githooks" "$check_repo/rift-tests" "$check_repo/home/.zsh" \
    "$check_repo/home/.agents/skills/demo"
cp "$repo/.githooks/check-local" "$check_repo/.githooks/check-local"
chmod 755 "$check_repo/.githooks/check-local"
for script in install.sh rift-install.sh rift-dev.sh; do
    printf '#!/bin/bash\ntrue\n' > "$check_repo/$script"
    chmod 755 "$check_repo/$script"
done
printf '#!/bin/bash\ntrue\n' > "$check_repo/rift-tests/test-install.sh"
chmod 644 "$check_repo/rift-tests/test-install.sh"
printf '#!/bin/bash\ntrue\n' > "$check_repo/rift-tests/test-release-guard.sh"
chmod 755 "$check_repo/rift-tests/test-release-guard.sh"
cat > "$check_repo/home/.agents/skills/demo/SKILL.md" <<'SKILL'
---
name: demo
description: Demo skill for check-local test.
---
body
SKILL
status=0
bash "$check_repo/.githooks/check-local" > "$fixture/check-local-bad.out" 2>&1 || status=$?
[[ "$status" != 0 ]] || fail 'check-local accepted a non-executable directly-invoked script'
grep -q 'not executable' "$fixture/check-local-bad.out" || fail 'check-local did not explain the executable mode failure'
grep -q 'rift-tests/test-install.sh' "$fixture/check-local-bad.out" || fail 'check-local did not name the non-executable script'
pass 'check-local rejects a non-executable directly-invoked script'
chmod 755 "$check_repo/rift-tests/test-install.sh"
bash "$check_repo/.githooks/check-local" >/dev/null || fail 'check-local rejected executable scripts'
pass 'check-local accepts executable scripts'
