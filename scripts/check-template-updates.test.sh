#!/usr/bin/env bash
# Fixture tests for the parsing and variant logic in check-template-updates.sh (no network).
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR
# shellcheck source=check-template-updates.sh
source "$SCRIPT_DIR/check-template-updates.sh"

failures=0

check() {
    local name=$1 expected=$2 actual=$3
    if [[ $actual != "$expected" ]]; then
        echo "FAIL $name: expected [$expected], got [$actual]" >&2
        failures=$((failures + 1))
    else
        echo "PASS $name"
    fi
}

tag_parts() {
    split_tag "$1" || return 1
    printf '%s|%s|%s|%s\n' "$TAG_VERSION" "$TAG_MAJOR" "$TAG_VARIANT" "$TAG_SORT_KEY"
}

compare_case() {
    local name=$1 pinned=$2 expected=$3
    shift 3
    local file actual
    file=$(mktemp)
    printf '%s\n' "$@" > "$file"
    actual=$(compare_tags "$pinned" "$file")
    rm -f "$file"
    check "$name" "$expected" "$actual"
}

check_ref() {
    local name=$1 ref=$2 expected=$3
    parse_image_ref "$ref"
    check "$name" "$expected" "$IMG_NAME|$IMG_TAG|$IMG_DIGEST|$REG_HOST|$REG_PATH"
}

check_ref "docker hub official image" "postgres:16.15-alpine" \
    "postgres|16.15-alpine||registry-1.docker.io|library/postgres"
check_ref "docker hub namespaced image" "getmeili/meilisearch:v1.54.0" \
    "getmeili/meilisearch|v1.54.0||registry-1.docker.io|getmeili/meilisearch"
check_ref "explicit docker.io image" "docker.io/library/redis:8.8.3-alpine" \
    "docker.io/library/redis|8.8.3-alpine||registry-1.docker.io|library/redis"
check_ref "ghcr image" "ghcr.io/dgtlmoon/changedetection.io:0.60.8" \
    "ghcr.io/dgtlmoon/changedetection.io|0.60.8||ghcr.io|dgtlmoon/changedetection.io"
check_ref "codeberg image" "codeberg.org/forgejo/forgejo:16.0.5" \
    "codeberg.org/forgejo/forgejo|16.0.5||codeberg.org|forgejo/forgejo"
check_ref "librechat registry image" "registry.librechat.ai/librechat-ai/librechat:v0.8.8" \
    "registry.librechat.ai/librechat-ai/librechat|v0.8.8||registry.librechat.ai|librechat-ai/librechat"
check_ref "digest-only image" "excalidraw/excalidraw@sha256:f7ee194addd607bf831d2af0f0a34463dd4225e426cf35199ef0b12a803398e9" \
    "excalidraw/excalidraw||sha256:f7ee194addd607bf831d2af0f0a34463dd4225e426cf35199ef0b12a803398e9|registry-1.docker.io|excalidraw/excalidraw"
check_ref "tag and digest with port" "registry.example:5000/app:1.0@sha256:deadbeef" \
    "registry.example:5000/app|1.0|sha256:deadbeef|registry.example:5000|app"

check "wordpress php/apache variant" "7.1.3|7|-php8.3-apache|7.1.3" "$(tag_parts 7.1.3-php8.3-apache)"
check "postgres alpine variant" "16.15|16|-alpine|16.15" "$(tag_parts 16.15-alpine)"
check "redis-stack v8 variant" "7.4.0|7|-v8|7.4.0" "$(tag_parts 7.4.0-v8)"
check "ubuntu squid edge variant" "6.6|6|-24.04_edge|6.6" "$(tag_parts 6.6-24.04_edge)"
check "valkey alpine version variant" "9.0.6|9|-alpine3.24|9.0.6" "$(tag_parts 9.0.6-alpine3.24)"
check "leading v tag" "1.31.3|1||1.31.3" "$(tag_parts v1.31.3)"
check "odoo build date suffix" "19.0|19|-<date>|19.0.20260926" "$(tag_parts 19.0-20260926)"
check "searxng commit suffix" "2026.10.16|2026|-<hash>|2026.10.16" "$(tag_parts 2026.10.16-8252c0bf6)"
check "minio RELEASE timestamp" "2026.08.04|2026|RELEASE.<time>|2026.08.04" "$(tag_parts RELEASE.2026-08-04T00-00-00Z)"

if tag_parts latest >/dev/null; then
    check "non-version tag rejected" "failure" "accepted"
else
    check "non-version tag rejected" "failure" "failure"
fi

split_tag v2026.9.24
check "calendar tag scheme" "1" "$TAG_CALENDAR"
split_tag v1.0.8
check "ordinary tag scheme" "0" "$TAG_CALENDAR"

compare_case "postgres same major and newer major" "17.11-alpine" \
    "update|17.12-alpine|18.1-alpine|17|18" \
    17.11-alpine 17.12-alpine 18.1-alpine 18.1-alpine3.22 latest
compare_case "postgres up to date" "17.12-alpine" \
    "current|-alpine|17" \
    17.11-alpine 17.12-alpine
compare_case "wordpress ignores other php variant" "7.1.3-php8.3-apache" \
    "update|7.2.0-php8.3-apache|7.2.0-php8.3-apache|7|7" \
    7.1.3-php8.3-apache 7.2.0-php8.3-apache 7.2.0-php8.4-apache 8.0.0-php8.4-apache
compare_case "redis-stack ignores other major variant" "7.4.0-v8" \
    "update|7.5.0-v8|7.5.0-v8|7|7" \
    7.4.0-v8 7.5.0-v8 7.5.0-v9 8.0.0-v9
compare_case "odoo date suffix compares build dates" "19.0-20260926" \
    "update|19.0-20261215|20.0-20261215|19|20" \
    19.0-20260926 19.0-20261015 19.0-20261215 20.0-20261215
compare_case "searxng hash suffix matches family" "2026.10.16-8252c0bf6" \
    "update|2026.10.23-abcdef012|2026.10.23-abcdef012|2026|2026" \
    2026.10.16-8252c0bf6 2026.10.23-abcdef012 2026.10.23
compare_case "minio RELEASE ignores arch variants" "RELEASE.2026-08-04T00-00-00Z" \
    "update|RELEASE.2026-09-01T00-00-00Z|RELEASE.2026-09-01T00-00-00Z|2026|2026" \
    RELEASE.2026-08-04T00-00-00Z RELEASE.2026-08-04T00-00-00Z-arm64 RELEASE.2026-09-01T00-00-00Z
compare_case "Hermes keeps calendar tags out of ordinary versions" "v0.22.2" \
    "update|v0.23.6|v1.0.8|0|1" \
    v0.22.2 v0.23.6 v1.0.8 v2026.9.24
compare_case "calendar family ignores ordinary versions" "2026.10.4" \
    "update|2026.12.16|2026.12.16|2026|2026" \
    2026.10.4 2026.12.16 9999.0.0
compare_case "non-single numeric tags are ignored" "1.27.3" \
    "update|1.27.4|1.27.4|1|1" \
    1.27.3 1.27.4 28 20230811
compare_case "pinned tag present with no newer variant" "6.6-24.04_edge" \
    "current|-24.04_edge|6" \
    6.6-24.04_edge 7.7-26.10_edge
compare_case "no matching variant" "1.2.3-alpine" \
    "nomatch|-alpine" \
    1.2.3 1.3.0-debian

if (( failures > 0 )); then
    echo "$failures test(s) failed" >&2
    exit 1
fi
echo "all tests passed"
