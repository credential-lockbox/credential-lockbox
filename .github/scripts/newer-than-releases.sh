#!/usr/bin/env bash
# newer-than-releases.sh TAG < RELEASE_TAG_NAMES
# Reads the tag names of the published releases, one per line, on stdin, and
# exits 0 if TAG (vX.Y.Z) is newer than or the same as every vX.Y.Z among
# them (a re-run on TAG's own release passes here; release.yml refuses
# an existing release later). Other names are ignored. Otherwise it names the
# newest release on stderr and exits 1; a TAG not of the form vX.Y.Z (no
# leading zeros) exits 2.
# Releases, not tags: a stray tag that never got a release blocks no later
# release (SETUP, which picks tags, is #43).
set -euo pipefail
export LC_ALL=C
form='v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)'

tag=${1:-}
if ! [[ $tag =~ ^${form}$ ]]; then
  echo "newer-than-releases.sh: '$tag' is not vX.Y.Z" >&2
  exit 2
fi
# grep exits 1 when no name matches (no release yet); anything worse stops.
names=$(grep -Ex "$form" || [ $? -eq 1 ])
newest=$(printf '%s\n' "$names" | sort -V | tail -n 1)
if [ -n "$newest" ] && [ "$(printf '%s\n%s\n' "$newest" "$tag" | sort -V | tail -n 1)" != "$tag" ]; then
  echo "$tag is older than $newest, the newest release; older releases get no backports." >&2
  exit 1
fi
