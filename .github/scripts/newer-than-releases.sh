#!/usr/bin/env bash
# newer-than-releases.sh TAG < RELEASE_TAG_NAMES
# Reads the tag names of the published releases, one per line, on stdin, and
# exits 0 if TAG (vX.Y.Z) is newer than or the same as every vX.Y.Z among
# them (a re-run on TAG's own release passes here; release.yml refuses
# an existing release later). Other names are ignored. Otherwise it names the
# newest release on stderr and exits 1; a TAG not of the form vX.Y.Z exits 2.
# Releases, not tags: a stray tag that never got a release blocks nothing.
set -euo pipefail

tag=${1:-}
if ! [[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "newer-than-releases.sh: '$tag' is not vX.Y.Z" >&2
  exit 2
fi
newest=$(grep -Ex 'v[0-9]+\.[0-9]+\.[0-9]+' | sort -V | tail -n 1 || true)
if [ -n "$newest" ] && [ "$(printf '%s\n%s\n' "$newest" "$tag" | sort -V | tail -n 1)" != "$tag" ]; then
  echo "$tag is older than $newest, the newest release; older releases get no backports." >&2
  exit 1
fi
