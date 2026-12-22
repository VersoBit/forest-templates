#!/usr/bin/env bash
# Read-only report of newer registry tags and `latest` digests for images pinned in */compose.yaml.
# Uses curl, jq and git only; it never renders, boots, or modifies templates.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TMP=""
FETCH_ERROR=""

# parse_image_ref REF
# Sets IMG_NAME (name without tag/digest), IMG_TAG, IMG_DIGEST, REG_HOST and REG_PATH.
parse_image_ref() {
    local ref=$1 name_tag first
    IMG_NAME=""
    IMG_TAG=""
    IMG_DIGEST=""
    name_tag=$ref
    if [[ $ref == *@* ]]; then
        IMG_DIGEST=${ref#*@}
        name_tag=${ref%%@*}
    fi
    if [[ $name_tag =~ ^(.+):([^:/]+)$ ]]; then
        IMG_NAME=${BASH_REMATCH[1]}
        IMG_TAG=${BASH_REMATCH[2]}
    else
        IMG_NAME=$name_tag
    fi
    first=${IMG_NAME%%/*}
    if [[ $IMG_NAME == */* && ( $first == *.* || $first == *:* || $first == localhost ) ]]; then
        REG_HOST=$first
        REG_PATH=${IMG_NAME#*/}
        case $REG_HOST in
            docker.io|index.docker.io|registry-1.docker.io)
                REG_HOST=registry-1.docker.io
                ;;
        esac
    else
        REG_HOST=registry-1.docker.io
        REG_PATH=$IMG_NAME
        if [[ $REG_PATH != */* ]]; then
            REG_PATH="library/$REG_PATH"
        fi
    fi
}

# split_tag TAG
# Sets TAG_VERSION, TAG_MAJOR, TAG_COMPONENTS, TAG_CALENDAR, TAG_SORT_KEY and TAG_VARIANT,
# or returns 1 for a non-version tag.
# TAG_VARIANT keeps meaningful suffixes (such as -alpine, -php8.3-apache or -v8) but normalizes
# build dates, timestamps and commit hashes so tags of the same variant compare as one family.
split_tag() {
    local tag=$1 full version rest match first dots build_date
    if [[ $tag =~ ^[^0-9]*([0-9]{4}-[0-9]{2}-[0-9]{2}) ]]; then
        version=${BASH_REMATCH[1]}
        rest=${tag/"$version"/}
        TAG_VERSION=${version//-/.}
    elif [[ $tag =~ ([vV]?[0-9]+(\.[0-9]+)*) ]]; then
        full=${BASH_REMATCH[1]}
        version=${full#[vV]}
        rest=${tag/"$full"/}
        TAG_VERSION=$version
        if [[ $TAG_VERSION =~ ^([0-9]+\.[0-9]+)\.(20[0-9]{2}[01][0-9][0-3][0-9])$ ]]; then
            TAG_VERSION=${BASH_REMATCH[1]}
            build_date=${BASH_REMATCH[2]}
            rest=".${build_date}${rest}"
        fi
    else
        return 1
    fi
    TAG_MAJOR=${TAG_VERSION%%.*}
    dots=${TAG_VERSION//[!.]/}
    TAG_COMPONENTS=$((${#dots} + 1))
    TAG_CALENDAR=0
    first=${TAG_VERSION%%.*}
    if [[ $first =~ ^(19|20|21)[0-9]{2}$ ]]; then
        TAG_CALENDAR=1
    fi
    TAG_SORT_KEY=$TAG_VERSION
    if [[ $rest =~ (20[0-9]{2}[01][0-9][0-3][0-9]) ]]; then
        TAG_SORT_KEY+=".${BASH_REMATCH[1]}"
    fi
    TAG_VARIANT=$rest
    if [[ $TAG_VARIANT =~ (T[0-9]{2}([:-]?[0-9]{2}){2}Z?) ]]; then
        match=${BASH_REMATCH[1]}
        TAG_VARIANT=${TAG_VARIANT/"$match"/<time>}
    fi
    if [[ $TAG_VARIANT =~ (^|[-_.])(20[0-9]{2}[01][0-9][0-3][0-9])([-_.]|$) ]]; then
        match=${BASH_REMATCH[2]}
        TAG_VARIANT=${TAG_VARIANT/"$match"/<date>}
    fi
    if [[ $TAG_VARIANT =~ (^|[-_.])([0-9a-f]{7,})([-_.]|$) ]]; then
        match=${BASH_REMATCH[2]}
        TAG_VARIANT=${TAG_VARIANT/"$match"/<hash>}
    fi
    return 0
}

# compare_tags TAG TAGS_FILE
# Prints a pipe-separated classification:
#   update|<same-major-tag>|<latest-newer-major-tag>|<pinned-major>|<latest-major>
#   current|<variant>|<major>
#   nomatch|<variant>
compare_tags() {
    local tag=$1 file=$2
    split_tag "$tag" || return 1
    local pinned_version=$TAG_VERSION pinned_variant=$TAG_VARIANT pinned_major=$TAG_MAJOR pinned_key=$TAG_SORT_KEY pinned_calendar=$TAG_CALENDAR pinned_components=$TAG_COMPONENTS
    local candidate candidate_major candidate_key family=0 passed_sentinel=0 work
    local latest_same="" latest_any="" latest_any_major=""
    work=$(mktemp)
    while IFS= read -r candidate; do
        [[ -n $candidate ]] || continue
        if [[ $candidate == "$tag" ]]; then
            family=$((family + 1))
            continue
        fi
        split_tag "$candidate" || continue
        [[ $TAG_VARIANT == "$pinned_variant" && $TAG_CALENDAR == "$pinned_calendar" ]] || continue
        if [[ $pinned_version == *.* ]]; then
            if (( TAG_COMPONENTS < 2 )); then
                continue
            fi
            if (( pinned_components >= 3 && TAG_COMPONENTS < 3 )); then
                continue
            fi
        fi
        candidate_key=$TAG_SORT_KEY
        candidate_major=$TAG_MAJOR
        family=$((family + 1))
        printf '%s|%s|%s\n' "$candidate_key" "$candidate_major" "$candidate" >> "$work"
    done < "$file"
    printf '%s|%s|%s\n' "$pinned_key" "$pinned_major" "$tag" >> "$work"
    sort -t '|' -k1,1V -k3,3 "$work" -o "$work"
    while IFS='|' read -r candidate_key candidate_major candidate; do
        if [[ $candidate == "$tag" && $candidate_key == "$pinned_key" ]]; then
            passed_sentinel=1
            continue
        fi
        (( passed_sentinel )) || continue
        [[ $candidate_key == "$pinned_key" ]] && continue
        latest_any=$candidate
        latest_any_major=$candidate_major
        if [[ $candidate_major == "$pinned_major" ]]; then
            latest_same=$candidate
        fi
    done < "$work"
    rm -f "$work"
    if [[ -n $latest_same ]]; then
        printf 'update|%s|%s|%s|%s\n' "$latest_same" "$latest_any" "$pinned_major" "$latest_any_major"
    elif [[ -n $latest_any ]]; then
        printf 'update||%s|%s|%s\n' "$latest_any" "$pinned_major" "$latest_any_major"
    elif (( family > 0 )); then
        printf 'current|%s|%s\n' "${pinned_variant:-none}" "$pinned_major"
    else
        printf 'nomatch|%s\n' "${pinned_variant:-none}"
    fi
}

valid_registry_target() {
    local host=$1 path=$2 component
    local -a components=()
    [[ $host =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]+)?$ ]] || return 1
    [[ $path =~ ^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ ]] || return 1
    IFS=/ read -r -a components <<< "$path"
    for component in "${components[@]}"; do
        [[ $component != . && $component != .. ]] || return 1
    done
}

bearer_realm() {
    local www=$1 realm
    [[ $www == Bearer* ]] || return 1
    realm=$(sed -n 's/.*realm="\([^"]*\)".*/\1/p' <<< "$www")
    [[ $realm =~ ^https://[^/?#[:space:]]+([/?#][^[:space:]]*)?$ ]] || return 1
    printf '%s' "$realm"
}

next_page_url() {
    local host=$1 next=$2
    [[ -n $host && -n $next && $next != *[[:space:]]* ]] || return 1
    if [[ $next == /v2/* ]]; then
        printf 'https://%s%s' "$host" "$next"
    elif [[ $next == "https://${host}/"* ]]; then
        printf '%s' "$next"
    else
        return 1
    fi
}

auth_token() {
    local headers=$1 www realm service scope
    www=$(awk 'tolower($1) == "www-authenticate:" { sub(/^[^:]*:[[:space:]]*/, ""); print; exit }' "$headers")
    realm=$(bearer_realm "$www") || return 1
    service=$(sed -n 's/.*service="\([^"]*\)".*/\1/p' <<< "$www")
    scope=$(sed -n 's/.*scope="\([^"]*\)".*/\1/p' <<< "$www")
    local args=(-fsS --max-time 30 --proto '=https' -G)
    if [[ -n $service ]]; then
        args+=(--data-urlencode "service=$service")
    fi
    if [[ -n $scope ]]; then
        args+=(--data-urlencode "scope=$scope")
    fi
    curl "${args[@]}" "$realm" 2>/dev/null | jq -r '.token // .access_token // empty' 2>/dev/null
}

# fetch_tags HOST REPO OUTFILE
# Writes the repository's tags to OUTFILE. Returns 0 on success, 2 on network error,
# 3 on pagination limit, 4 when the registry denies/needs authentication, 5 on other HTTP errors.
# Sets FETCH_ERROR on failure.
fetch_tags() {
    local host=$1 repo=$2 outfile=$3
    local url="https://${host}/v2/${repo}/tags/list?n=1000"
    local token="" tried_auth=0 pages=0 status link next next_url
    local headers="$TMP/headers" body="$TMP/body" err="$TMP/curl.err"
    : > "$outfile"
    while :; do
        pages=$((pages + 1))
        if (( pages > 100 )); then
            FETCH_ERROR="pagination limit exceeded"
            return 3
        fi
        if [[ -n $token ]]; then
            status=$(curl -sS --proto '=https' --max-time 30 -D "$headers" -o "$body" -w '%{http_code}' \
                -H "Authorization: Bearer $token" "$url" 2>"$err") || status=000
        else
            status=$(curl -sS --proto '=https' --max-time 30 -D "$headers" -o "$body" -w '%{http_code}' \
                "$url" 2>"$err") || status=000
        fi
        if [[ $status == 401 && -z $token && $tried_auth == 0 ]]; then
            tried_auth=1
            token=$(auth_token "$headers") || token=""
            if [[ -n $token ]]; then
                continue
            fi
            FETCH_ERROR="registry requires authentication"
            return 4
        fi
        if [[ $status != 200 ]]; then
            case $status in
                000)
                    FETCH_ERROR="network error: $(tr '\n' ' ' < "$err")"
                    return 2
                    ;;
                401|403)
                    FETCH_ERROR="registry denied access (HTTP $status); credentials may be required"
                    return 4
                    ;;
                *)
                    FETCH_ERROR="registry returned HTTP $status"
                    return 5
                    ;;
            esac
        fi
        if ! jq -r 'if type == "object" then (.tags // []) else . end | .[]?' "$body" >> "$outfile" 2>/dev/null; then
            FETCH_ERROR="unexpected registry response"
            return 5
        fi
        link=$(awk 'tolower($1) == "link:" { sub(/^[^:]*:[[:space:]]*/, ""); print; exit }' "$headers")
        next=$(sed -n 's/.*<\([^>]*\)>; *rel="next".*/\1/p' <<< "$link")
        if [[ -z $next ]]; then
            return 0
        fi
        if ! next_url=$(next_page_url "$host" "$next"); then
            FETCH_ERROR="unsafe pagination link rejected (must stay on https://${host})"
            return 5
        fi
        url=$next_url
    done
}

# fetch_latest_digest HOST REPO OUTFILE
# Writes the digest of the repository's `latest` manifest to OUTFILE. Returns 0 on success,
# 2 on network error, 4 when the registry denies/needs authentication, 5 on other HTTP errors.
# Sets FETCH_ERROR on failure.
fetch_latest_digest() {
    local host=$1 repo=$2 outfile=$3
    local url="https://${host}/v2/${repo}/manifests/latest"
    local token="" tried_auth=0 status digest
    local accept="application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json"
    local headers="$TMP/headers" err="$TMP/curl.err"
    : > "$outfile"
    while :; do
        if [[ -n $token ]]; then
            status=$(curl -I -sS --proto '=https' --max-time 30 -D "$headers" -o /dev/null -w '%{http_code}' \
                -H "Accept: $accept" -H "Authorization: Bearer $token" "$url" 2>"$err") || status=000
        else
            status=$(curl -I -sS --proto '=https' --max-time 30 -D "$headers" -o /dev/null -w '%{http_code}' \
                -H "Accept: $accept" "$url" 2>"$err") || status=000
        fi
        if [[ $status == 401 && -z $token && $tried_auth == 0 ]]; then
            tried_auth=1
            token=$(auth_token "$headers") || token=""
            if [[ -n $token ]]; then
                continue
            fi
            FETCH_ERROR="registry requires authentication"
            return 4
        fi
        if [[ $status != 200 ]]; then
            case $status in
                000)
                    FETCH_ERROR="network error: $(tr '\n' ' ' < "$err")"
                    return 2
                    ;;
                401|403)
                    FETCH_ERROR="registry denied access (HTTP $status); credentials may be required"
                    return 4
                    ;;
                *)
                    FETCH_ERROR="registry returned HTTP $status"
                    return 5
                    ;;
            esac
        fi
        digest=$(awk 'tolower($1) == "docker-content-digest:" { sub(/^[^:]*:[[:space:]]*/, ""); print; exit }' "$headers")
        digest=${digest%$'\r'}
        digest=${digest#"${digest%%[![:space:]]*}"}
        digest=${digest%"${digest##*[![:space:]]}"}
        if [[ ! $digest =~ ^sha256:[0-9a-f]{64}$ ]]; then
            FETCH_ERROR="missing or invalid docker-content-digest header"
            return 5
        fi
        printf '%s\n' "$digest" > "$outfile"
        return 0
    done
}

collect_images() {
    local file
    : > "$TMP/images.tsv"
    while IFS= read -r file; do
        awk -v file="$file" '
            match($0, /^[[:space:]]*image:[[:space:]]*/) {
                v = substr($0, RLENGTH + 1)
                sub(/[[:space:]]+#.*$/, "", v)
                sub(/^[[:space:]]+/, "", v)
                sub(/[[:space:]]+$/, "", v)
                sub(/^["\047]+/, "", v)
                sub(/["\047]+$/, "", v)
                if (v != "") print v "\t" file
            }
        ' "$ROOT/$file" >> "$TMP/images.tsv"
    done < <(cd "$ROOT" && git ls-files '*/compose.yaml')
    sort -u -t $'\t' -k1,1 -k2,2 "$TMP/images.tsv" -o "$TMP/images.tsv"
}

templates_for() {
    local ref=$1 file out=""
    while IFS= read -r file; do
        file=${file%/compose.yaml}
        out+="${out:+, }$file"
    done < <(awk -F '\t' -v ref="$ref" '$1 == ref { print $2 }' "$TMP/images.tsv" | sort -u)
    printf '%s' "$out"
}

write_report() {
    local total=$1 updates=$2 current=$3 skipped=$4
    local report="$TMP/report.md"
    {
        echo "## Template image update report"
        echo
        printf 'Scanned %s unique pinned images in */compose.yaml: %s update(s) available, %s up to date, %s skipped.\n' "$total" "$updates" "$current" "$skipped"
        echo
        echo "### Updates available"
        if (( updates > 0 )); then
            printf '%s\n' "${update_lines[@]}"
        else
            echo "None."
        fi
        echo
        echo "### Up to date"
        if (( current > 0 )); then
            printf '%s\n' "${current_lines[@]}"
        else
            echo "None."
        fi
        echo
        echo "### Skipped / unavailable"
        if (( skipped > 0 )); then
            printf '%s\n' "${skip_lines[@]}"
        else
            echo "None."
        fi
    } > "$report"
    cat "$report"
    if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
        cat "$report" >> "$GITHUB_STEP_SUMMARY"
    fi
}

main() {
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    collect_images

    local refs=() ref templates result kind a b c d line
    local cache_dir cache state detail status latest_digest
    local update_lines=() current_lines=() skip_lines=()
    while IFS= read -r ref; do
        refs+=("$ref")
    done < <(cut -f1 "$TMP/images.tsv" | sort -u)
    if (( ${#refs[@]} == 0 )); then
        echo "No pinned images found in */compose.yaml" >&2
        exit 1
    fi

    local tags_dir="$TMP/tags"
    mkdir -p "$tags_dir"
    for ref in "${refs[@]}"; do
        templates=$(templates_for "$ref")
        if [[ $ref == *'$'* ]]; then
            skip_lines+=("- \`$ref\` ($templates): dynamic image reference; check manually")
            continue
        fi
        parse_image_ref "$ref"
        if [[ -z $IMG_TAG ]]; then
            if [[ -z $IMG_DIGEST ]]; then
                skip_lines+=("- \`$ref\` ($templates): no tag pin; check manually")
                continue
            fi
            if ! valid_registry_target "$REG_HOST" "$REG_PATH"; then
                skip_lines+=("- \`$ref\` ($templates): invalid registry or repository path; check manually")
                continue
            fi
            cache_dir="$tags_dir/$REG_HOST/$REG_PATH"
            case $cache_dir in
                "$tags_dir/"*) ;;
                *)
                    skip_lines+=("- \`$ref\` ($templates): invalid cache path; check manually")
                    continue
                    ;;
            esac
            mkdir -p "$cache_dir"
            cache="$cache_dir/latest.digest"
            if [[ ! -f "$cache.status" ]]; then
                printf 'Querying %s/%s...\n' "$REG_HOST" "$REG_PATH" >&2
                if fetch_latest_digest "$REG_HOST" "$REG_PATH" "$cache"; then
                    status=0
                else
                    status=$?
                fi
                if [[ $status == 0 ]]; then
                    echo ok > "$cache.status"
                else
                    printf '%s|%s\n' "$status" "$FETCH_ERROR" > "$cache.status"
                fi
            fi
            IFS='|' read -r state detail < "$cache.status"
            if [[ $state != ok ]]; then
                case $state in
                    2) skip_lines+=("- \`$ref\` ($templates): registry \`$REG_HOST\` unavailable: $detail") ;;
                    4) skip_lines+=("- \`$ref\` ($templates): unsupported or unauthorized registry \`$REG_HOST\`: $detail") ;;
                    *) skip_lines+=("- \`$ref\` ($templates): registry \`$REG_HOST\` check failed: $detail") ;;
                esac
                continue
            fi
            latest_digest=$(<"$cache")
            if [[ $latest_digest == "$IMG_DIGEST" ]]; then
                current_lines+=("- \`$ref\` ($templates): up to date (matches \`latest\` digest)")
            else
                update_lines+=("- \`$ref\` ($templates): update digest \`$IMG_DIGEST\` → \`$latest_digest\` (from \`latest\`)")
            fi
            continue
        fi
        if ! split_tag "$IMG_TAG"; then
            skip_lines+=("- \`$ref\` ($templates): non-version tag \`$IMG_TAG\`; check manually")
            continue
        fi
        if ! valid_registry_target "$REG_HOST" "$REG_PATH"; then
            skip_lines+=("- \`$ref\` ($templates): invalid registry or repository path; check manually")
            continue
        fi

        cache_dir="$tags_dir/$REG_HOST/$REG_PATH"
        case $cache_dir in
            "$tags_dir/"*) ;;
            *)
                skip_lines+=("- \`$ref\` ($templates): invalid cache path; check manually")
                continue
                ;;
        esac
        cache="$cache_dir/tags"
        mkdir -p "$cache_dir"
        if [[ ! -f "$cache.status" ]]; then
            printf 'Querying %s/%s...\n' "$REG_HOST" "$REG_PATH" >&2
            if fetch_tags "$REG_HOST" "$REG_PATH" "$cache.tags"; then
                status=0
            else
                status=$?
            fi
            if [[ $status == 0 ]]; then
                echo ok > "$cache.status"
            else
                printf '%s|%s\n' "$status" "$FETCH_ERROR" > "$cache.status"
            fi
        fi
        IFS='|' read -r state detail < "$cache.status"
        if [[ $state != ok ]]; then
            case $state in
                2) skip_lines+=("- \`$ref\` ($templates): registry \`$REG_HOST\` unavailable: $detail") ;;
                4) skip_lines+=("- \`$ref\` ($templates): unsupported or unauthorized registry \`$REG_HOST\`: $detail") ;;
                *) skip_lines+=("- \`$ref\` ($templates): registry \`$REG_HOST\` check failed: $detail") ;;
            esac
            continue
        fi

        result=$(compare_tags "$IMG_TAG" "$cache.tags")
        IFS='|' read -r kind a b c d <<< "$result"
        case $kind in
            update)
                if [[ -n $a ]]; then
                    line="- \`$ref\` ($templates): update \`$IMG_TAG\` → \`$a\` (same major $c)"
                    if [[ -n $b && $b != "$a" ]]; then
                        line+="; newer major $d available: \`$b\`"
                    fi
                else
                    line="- \`$ref\` ($templates): update \`$IMG_TAG\` → \`$b\` (major $c → $d)"
                fi
                update_lines+=("$line")
                ;;
            current)
                current_lines+=("- \`$ref\` ($templates): up to date (variant \`$a\`)")
                ;;
            nomatch)
                skip_lines+=("- \`$ref\` ($templates): no registry tags matched variant \`$a\`; check manually")
                ;;
            *)
                skip_lines+=("- \`$ref\` ($templates): could not classify tag \`$IMG_TAG\`; check manually")
                ;;
        esac
    done

    write_report "${#refs[@]}" "${#update_lines[@]}" "${#current_lines[@]}" "${#skip_lines[@]}"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
