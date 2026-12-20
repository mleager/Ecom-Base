#!/usr/bin/env bash
# Checks that a release tag declares Schema-Breaks-Below when its new
# migrations remove or rename something older releases use.
#
#   bash scripts/check-breaks-below.sh cicd-contract-v1.0.0
#
# It reads everything from Git, so it can check any tag from any checkout. The
# new migrations are those the tag has and the nearest release tag before it
# (<variant>-v<version>) doesn't. Their Up sections are searched, comments
# left out, for DROP COLUMN, DROP TABLE and RENAME. When one matches:
#
#   - the tag must have a Schema-Breaks-Below trailer;
#   - its value must be no higher than the first migration that matches, since
#     releases with that schema or later already run without the object.
#
# It's a text match, so a guardrail and not proof: it can't see a column the
# code stops writing, or a destructive statement built in a DO block. A trailer
# with no matching statement passes with a note, for breaks it can't see.

set -euo pipefail

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

tag=${1:-}
[[ $# -eq 1 ]] || fail 'usage: check-breaks-below.sh <variant>-v<major.minor.patch>'
[[ $(git cat-file -t "refs/tags/$tag" 2>/dev/null) == tag ]] || fail "$tag is not an annotated tag here"
# A shallow clone would hide the previous release tag, and every tag would pass.
[[ $(git rev-parse --is-shallow-repository) == false ]] || fail 'the clone is shallow; fetch the full history and tags'

breaks_below=$(git for-each-ref --format='%(contents:trailers:key=Schema-Breaks-Below,valueonly,unfold)' "refs/tags/$tag" | sed '/^[[:space:]]*$/d')
[[ -z $breaks_below || $breaks_below =~ ^[1-9][0-9]*$ ]] \
  || fail "Schema-Breaks-Below must be a migration number, such as 17, not '$breaks_below'"

# The release before this one. Its commit may be the tag's own parent or older.
if ! previous=$(git describe --tags --abbrev=0 --match '*-v*' "refs/tags/$tag^" 2>/dev/null); then
  printf 'PASS: %s has no earlier release tag to compare with\n' "$tag"
  exit 0
fi

migrations() {
  git ls-tree --name-only "$1" backend/migrations/ | sed -n 's|^backend/migrations/\([0-9]\{5\}\)_.*\.sql$|&|p' | sort
}
mapfile -t added < <(comm -13 <(migrations "refs/tags/$previous") <(migrations "refs/tags/$tag"))

latest=$(migrations "refs/tags/$tag" | tail -n 1 | sed 's|^backend/migrations/0*\([0-9]*\)_.*|\1|')
[[ -z $breaks_below || $breaks_below -le $latest ]] \
  || fail "Schema-Breaks-Below: $breaks_below is above the tag's latest migration, $latest"

first=''
for file in "${added[@]}"; do
  # Up section only, with -- comments removed; prints "  line: statement".
  matches=$(git show "refs/tags/$tag:$file" | awk '
    /^-- \+goose Down/ { exit }
    { line = $0; sub(/--.*/, "", line) }
    toupper(line) ~ /DROP[[:space:]]+(COLUMN|TABLE)|RENAME[[:space:]]/ { print "  " NR ": " line }')
  [[ -n $matches ]] || continue
  printf '%s (new since %s) removes or renames:\n%s\n' "$file" "$previous" "$matches"
  number=${file#backend/migrations/}
  number=$((10#${number%%_*}))
  [[ -n $first ]] || first=$number
done

if [[ -z $first ]]; then
  if [[ -n $breaks_below ]]; then
    printf 'PASS: %s declares Schema-Breaks-Below: %s; no new migration since %s drops or renames anything (note: checked by text only)\n' "$tag" "$breaks_below" "$previous"
  else
    printf 'PASS: %s: no new migration since %s drops or renames anything (%d new)\n' "$tag" "$previous" "${#added[@]}"
  fi
  exit 0
fi

[[ -n $breaks_below ]] \
  || fail "$tag removes or renames schema objects in migration $first but has no Schema-Breaks-Below trailer. Add one naming the oldest schema that still works (the expand migration), or split the change into expand and contract releases"
[[ $breaks_below -le $first ]] \
  || fail "Schema-Breaks-Below: $breaks_below is above migration $first, which removes or renames; releases with schema $first or later already run without the object"
printf 'PASS: %s declares Schema-Breaks-Below: %s for migration %s\n' "$tag" "$breaks_below" "$first"
