#!/usr/bin/env bash
# release-exists.sh TAG
# Whether $GITHUB_REPOSITORY has a release for TAG, by gh release view.
# Exits 0 if it has one, 1 if gh says "release not found" (exit 1, and
# nothing else on stderr), and 2 when it can't tell (a network error, bad
# credentials, rate limiting, any other answer), with gh's own message on
# stderr. release.yml stops on 2 rather than read it as no release.
# gh says "release not found" for a repository it can't find or read, too:
# in release.yml that's the running repository, read with its own token.
set -uo pipefail
export LC_ALL=C

tag=${1:-}
if [ -z "$tag" ] || [ -z "${GITHUB_REPOSITORY:-}" ]; then
  echo "release-exists.sh: needs TAG and GITHUB_REPOSITORY" >&2
  exit 2
fi
rc=0
err=$(gh release view "$tag" --repo "$GITHUB_REPOSITORY" --json tagName 2>&1 >/dev/null) || rc=$?
if [ "$rc" = 0 ]; then
  exit 0
fi
if [ "$rc" = 1 ] && [ "$err" = "release not found" ]; then
  exit 1
fi
echo "could not tell whether release $tag exists (gh exit $rc):" >&2
printf '%s\n' "$err" >&2
exit 2
