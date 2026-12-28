#!/usr/bin/env bash
# Offline checks for template discovery and install-test health responses.
set -euo pipefail

scripts=$(cd "$(dirname "$0")" && pwd)
# shellcheck source-path=SCRIPTDIR/..
# shellcheck source=test
source "$scripts/../test"

for code in 200 204 301 302; do
    install_http_ok "$code" true
    install_http_ok "$code" false
done
for code in 401 403; do
    install_http_ok "$code" false
    if install_http_ok "$code" true; then
        echo "Explicit health path accepted $code" >&2
        exit 1
    fi
done
for code in '' 000 100 400 404 429 500 503; do
    if install_http_ok "$code" true || install_http_ok "$code" false; then
        echo "Unexpected HTTP success for '$code'" >&2
        exit 1
    fi
done
echo 'Install HTTP checks passed'

select_templates=$scripts/changed-templates.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q

snapshot() {
    git add -A
    git -c user.name=Test -c user.email=test@example.com commit -qm fixture
}

expect_changes() {
    local actual
    actual=$("$select_templates" "$base")
    if [[ $actual != "$1" ]]; then
        printf 'Expected [%s], got [%s]\n' "$1" "$actual" >&2
        exit 1
    fi
}

for dir in existing untouched removed renamed partial; do
    mkdir "$dir"
    touch "$dir"/{template.yaml,compose.yaml,icon.svg}
done
snapshot
base=$(git rev-parse HEAD)
touch README.md
snapshot
expect_changes ''

echo change > existing/compose.yaml
echo change > existing/icon.svg
mv renamed moved
rm -r removed
rm partial/template.yaml
mkdir 9new incomplete
touch 9new/{template.yaml,compose.yaml,icon.svg} incomplete/compose.yaml
snapshot
expect_changes $'9new\nexisting\nincomplete\nmoved\npartial'

mkdir 'bad name'
touch 'bad name/template.yaml'
snapshot
if "$select_templates" "$base" >/dev/null 2>&1; then
    echo 'Invalid template name accepted' >&2
    exit 1
fi
if "$select_templates" nonexistent >/dev/null 2>&1; then
    echo 'Failed diff treated as an empty PR' >&2
    exit 1
fi
echo 'Changed template tests passed'
