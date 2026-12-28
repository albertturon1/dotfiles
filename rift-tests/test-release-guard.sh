#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
real_git="$(command -v git)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT

pass() { printf 'PASS %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1" >&2; exit 1; }

export RIFT_HOOK_REAL_GIT="$real_git"
export RIFT_HOOK_PIN="$("$real_git" -C "$repo" ls-tree HEAD -- vendor/rift | awk '{print $3}')"
export RIFT_HOOK_TRACE="$fixture/trace"
tip="$("$real_git" -C "$repo" rev-parse HEAD)"
release_repo="$("$real_git" -C "$repo" config --blob HEAD:.gitmodules --get submodule.vendor/rift.url)"
release_base="${release_repo%.git}/releases/download/build-${RIFT_HOOK_PIN:0:12}"

mkdir -p "$fixture/bin"
cat > "$fixture/bin/git" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
if [[ "$1" == -C && "$2" == vendor/rift ]]; then
    if [[ "$3" == status ]]; then
        if [[ "$RIFT_HOOK_CASE" == dirty ]]; then echo ' M file'; fi
        exit 0
    fi
    if [[ "$3" == rev-parse ]]; then
        if [[ "$RIFT_HOOK_CASE" == unpinned ]]; then echo '1111111111111111111111111111111111111111'; else echo "$RIFT_HOOK_PIN"; fi
        exit 0
    fi
fi
if [[ "$1" == status ]]; then
    if [[ "$RIFT_HOOK_CASE" == installer-dirty ]]; then echo ' M rift-install.sh'; fi
    exit 0
fi
exec "$RIFT_HOOK_REAL_GIT" "$@"
SCRIPT
cat > "$fixture/bin/curl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
printf '%s\n' "${!#}" >> "$RIFT_HOOK_TRACE"
[[ "$RIFT_HOOK_CASE" != missing-release ]]
SCRIPT
chmod +x "$fixture/bin/git" "$fixture/bin/curl"
export PATH="$fixture/bin:$PATH"

for scenario in dirty unpinned installer-dirty missing-release release-ready; do
    : > "$RIFT_HOOK_TRACE"
    export RIFT_HOOK_CASE="$scenario"
    status=0
    (cd "$repo"; printf 'refs/heads/main %s refs/heads/main %s\n' "$tip" "$tip" | bash .githooks/pre-push) > "$fixture/output" 2>&1 || status=$?
    case "$scenario" in
        dirty|unpinned)
            [[ "$status" == 1 && ! -s "$RIFT_HOOK_TRACE" ]] || fail "$scenario: expected hook rejection without network access"
            grep -q 'does not include the local Rift work' "$fixture/output" || fail "$scenario: missing local Rift work guard message"
            ;;
        installer-dirty)
            [[ "$status" == 1 && ! -s "$RIFT_HOOK_TRACE" ]] || fail "$scenario: expected hook rejection without network access"
            grep -q 'commit the current Rift installer' "$fixture/output" || fail "$scenario: missing installer dirty guard message"
            ;;
        missing-release)
            [[ "$status" == 1 ]] || fail "$scenario: expected hook rejection"
            grep -q 'could not reach' "$fixture/output" || fail "$scenario: missing release reachability message"
            ;;
        release-ready)
            [[ "$status" == 0 ]] || fail "$scenario: expected hook success"
            [[ "$(wc -l < "$RIFT_HOOK_TRACE" | tr -d ' ')" == 2 ]] || fail "$scenario: expected two release asset checks"
            grep -Fxq "${release_base}/rift-fork-macos-arm64.tar.gz" "$RIFT_HOOK_TRACE" ||
                fail "$scenario: archive URL does not use the vendor/rift repository URL"
            grep -Fxq "${release_base}/rift-fork-macos-arm64.tar.gz.sha256" "$RIFT_HOOK_TRACE" ||
                fail "$scenario: checksum URL does not use the vendor/rift repository URL"
            ;;
    esac
    pass "$scenario guard scenario"
done

# Fixture repository that exercises the hook's test invocation after a release URL is resolved.
hook_repo="$fixture/hook-repo"
hook_bin="$fixture/hook-bin"
mkdir -p "$hook_repo" "$hook_bin"
"$real_git" -C "$hook_repo" init -q
"$real_git" -C "$hook_repo" symbolic-ref HEAD refs/heads/main
"$real_git" -C "$hook_repo" config user.email test@example.test
"$real_git" -C "$hook_repo" config user.name 'Hook Test'
printf 'base\n' > "$hook_repo/base.txt"
"$real_git" -C "$hook_repo" add base.txt
"$real_git" -C "$hook_repo" -c commit.gpgsign=false commit -q -m base
mkdir -p "$hook_repo/.githooks" "$hook_repo/rift-tests"
cp "$repo/.githooks/pre-push" "$hook_repo/.githooks/pre-push"
chmod +x "$hook_repo/.githooks/pre-push"
cat > "$hook_repo/.githooks/check-local" <<'SCRIPT'
#!/bin/bash
printf 'check-local\n' >> "${RIFT_HOOK_TEST_LOG:?}"
SCRIPT
chmod 644 "$hook_repo/.githooks/check-local"
cat > "$hook_repo/rift-tests/test-install.sh" <<'SCRIPT'
#!/bin/bash
printf 'test-install\n' >> "${RIFT_HOOK_TEST_LOG:?}"
if [[ "${RIFT_HOOK_FAIL_TEST:-}" == install ]]; then
    echo 'fake install test failed' >&2
    exit 1
fi
SCRIPT
chmod 644 "$hook_repo/rift-tests/test-install.sh"
cat > "$hook_repo/rift-tests/test-release-guard.sh" <<'SCRIPT'
#!/bin/bash
printf 'test-release-guard\n' >> "${RIFT_HOOK_TEST_LOG:?}"
SCRIPT
chmod 644 "$hook_repo/rift-tests/test-release-guard.sh"
cat > "$hook_repo/.gitmodules" <<'GITMOD'
[submodule "vendor/rift"]
	path = vendor/rift
	url = https://example.test/owner/rift.git
GITMOD
"$real_git" -C "$hook_repo" update-index --add --cacheinfo 160000,2222222222222222222222222222222222222222,vendor/rift
"$real_git" -C "$hook_repo" add .gitmodules .githooks rift-tests
"$real_git" -C "$hook_repo" -c commit.gpgsign=false commit -q -m rift
hook_parent="$("$real_git" -C "$hook_repo" rev-parse HEAD^)"
hook_tip="$("$real_git" -C "$hook_repo" rev-parse HEAD)"
cat > "$hook_bin/curl" <<'SCRIPT'
#!/bin/bash
printf 'curl %s\n' "${!#}" >> "${RIFT_HOOK_TEST_LOG:-/dev/null}"
exit 0
SCRIPT
chmod +x "$hook_bin/curl"
git_dir="$(dirname "$real_git")"
hook_path="$hook_bin:$git_dir:/usr/bin:/bin:/usr/sbin:/sbin"

hook_log="$fixture/hook-tests.log"
: > "$hook_log"
status=0
(
    cd "$hook_repo"
    unset RIFT_HOOK_REAL_GIT RIFT_HOOK_PIN RIFT_HOOK_TRACE RIFT_HOOK_CASE RIFT_HOOK_FAIL_TEST
    printf 'refs/heads/main %s refs/heads/main %s\n' "$hook_tip" "$hook_parent" |
        env PATH="$hook_path" RIFT_HOOK_TEST_LOG="$hook_log" bash .githooks/pre-push
) > "$fixture/hook-output" 2>&1 || status=$?
if [[ "$status" != 0 ]]; then
    cat "$fixture/hook-output" >&2
    fail 'pre-push hook failed after resolving the release URL'
fi
grep -Fxq 'check-local' "$hook_log" || { cat "$hook_log" >&2; fail 'pre-push did not run check-local'; }
grep -Fxq 'test-install' "$hook_log" || { cat "$hook_log" >&2; fail 'pre-push did not run test-install.sh after resolving the release URL'; }
grep -Fxq 'test-release-guard' "$hook_log" || { cat "$hook_log" >&2; fail 'pre-push did not run test-release-guard.sh after resolving the release URL'; }
pass 'pre-push keeps the local repo path after resolving the release URL and invokes both tests via bash'

hook_fail_log="$fixture/hook-fail.log"
: > "$hook_fail_log"
status=0
(
    cd "$hook_repo"
    unset RIFT_HOOK_REAL_GIT RIFT_HOOK_PIN RIFT_HOOK_TRACE RIFT_HOOK_CASE
    printf 'refs/heads/main %s refs/heads/main %s\n' "$hook_tip" "$hook_parent" |
        env PATH="$hook_path" RIFT_HOOK_TEST_LOG="$hook_fail_log" RIFT_HOOK_FAIL_TEST=install bash .githooks/pre-push
) > "$fixture/hook-fail-output" 2>&1 || status=$?
[[ "$status" != 0 ]] || fail 'pre-push ignored a failing install test'
grep -Fxq 'test-install' "$hook_fail_log" || fail 'pre-push did not invoke the failing install test'
if grep -Fxq 'test-release-guard' "$hook_fail_log"; then
    fail 'pre-push continued to test-release-guard after test-install failed'
fi
pass 'pre-push blocks pushes when an installer test fails'

hook_skip_log="$fixture/hook-skip.log"
: > "$hook_skip_log"
status=0
(
    cd "$hook_repo"
    unset RIFT_HOOK_PIN RIFT_HOOK_TRACE RIFT_HOOK_CASE RIFT_HOOK_FAIL_TEST
    printf 'refs/heads/main %s refs/heads/main %s\n' "$hook_tip" "$hook_parent" |
        env PATH="$hook_path" RIFT_HOOK_REAL_GIT="$real_git" RIFT_HOOK_TEST_LOG="$hook_skip_log" bash .githooks/pre-push
) > "$fixture/hook-skip-output" 2>&1 || status=$?
if [[ "$status" != 0 ]]; then
    cat "$fixture/hook-skip-output" >&2
    fail 'pre-push hook test mode failed'
fi
if grep -Eq '^(test-install|test-release-guard)$' "$hook_skip_log"; then
    cat "$hook_skip_log" >&2
    fail 'pre-push ran tests recursively in hook test mode'
fi
pass 'pre-push skips recursive test execution in hook test mode'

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
