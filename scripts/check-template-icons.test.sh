#!/usr/bin/env bash
# Fixture tests for the local icon.svg policy in ./test (no Docker, no network).
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR/..
# shellcheck source=test
source "$SCRIPT_DIR/../test"

TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

failures=0
VALID_SVG='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><defs><linearGradient id="g"><stop offset="0" stop-color="#fff"/></linearGradient></defs><rect width="24" height="24" fill="url(#g)"/></svg>'

check() {
    local name=$1 expected=$2 actual=$3
    if [[ $actual != "$expected" ]]; then
        echo "FAIL $name: expected [$expected], got [$actual]" >&2
        failures=$((failures + 1))
    else
        echo "PASS $name"
    fi
}

make_fixture() {
    local name=$1 icon_line=$2 icon_body=${3:-__SKIP__}
    local dir="$TMP_ROOT/$name"
    mkdir -p "$dir"
    {
        echo "name: Demo"
        echo "slug: demo"
        if [[ $icon_line != __OMIT__ ]]; then
            echo "$icon_line"
        fi
    } > "$dir/template.yaml"
    if [[ $icon_body != __SKIP__ ]]; then
        printf '%s' "$icon_body" > "$dir/icon.svg"
    fi
    printf '%s' "$dir"
}

check_accepts() {
    local name=$1 dir=$2
    if icon_ok "$dir" >/dev/null 2>&1; then
        check "$name" "accepted" "accepted"
    else
        check "$name" "accepted" "rejected"
    fi
}

check_rejects() {
    local name=$1 dir=$2
    if icon_ok "$dir" >/dev/null 2>&1; then
        check "$name" "rejected" "accepted"
    else
        check "$name" "rejected" "rejected"
    fi
}

check_accepts "valid local svg with internal gradient url" \
    "$(make_fixture valid 'icon: ./icon.svg' "$VALID_SVG")"

check_rejects "cool icons key rejected" \
    "$(make_fixture cool-key 'icon: n8n' "$VALID_SVG")"
check_rejects "https url icon rejected" \
    "$(make_fixture https-icon 'icon: https://example.com/a.svg' "$VALID_SVG")"
check_rejects "missing icon line rejected" \
    "$(make_fixture missing-line __OMIT__ "$VALID_SVG")"

check_rejects "missing icon.svg rejected" \
    "$(make_fixture missing-file 'icon: ./icon.svg')"
check_rejects "empty icon.svg rejected" \
    "$(make_fixture empty-file 'icon: ./icon.svg' '')"

symlink_dir=$(make_fixture symlink 'icon: ./icon.svg')
printf '%s' "$VALID_SVG" > "$TMP_ROOT/outside.svg"
ln -s "$TMP_ROOT/outside.svg" "$symlink_dir/icon.svg"
check_rejects "symlink icon.svg rejected" "$symlink_dir"

oversized_dir=$(make_fixture oversized 'icon: ./icon.svg')
python3 -c 'print("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\">" + "<!--" + "a"*66000 + "--></svg>")' > "$oversized_dir/icon.svg"
check_rejects "oversized icon.svg rejected" "$oversized_dir"

check_rejects "non-svg content rejected" \
    "$(make_fixture non-svg 'icon: ./icon.svg' '<html><body>not svg</body></html>')"
check_rejects "missing viewBox rejected" \
    "$(make_fixture no-viewbox 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg"><rect width="24" height="24"/></svg>')"

check_rejects "script tag rejected" \
    "$(make_fixture script 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><script>alert(1)</script></svg>')"
check_rejects "event handler rejected" \
    "$(make_fixture event 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" onclick="alert(1)"></svg>')"
check_rejects "href attribute rejected" \
    "$(make_fixture href 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><a href="https://example.com"></a></svg>')"
check_rejects "xlink:href attribute rejected" \
    "$(make_fixture xlink 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><use xlink:href="#x"/></svg>')"
check_rejects "javascript uri rejected" \
    "$(make_fixture js-uri 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><desc>javascript:alert(1)</desc></svg>')"
check_rejects "image tag rejected" \
    "$(make_fixture image 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><image width="10" height="10"/></svg>')"
check_rejects "foreignObject tag rejected" \
    "$(make_fixture foreign 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><foreignObject></foreignObject></svg>')"
check_rejects "css @import rejected" \
    "$(make_fixture import 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><style>@import "x.css";</style></svg>')"
check_rejects "src attribute rejected" \
    "$(make_fixture src 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" data-src="x" src="x"></svg>')"
check_rejects "remote https url rejected" \
    "$(make_fixture remote-url 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><desc>https://example.com/logo.svg</desc></svg>')"
check_rejects "protocol-relative url() rejected" \
    "$(make_fixture proto-rel 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect fill="url(//example.com/p)"/></svg>')"
check_rejects "data uri rejected" \
    "$(make_fixture data-uri 'icon: ./icon.svg' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect fill="url(data:image/png;base64,AAAA)"/></svg>')"

if (( failures > 0 )); then
    echo "$failures test(s) failed" >&2
    exit 1
fi
echo "all tests passed"
