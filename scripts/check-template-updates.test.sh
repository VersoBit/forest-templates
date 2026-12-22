#!/usr/bin/env bash
# Fixture tests for parsing, variant, URL and path guards in check-template-updates.sh (no network).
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

check_accepts() {
    local name=$1
    shift
    if "$@" >/dev/null 2>&1; then
        check "$name" "accepted" "accepted"
    else
        check "$name" "accepted" "rejected"
    fi
}

check_rejects() {
    local name=$1
    shift
    if "$@" >/dev/null 2>&1; then
        check "$name" "rejected" "accepted"
    else
        check "$name" "rejected" "rejected"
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
check "LSIO date third component splits to variant" "26.12|26|.<date>|26.12.20261215" "$(tag_parts 26.12.20261215)"
check "ordinary three component version stays intact" "26.12.1|26||26.12.1" "$(tag_parts 26.12.1)"

if tag_parts latest >/dev/null; then
    check "non-version tag rejected" "failure" "accepted"
else
    check "non-version tag rejected" "failure" "failure"
fi

split_tag v2026.9.24
check "calendar tag scheme" "1" "$TAG_CALENDAR"
split_tag v1.0.8
check "ordinary tag scheme" "0" "$TAG_CALENDAR"
split_tag v0.63.18.2
check "four component version" "4" "$TAG_COMPONENTS"
split_tag v0.66.2
check "three component version" "3" "$TAG_COMPONENTS"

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
compare_case "LSIO patch ignores date build tags" "26.12.1" \
    "update|26.12.2|26.12.2|26|26" \
    26.12.1 26.12.20261215 26.12.2
compare_case "LSIO date build tag updates within date family" "26.12.20261208" \
    "update|26.12.20261215|26.12.20261215|26|26" \
    26.12.20261208 26.12.20261215 26.12.1
compare_case "code-server ignores Fedora numeric alias" "4.139.1" \
    "update|4.151.0|4.151.0|4|4" \
    4.139.1 4.151.0 4.151 39 1.621 4.151.0-39
compare_case "kafka-ui ignores commit ID alias" "v1.5.0" \
    "update|v1.5.1|v1.5.1|1|1" \
    v1.5.0 v1.5.1 1.6 5512187 6415979
compare_case "metabase keeps 3-to-4 component releases" "v0.63.18.2" \
    "update|v0.66.2|v0.66.2|0|0" \
    v0.63.18.2 v0.66 v0.66.2
compare_case "non-single numeric tags are ignored" "1.27.3" \
    "update|1.27.4|1.27.4|1|1" \
    1.27.3 1.27.4 28 20230811
compare_case "pinned tag present with no newer variant" "6.6-24.04_edge" \
    "current|-24.04_edge|6" \
    6.6-24.04_edge 7.7-26.10_edge
compare_case "no matching variant" "1.2.3-alpine" \
    "nomatch|-alpine" \
    1.2.3 1.3.0-debian

check_accepts "registry target docker hub" valid_registry_target registry-1.docker.io library/postgres
check_accepts "registry target ghcr" valid_registry_target ghcr.io org/repo
check_accepts "registry target with port" valid_registry_target registry.example:5000 app
check_rejects "registry target slash host rejected" valid_registry_target evil.example/path repo
check_rejects "registry target dotdot host rejected" valid_registry_target .. repo
check_rejects "registry target dotdot path rejected" valid_registry_target registry.example ../escape
check_rejects "registry target nested dotdot rejected" valid_registry_target registry.example org/../escape
check_rejects "registry target absolute path rejected" valid_registry_target registry.example /abs/repo
check_rejects "registry target empty segment rejected" valid_registry_target registry.example org//repo
check_rejects "registry target whitespace rejected" valid_registry_target registry.example "org/repo name"
check_rejects "registry target dot segment rejected" valid_registry_target registry.example org/.

check "HTTPS bearer realm" "https://auth.docker.io/token" \
    "$(bearer_realm 'Bearer realm="https://auth.docker.io/token",service="registry.docker.io",scope="repository:library/postgres:pull"')"
check_rejects "HTTP bearer realm rejected" bearer_realm 'Bearer realm="http://auth.docker.io/token",service="registry.docker.io"'
check_rejects "malformed bearer realm rejected" bearer_realm 'Bearer realm="https://auth.docker.io/token bad"'
check_rejects "non-bearer challenge rejected" bearer_realm 'Basic realm="https://auth.example"'

header_file=$(mktemp)
printf '%s\n' 'WWW-Authenticate: Bearer realm="http://auth.example/token",service="x"' > "$header_file"
check_rejects "auth_token rejects non-HTTPS realm before networking" auth_token "$header_file"
rm -f "$header_file"

check "relative pagination link" "https://registry-1.docker.io/v2/library/postgres/tags/list?last=x&n=1000" \
    "$(next_page_url registry-1.docker.io '/v2/library/postgres/tags/list?last=x&n=1000')"
check "same-host absolute pagination link" "https://ghcr.io/v2/org/repo/tags/list?page=2" \
    "$(next_page_url ghcr.io 'https://ghcr.io/v2/org/repo/tags/list?page=2')"
check "registry with port pagination link" "https://registry.example:5000/v2/app/tags/list?page=2" \
    "$(next_page_url registry.example:5000 '/v2/app/tags/list?page=2')"
check_rejects "HTTP pagination link rejected" next_page_url registry-1.docker.io 'http://registry-1.docker.io/v2/library/postgres/tags/list'
check_rejects "cross-host pagination link rejected" next_page_url ghcr.io 'https://evil.example/v2/org/repo/tags/list'
check_rejects "host-suffix pagination link rejected" next_page_url ghcr.io 'https://ghcr.io.evil.example/v2/org/repo/tags/list'
check_rejects "protocol-relative pagination link rejected" next_page_url ghcr.io '//evil.example/v2/org/repo/tags/list'
check_rejects "relative without v2 rejected" next_page_url ghcr.io 'org/repo/tags/list'
check_rejects "relative non-v2 path rejected" next_page_url ghcr.io '/other/path'

fakebin=$(mktemp -d)
cat > "$fakebin/curl" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
hdr="" body="" url="" want_status=0
while (($#)); do
    case $1 in
        -D) hdr=$2; shift 2 ;;
        -o) body=$2; shift 2 ;;
        -w) want_status=1; shift 2 ;;
        --max-time | --proto | -H | --data-urlencode) shift 2 ;;
        -fsS | -G | -sS | -I) shift ;;
        http*) url=$1; shift ;;
        *) shift ;;
    esac
done
printf '%s\n' "$url" >> "$FAKE_CURL_LOG"
count=1
if [[ -f $FAKE_CURL_COUNT ]]; then
    count=$(( $(cat "$FAKE_CURL_COUNT") + 1 ))
fi
printf '%s' "$count" > "$FAKE_CURL_COUNT"
if [[ -n ${FAKE_CURL_TOKEN_URL:-} && $url == "$FAKE_CURL_TOKEN_URL" ]]; then
    if [[ -n $hdr ]]; then
        printf 'HTTP/1.1 200 OK\r\n\r\n' > "$hdr"
    fi
    if [[ -n $body ]]; then
        cp "$FAKE_CURL_DIR/token_body" "$body"
    else
        cat "$FAKE_CURL_DIR/token_body"
    fi
    if (( want_status )); then
        printf '200'
    fi
    exit 0
fi
cp "$FAKE_CURL_DIR/headers.$count" "$hdr"
if [[ $body != /dev/null ]]; then
    cp "$FAKE_CURL_DIR/body.$count" "$body"
fi
status=${FAKE_CURL_STATUS:-200}
if [[ -f $FAKE_CURL_DIR/status.$count ]]; then
    status=$(cat "$FAKE_CURL_DIR/status.$count")
fi
if (( want_status )); then
    printf '%s' "$status"
fi
SH
chmod +x "$fakebin/curl"

run_fake_fetch() {
    local fixtures=$1 status=$2 token_url=${3:-}
    local work old_path old_tmp
    work=$(mktemp -d)
    old_path=$PATH
    old_tmp=$TMP
    PATH="$fakebin:$PATH"
    TMP=$work
    FETCH_ERROR=""
    export FAKE_CURL_LOG="$work/calls" FAKE_CURL_COUNT="$work/count" FAKE_CURL_DIR="$fixtures"
    export FAKE_CURL_STATUS="$status" FAKE_CURL_TOKEN_URL="$token_url"
    if fetch_tags registry-1.docker.io library/postgres "$work/tags" >/dev/null 2>&1; then
        FAKE_RC=0
    else
        FAKE_RC=$?
    fi
    FAKE_ERR=$FETCH_ERROR
    FAKE_WORK=$work
    PATH=$old_path
    TMP=$old_tmp
}

run_fake_digest_fetch() {
    local fixtures=$1 status=$2 token_url=${3:-}
    local work old_path old_tmp
    work=$(mktemp -d)
    old_path=$PATH
    old_tmp=$TMP
    PATH="$fakebin:$PATH"
    TMP=$work
    FETCH_ERROR=""
    export FAKE_CURL_LOG="$work/calls" FAKE_CURL_COUNT="$work/count" FAKE_CURL_DIR="$fixtures"
    export FAKE_CURL_STATUS="$status" FAKE_CURL_TOKEN_URL="$token_url"
    if fetch_latest_digest registry-1.docker.io library/postgres "$work/latest.digest" >/dev/null 2>&1; then
        FAKE_RC=0
    else
        FAKE_RC=$?
    fi
    FAKE_ERR=$FETCH_ERROR
    FAKE_WORK=$work
    PATH=$old_path
    TMP=$old_tmp
}

fixture=$(mktemp -d)
printf 'HTTP/1.1 200 OK\r\nLink: </v2/library/postgres/tags/list?last=17.12-alpine&n=1000>; rel="next"\r\n' > "$fixture/headers.1"
printf '{"tags":["17.11-alpine"]}\n' > "$fixture/body.1"
printf 'HTTP/1.1 200 OK\r\n' > "$fixture/headers.2"
printf '{"tags":["17.12-alpine"]}\n' > "$fixture/body.2"
run_fake_fetch "$fixture" 200
check "same-host pagination succeeds" "0" "$FAKE_RC"
check "same-host pagination collects both pages" "17.11-alpine 17.12-alpine" \
    "$(tr '\n' ' ' < "$FAKE_WORK/tags" | sed 's/ $//')"
check "same-host pagination requests two pages" "2" "$(wc -l < "$FAKE_WORK/calls" | tr -d ' ')"
check "relative pagination keeps original host" \
    "https://registry-1.docker.io/v2/library/postgres/tags/list?last=17.12-alpine&n=1000" \
    "$(sed -n '2p' "$FAKE_WORK/calls")"
rm -rf "$fixture" "$FAKE_WORK"

fixture=$(mktemp -d)
printf 'HTTP/1.1 200 OK\r\nLink: <https://evil.example/v2/library/postgres/tags/list?page=2>; rel="next"\r\n' > "$fixture/headers.1"
printf '{"tags":["17.11-alpine"]}\n' > "$fixture/body.1"
run_fake_fetch "$fixture" 200
check "cross-host pagination rejected" "5" "$FAKE_RC"
check "cross-host pagination reports safe failure" "yes" \
    "$([[ $FAKE_ERR == *"unsafe pagination link rejected"* ]] && echo yes || echo no)"
check "cross-host pagination does not follow link" "1" "$(wc -l < "$FAKE_WORK/calls" | tr -d ' ')"
rm -rf "$fixture" "$FAKE_WORK"

fixture=$(mktemp -d)
printf 'HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Bearer realm="http://auth.example/token",service="x"\r\n' > "$fixture/headers.1"
printf '{"errors":[{"code":"UNAUTHORIZED"}]}\n' > "$fixture/body.1"
run_fake_fetch "$fixture" 401
check "non-HTTPS token realm rejected" "4" "$FAKE_RC"
check "non-HTTPS token realm does not fetch a token" "1" "$(wc -l < "$FAKE_WORK/calls" | tr -d ' ')"
rm -rf "$fixture" "$FAKE_WORK"

fixture=$(mktemp -d)
printf 'HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Bearer realm="https://auth.example/token",service="x",scope="y"\r\n' > "$fixture/headers.1"
printf '{"errors":[{"code":"UNAUTHORIZED"}]}\n' > "$fixture/body.1"
printf '401' > "$fixture/status.1"
printf 'HTTP/1.1 200 OK\r\n' > "$fixture/headers.3"
printf '{"tags":["17.11-alpine"]}\n' > "$fixture/body.3"
printf '200' > "$fixture/status.3"
printf '{"token":"abc"}\n' > "$fixture/token_body"
run_fake_fetch "$fixture" 401 "https://auth.example/token"
check "HTTPS token realm authentication succeeds" "0" "$FAKE_RC"
check "HTTPS token realm requests token then retries registry" "3" "$(wc -l < "$FAKE_WORK/calls" | tr -d ' ')"
check "HTTPS token request uses challenge realm" "https://auth.example/token" "$(sed -n '2p' "$FAKE_WORK/calls")"
check "retry stays on original registry host" "https://registry-1.docker.io/v2/library/postgres/tags/list?n=1000" \
    "$(sed -n '3p' "$FAKE_WORK/calls")"
rm -rf "$fixture" "$FAKE_WORK"

DIGEST_A="sha256:f7ee194addd607bf831d2af0f0a34463dd4225e426cf35199ef0b12a803398e9"
DIGEST_B="sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

fixture=$(mktemp -d)
printf 'HTTP/1.1 200 OK\r\nDocker-Content-Digest: %s\r\n\r\n' "$DIGEST_A" > "$fixture/headers.1"
: > "$fixture/body.1"
run_fake_digest_fetch "$fixture" 200
check "digest fetch matching returns ok" "0" "$FAKE_RC"
check "digest fetch matching writes digest" "$DIGEST_A" "$(cat "$FAKE_WORK/latest.digest")"
check "digest fetch uses manifests latest" \
    "https://registry-1.docker.io/v2/library/postgres/manifests/latest" "$(sed -n '1p' "$FAKE_WORK/calls")"
rm -rf "$fixture" "$FAKE_WORK"

fixture=$(mktemp -d)
printf 'HTTP/1.1 200 OK\r\nDocker-Content-Digest: %s\r\n\r\n' "$DIGEST_B" > "$fixture/headers.1"
: > "$fixture/body.1"
run_fake_digest_fetch "$fixture" 200
check "digest fetch newer returns ok" "0" "$FAKE_RC"
check "digest fetch newer writes new digest" "$DIGEST_B" "$(cat "$FAKE_WORK/latest.digest")"
rm -rf "$fixture" "$FAKE_WORK"

fixture=$(mktemp -d)
printf 'HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Bearer realm="https://auth.example/token",service="x",scope="y"\r\n' > "$fixture/headers.1"
: > "$fixture/body.1"
printf '401' > "$fixture/status.1"
printf 'HTTP/1.1 200 OK\r\nDocker-Content-Digest: %s\r\n' "$DIGEST_A" > "$fixture/headers.3"
: > "$fixture/body.3"
printf '200' > "$fixture/status.3"
printf '{"token":"abc"}\n' > "$fixture/token_body"
run_fake_digest_fetch "$fixture" 401 "https://auth.example/token"
check "digest auth succeeds over HTTPS token realm" "0" "$FAKE_RC"
check "digest auth requests token then retries" "3" "$(wc -l < "$FAKE_WORK/calls" | tr -d ' ')"
check "digest token request uses challenge realm" "https://auth.example/token" "$(sed -n '2p' "$FAKE_WORK/calls")"
check "digest retry stays on original registry host" \
    "https://registry-1.docker.io/v2/library/postgres/manifests/latest" "$(sed -n '3p' "$FAKE_WORK/calls")"
check "digest auth writes digest after retry" "$DIGEST_A" "$(cat "$FAKE_WORK/latest.digest")"
rm -rf "$fixture" "$FAKE_WORK"

fixture=$(mktemp -d)
printf 'HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Bearer realm="http://auth.example/token",service="x"\r\n' > "$fixture/headers.1"
: > "$fixture/body.1"
printf '401' > "$fixture/status.1"
run_fake_digest_fetch "$fixture" 401
check "digest non-HTTPS token realm rejected" "4" "$FAKE_RC"
check "digest non-HTTPS token realm does not fetch token" "1" "$(wc -l < "$FAKE_WORK/calls" | tr -d ' ')"
rm -rf "$fixture" "$FAKE_WORK"

fixture=$(mktemp -d)
printf 'HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n' > "$fixture/headers.1"
: > "$fixture/body.1"
run_fake_digest_fetch "$fixture" 200
check "digest missing header rejected" "5" "$FAKE_RC"
check "digest missing header reports error" "yes" \
    "$([[ $FAKE_ERR == *"missing or invalid docker-content-digest"* ]] && echo yes || echo no)"
rm -rf "$fixture" "$FAKE_WORK"

fixture=$(mktemp -d)
printf 'HTTP/1.1 200 OK\r\nDocker-Content-Digest: not-a-digest\r\n' > "$fixture/headers.1"
: > "$fixture/body.1"
run_fake_digest_fetch "$fixture" 200
check "digest invalid header rejected" "5" "$FAKE_RC"
rm -rf "$fixture" "$FAKE_WORK" "$fakebin"

if (( failures > 0 )); then
    echo "$failures test(s) failed" >&2
    exit 1
fi
echo "all tests passed"
