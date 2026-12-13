#!/usr/bin/env bash
# Scans a local image with the Trivy version pinned in .github/versions.env
# and fails if it has a CRITICAL vulnerability that a newer version fixes.
#
#   bash scripts/image-scan.sh ecom-base:1.0.0 scan-results
#
# Writes to the output directory, also when the scan fails the image:
#   trivy.json, trivy.sarif   every finding, of every severity
#   trivy.md                  counts per severity and the blocking findings
#
# Trivy reads the image from a file, so it gets no access to Docker. It
# downloads its vulnerability database, so the result depends on the day.

set -euo pipefail

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

[[ $# -eq 2 ]] || fail 'usage: image-scan.sh <image> <output directory>'
image=$1
mkdir -p -- "$2"
output=$(cd -- "$2" && pwd -P)
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

trivy_image=$(sed -n 's/^TRIVY_IMAGE=//p' .github/versions.env)
[[ $trivy_image =~ @sha256:[0-9a-f]{64}$ ]] || fail 'TRIVY_IMAGE in .github/versions.env must be pinned by digest'
docker image inspect "$image" >/dev/null 2>&1 || fail "no local image $image"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/cache"
docker save "$image" -o "$work/image.tar"
trivy() {
  docker run --rm --quiet --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$work/image.tar:/image.tar:ro" -v "$work/cache:/cache" -v "$output:/output" "$trivy_image" "$@"
}
trivy image --cache-dir /cache --input /image.tar --scanners vuln --no-progress --timeout 10m \
  --skip-version-check --disable-telemetry \
  --format json --output /output/trivy.json || fail 'Trivy could not scan the image'
trivy convert --format sarif --output /output/trivy.sarif /output/trivy.json || fail 'Trivy could not write the SARIF report'

# An image Trivy recognised nothing in would otherwise pass with no findings.
jq -e '(.Results // []) | length > 0' "$output/trivy.json" >/dev/null || fail "Trivy found nothing to scan in $image"

findings='[.Results[].Vulnerabilities[]?]'
blocking="$findings | map(select(.Severity == \"CRITICAL\" and (.FixedVersion // \"\") != \"\")) | unique_by([.VulnerabilityID, .PkgName])"
blocked=$(jq -r "$blocking | length" "$output/trivy.json")
{
  printf '| Severity | Findings | With a fix |\n|---|---|---|\n'
  jq -r "$findings as \$all | \"CRITICAL\", \"HIGH\", \"MEDIUM\", \"LOW\", \"UNKNOWN\" | . as \$s
    | (\$all | map(select(.Severity == \$s))) as \$found
    | \"| \(\$s) | \(\$found | length) | \(\$found | map(select((.FixedVersion // \"\") != \"\")) | length) |\"" "$output/trivy.json"
  if ((blocked > 0)); then
    printf '\nCRITICAL with a fix, which blocks the release:\n\n'
    jq -r "$blocking | .[] | \"- \(.VulnerabilityID): \(.PkgName) \(.InstalledVersion), fixed in \(.FixedVersion)\"" "$output/trivy.json"
  fi
} >"$output/trivy.md"
cat "$output/trivy.md"
((blocked == 0)) || fail "$image has $blocked CRITICAL vulnerabilities with a fix"
printf 'PASS: %s has no CRITICAL vulnerability with a fix.\n' "$image" >&2
