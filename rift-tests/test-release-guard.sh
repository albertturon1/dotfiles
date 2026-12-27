#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
real_git=$(command -v git)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export RIFT_HOOK_REAL_GIT="$real_git"
export RIFT_HOOK_PIN=$("$real_git" -C "$repo" ls-tree HEAD -- vendor/rift | awk '{print $3}')
export RIFT_HOOK_TRACE="$fixture/trace"
tip=$("$real_git" -C "$repo" rev-parse HEAD)
cat > "$fixture/git" <<'SCRIPT'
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
cat > "$fixture/curl" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
printf '%s\n' "${!#}" >> "$RIFT_HOOK_TRACE"
[[ "$RIFT_HOOK_CASE" != missing-release ]]
SCRIPT
chmod +x "$fixture/git" "$fixture/curl"
export PATH="$fixture:$PATH"
for scenario in dirty unpinned installer-dirty missing-release release-ready; do
    : > "$RIFT_HOOK_TRACE"
    export RIFT_HOOK_CASE="$scenario"
    status=0
    (cd "$repo"; printf 'refs/heads/main %s refs/heads/main %s\n' "$tip" "$tip" | bash .githooks/pre-push) > "$fixture/output" 2>&1 || status=$?
    case "$scenario" in
        dirty|unpinned) [[ "$status" == 1 && ! -s "$RIFT_HOOK_TRACE" ]]; rg -q 'does not include the local Rift work' "$fixture/output" ;;
        installer-dirty) [[ "$status" == 1 && ! -s "$RIFT_HOOK_TRACE" ]]; rg -q 'commit the current Rift installer' "$fixture/output" ;;
        missing-release) [[ "$status" == 1 ]]; rg -q 'could not reach' "$fixture/output" ;;
        release-ready) [[ "$status" == 0 && "$(wc -l < "$RIFT_HOOK_TRACE" | tr -d ' ')" == 2 ]] ;;
    esac
    printf 'PASS %s\n' "$scenario"
    cat "$fixture/output"
done
