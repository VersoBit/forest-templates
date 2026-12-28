#!/usr/bin/env bash
# Compare the checked-out PR merge with its exact base. Emit one safe slug per
# line. Detect partial deletions and new, incomplete templates as well.
set -euo pipefail

git diff --no-renames --name-only -z "${1:?expected base commit}" HEAD -- |
    while IFS= read -r -d '' path; do
        [[ $path == */* ]] || continue
        dir=${path%%/*}
        [[ -e $dir/template.yaml || -e $dir/compose.yaml || -e $dir/icon.svg ]] || continue
        if [[ ! $dir =~ ^[a-z0-9][a-z0-9-]{0,49}$ ]]; then
            printf 'Invalid template directory: %q\n' "$dir" >&2
            exit 1
        fi
        echo "$dir"
    done | LC_ALL=C sort -u
