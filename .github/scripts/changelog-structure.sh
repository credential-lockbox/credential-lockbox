#!/usr/bin/env bash
# changelog-structure.sh CHANGELOG SECURITY CI_YML
# Checks the CHANGELOG's headings as a whole, and the two hand-kept lists
# that follow them (#33):
#  1. Every "## " line in CHANGELOG is "## Unreleased" (at most once, before
#     every release) or "## X.Y.Z — YYYY-MM-DD — <title>". A stray "## Fixed"
#     would end a release's notes early in changelog-section.sh, with CI green.
#  2. The versions in SECURITY's supported-versions table (the rows starting
#     "| X.Y.Z" under "## Supported versions") are exactly the CHANGELOG's
#     released versions.
#  3. The versions in CI_YML's "for want in ..." loop (the real-CHANGELOG
#     release-notes check) are exactly the same.
#  4. In SECURITY's table, exactly one row is marked "(the latest release)",
#     it's the newest released version, and it's the only row whose
#     Supported column says "Yes" (#78).
#  5. SECURITY's upgrade notes ("- **From X.Y.Z.**", or "From X.Y.Z or
#     A.B.C.", "From X, Y, or Z.") name each released version but the newest
#     exactly once, and nothing else (#78). A "Yes" in check 4 is any
#     Supported cell starting with yes, in any case or in bold.
# Prints each problem on stderr and exits 1 if there is any; exits 0 silently.
# A date's month and day are checked by range, not against a calendar
# (2026-02-31 passes).
set -euo pipefail
export LC_ALL=C

if [ "$#" -ne 3 ]; then
  echo "usage: changelog-structure.sh CHANGELOG SECURITY CI_YML" >&2
  exit 2
fi
changelog=$1 security=$2 ci=$3
for f in "$changelog" "$security" "$ci"; do
  [ -r "$f" ] || { echo "changelog-structure.sh: can't read $f" >&2; exit 2; }
done

bad=0
ver='(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)'
# U+2014, spelled as its UTF-8 bytes so LC_ALL=C matches it byte for byte.
dash=$'\xe2\x80\x94'
heading="^## ${ver} ${dash} [0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01]) ${dash} [^ ].*$"

released=()
unreleased=0
n=0
while IFS= read -r line || [ -n "$line" ]; do
  n=$((n + 1))
  line=${line%$'\r'}
  case $line in "## "*) ;; *) continue ;; esac
  if [ "$line" = "## Unreleased" ]; then
    if [ "$unreleased" -ne 0 ] || [ "${#released[@]}" -ne 0 ]; then
      echo "$changelog:$n: '## Unreleased' must come once, before every release" >&2
      bad=1
    fi
    unreleased=1
  elif [[ $line =~ $heading ]]; then
    v=${line#\#\# }
    released+=("${v%% *}")
  else
    echo "$changelog:$n: a '## ' line that isn't '## Unreleased' or '## X.Y.Z ${dash} YYYY-MM-DD ${dash} title': $line" >&2
    bad=1
  fi
done <"$changelog"

if [ "${#released[@]}" -eq 0 ]; then
  echo "$changelog: no released version heading" >&2
  exit 1
fi

sorted() { printf '%s\n' "$@" | sort; }
dups=$(sorted "${released[@]}" | uniq -d)
if [ -n "$dups" ]; then
  echo "$changelog: a version with more than one heading: $(echo "$dups" | paste -sd ' ' -)" >&2
  bad=1
fi
want=$(sorted "${released[@]}" | uniq)

# compare NAME LIST: LIST (newline-separated) must equal $want.
compare() {
  local name=$1 got=$2 extra missing
  dups=$(printf '%s\n' "$got" | sort | uniq -d)
  [ -z "$dups" ] || { echo "$name lists a version twice: $(echo "$dups" | paste -sd ' ' -)" >&2; bad=1; }
  got=$(printf '%s\n' "$got" | sort -u)
  extra=$(comm -13 <(printf '%s\n' "$want") <(printf '%s\n' "$got") | sed '/^$/d')
  missing=$(comm -23 <(printf '%s\n' "$want") <(printf '%s\n' "$got") | sed '/^$/d')
  [ -z "$extra" ] || { echo "$name lists a version the CHANGELOG has no release heading for: $(echo "$extra" | paste -sd ' ' -)" >&2; bad=1; }
  [ -z "$missing" ] || { echo "$name is missing a released version: $(echo "$missing" | paste -sd ' ' -)" >&2; bad=1; }
}

# grep exits 1 when nothing matches; an empty list then shows as "missing".
sec=$(tr -d '\r' <"$security" | awk '/^## Supported versions$/ { f = 1; next } /^## / { f = 0 } f' |
  grep -oE "^\| *${ver}( |\|)" | grep -oE "$ver" || true)
compare "$security's supported-versions table" "$sec"

section=$(tr -d '\r' <"$security" | awk '/^## Supported versions$/ { f = 1; next } /^## / { f = 0 } f')
newest=$(printf '%s\n' "${released[@]}" | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)

# 4. The latest-release marker and the one "Yes".
marked=$(printf '%s\n' "$section" | grep -E "^\| *${ver} *\(the latest release\) *\|" | grep -oE "^\| *${ver}" | grep -oE "$ver" || true)
nmarked=$(printf '%s\n' "$marked" | sed '/^$/d' | wc -l | tr -d ' ')
if [ "$nmarked" -ne 1 ]; then
  echo "$security's supported-versions table marks $nmarked rows '(the latest release)'; it should mark one, $newest" >&2
  bad=1
elif [ "$marked" != "$newest" ]; then
  echo "$security's supported-versions table marks $marked '(the latest release)'; the newest release is $newest" >&2
  bad=1
fi
yes=$(printf '%s\n' "$section" | grep -iE "^\| *${ver}[^|]*\| *[*_]*yes([^a-z]|$)" | grep -oE "^\| *${ver}" | grep -oE "$ver" || true)
if [ "$(printf '%s\n' "$yes" | sed '/^$/d')" != "$newest" ]; then
  echo "$security's supported-versions table: the Supported column should say 'Yes' for $newest only, and says it for: $(printf '%s\n' "$yes" | sed '/^$/d' | paste -sd ' ' - | sed 's/^$/(none)/')" >&2
  bad=1
fi

# 5. One upgrade note per earlier release.
froms=$(printf '%s\n' "$section" | grep -iE '^- \*\*from ' || true)
unparsed=$(printf '%s\n' "$froms" | sed '/^$/d' | grep -vE '^- \*\*[Ff]rom [^*]*\.\*\*' | cut -c1-80 || true)
[ -z "$unparsed" ] || { echo "$security has an upgrade note not in the form '- **From X.Y.Z.**': $unparsed" >&2; bad=1; }
notes=$(printf '%s\n' "$froms" | sed -nE 's/^- \*\*[Ff]rom ([^*]*)\.\*\*.*/\1/p' |
  awk '{ gsub(/,? or |, /, "\n"); print }' || true)
odd=$(printf '%s\n' "$notes" | sed '/^$/d' | grep -vxE "$ver" || true)
[ -z "$odd" ] || { echo "$security has an upgrade note whose 'From' isn't X.Y.Z: $(echo "$odd" | paste -sd ' ' -)" >&2; bad=1; }
if printf '%s\n' "$notes" | grep -qxF "$newest"; then
  echo "$security has an upgrade note 'From $newest', the newest release (there's nothing newer to upgrade to)" >&2
  bad=1
fi
want_all=$want
want=$(printf '%s\n' "$want_all" | grep -vxF "$newest" || true)
compare "$security's upgrade notes ('From X.Y.Z')" "$(printf '%s\n' "$notes" | grep -xE "$ver" | grep -vxF "$newest" || true)"
want=$want_all

loops=$(tr -d '\r' <"$ci" | grep -cE '^[[:space:]]*for want in ' || true)
if [ "$loops" -ne 1 ]; then
  echo "$ci: expected one 'for want in ...' loop (the real-CHANGELOG release-notes check), found $loops" >&2
  bad=1
else
  loop=$(tr -d '\r' <"$ci" | grep -E '^[[:space:]]*for want in ' | sed -E 's/^[[:space:]]*for want in //; s/;[[:space:]]*do.*$//')
  # shellcheck disable=SC2086 # split the loop's word list on purpose
  civ=$(printf '%s\n' $loop)
  odd=$(printf '%s\n' "$civ" | grep -vxE "$ver" | sed '/^$/d' || true)
  [ -z "$odd" ] || { echo "$ci's release-notes loop has a word that isn't X.Y.Z: $(echo "$odd" | paste -sd ' ' -)" >&2; bad=1; }
  compare "$ci's release-notes loop" "$(printf '%s\n' "$civ" | grep -xE "$ver" || true)"
fi

exit "$bad"
