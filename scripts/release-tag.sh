#!/usr/bin/env bash
# Checks a release tag and prints what the release workflow builds from it, as
# KEY=value lines: variant, version, image, description and breaks_below.
#
#   bash scripts/release-tag.sh base-v1.1.0
#   bash scripts/release-tag.sh cicd-errors-v1.0.0 >>"$GITHUB_OUTPUT"
#
# The tag is <variant>-v<major.minor.patch> and must be annotated. The last
# paragraph of its message holds trailers:
#
#   Description: what is broken on purpose    (required unless variant is base)
#   Schema-Breaks-Below: 17                   (optional, see release-evidence.sh)
#
# It fails if the version is already in GHCR: a published version never
# changes. With GITHUB_TOKEN and GITHUB_ACTOR set it can see private packages.

set -euo pipefail

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

tag=${1:-}
[[ $# -eq 1 ]] || fail 'usage: release-tag.sh <variant>-v<major.minor.patch>'
number='(0|[1-9][0-9]*)'
[[ $tag =~ ^([a-z][a-z0-9]*(-[a-z0-9]+)*)-v($number\.$number\.$number)$ ]] \
  || fail "tag '$tag' is not <variant>-v<major.minor.patch>, such as base-v1.1.0"
variant=${BASH_REMATCH[1]}
version=${BASH_REMATCH[3]}
repository=mleager/ecom-$variant

[[ $(git cat-file -t "refs/tags/$tag" 2>/dev/null) == tag ]] \
  || fail "$tag is not an annotated tag here; create it with git tag -a"

# One value per trailer: a repeated one is a mistake, not a choice to make.
trailer() {
  git for-each-ref --format="%(contents:trailers:key=$1,valueonly,unfold)" "refs/tags/$tag" | sed '/^[[:space:]]*$/d'
}
description=$(trailer Description)
breaks_below=$(trailer Schema-Breaks-Below)
[[ $description != *$'\n'* && $breaks_below != *$'\n'* ]] || fail "$tag repeats a trailer"
[[ $variant == base || -n $description ]] \
  || fail "$tag needs a Description: trailer saying what is broken on purpose"
[[ -z $breaks_below || $breaks_below =~ ^[1-9][0-9]*$ ]] \
  || fail "Schema-Breaks-Below must be a migration number, such as 17, not '$breaks_below'"

# Prints GHCR's answer for this version: an HTTP status, or an error code when
# it refuses a token. Credentials reach curl through a file descriptor, never
# its arguments.
published_status() {
  local login=$1 reply token
  local curl_ghcr=(curl -sS --retry 3 --max-time 30)
  reply=$("${curl_ghcr[@]}" --config <(printf '%s\n' "$login") \
    "https://ghcr.io/token?service=ghcr.io&scope=repository:$repository:pull") || return
  token=$(jq -r '.token // empty' <<<"$reply") || return
  if [[ -z $token ]]; then
    jq -r '.errors[0].code // empty' <<<"$reply"
    return
  fi
  "${curl_ghcr[@]}" -o /dev/null -w '%{http_code}' --config <(printf 'header = "Authorization: Bearer %s"\n' "$token") \
    -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
    "https://ghcr.io/v2/$repository/manifests/$version"
}

# Ask anonymously too, so a login problem can't hide a public version. GHCR
# says "denied" both for a package that doesn't exist and for a private one
# this login can't read, so the job that pushes must run this check again with
# the login it pushes with. Any unexpected answer stops the release.
logins=('')
[[ -z ${GITHUB_TOKEN:-} ]] || logins+=("user = \"${GITHUB_ACTOR:?}:$GITHUB_TOKEN\"")
for login in "${logins[@]}"; do
  status=$(published_status "$login") || fail 'could not check ghcr.io'
  case $status in
    200) fail "ghcr.io/$repository:$version is already published; release a new version instead" ;;
    404 | 403 | DENIED) ;;
    *) fail "could not check ghcr.io/$repository:$version (answer: ${status:-none})" ;;
  esac
done

printf 'variant=%s\nversion=%s\nimage=ghcr.io/%s\ndescription=%s\nbreaks_below=%s\n' \
  "$variant" "$version" "$repository" "$description" "$breaks_below"
