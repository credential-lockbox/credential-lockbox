#!/bin/bash
# handoff.sh — securely pass a secret to your AI agent's machine.
#
# The plaintext never enters the chat: it is encrypted with age (to a classic or post-quantum key) on
# THIS machine and only the ciphertext is pasted in. The matching private
# key (an age identity) lives in a locked-down file on the agent's machine
# and never enters chat.
#
# The plaintext never touches disk in the interactive path, but it does live
# in this shell's memory while the script runs and could in principle be
# swapped out. That is the residual exposure; "shredding" is not claimed.
#
# SETUP: save the recipient printed by agent-setup.sh on the agent's machine
# (one line, age1...) as handoff-<recipient>.age in the same directory as
# this script (for an agent called muse, the default: handoff-muse.age), and
# confirm the fingerprint --fingerprint prints matches the one the agent
# reports for its key. At a rotation, replace that file; this script itself never
# changes. The directory is the one in the path this script was run by, not
# resolved through a symlink: for a symlink ~/bin/handoff.sh, the file goes
# in ~/bin.
#
# Needs age and jq 1.6 or newer on PATH (README.md, "Installing age").
# handoff.sh --check-setup runs them and reports PASS, INFO or FAIL lines.
#
# Usage: handoff.sh --help (the usage() text below is the one copy).
#
# stdout is ONLY the base64 ciphertext; all prompts go to stderr, so
#   handoff.sh secrets.json > blob.txt
# yields a clean blob.
# Under zsh or sh, BASH_SOURCE and compgen don't exist: say so, rather than a
# misleading refusal further down. (First, before options sh may not have.)
[ -n "${BASH_VERSION-}" ] || { echo "handoff.sh: run it with bash (./handoff.sh, or bash handoff.sh)" >&2; exit 1; }
# Leave POSIX mode if bash was started in it (macOS's sh, POSIXLY_CORRECT or
# SHELLOPTS=posix), so the script runs the same either way.
set +o posix
set +x   # SHELLOPTS=xtrace or bash -x would print the secret
set +a   # SHELLOPTS=allexport would export the secret to every command run
set -euo pipefail
# Glob and match behavior a caller's BASHOPTS or SHELLOPTS could change
# (noglob, failglob, nullglob, nocasematch on the payload checks' case
# patterns): this script's own. The rest of a caller's shell (BASH_ENV,
# exported functions) belongs to whoever set it up: run
# `bash -p ./handoff.sh` to ignore them. noclobber (set -C) would make a
# second write to a scratch file fail, keyword (set -k) would take a word
# like a=b anywhere as an assignment, and xpg_echo would make echo read a
# path's backslashes as escapes. (onecmd, set -t, can't be undone here: bash
# exits after the first command.)
set +f
set +C
set +k
shopt -u failglob nullglob dotglob nocaseglob nocasematch extglob xpg_echo 2>/dev/null || true
# A SECRET_JSON exported by the caller would sit in every child's environment:
unset SECRET_JSON blob raw
# No core file: a crash or a Ctrl-\ (SIGQUIT) at the hidden prompt would write
# this shell's or a reader's memory, the secret in it, to disk.
ulimit -c 0 2>/dev/null || true

# Kept equal to consume.py's MAX_KEY_FILE and agent-setup.sh's MAX_KEY_BYTES
# (a recipient file is 63 bytes, or 1,960 for a post-quantum key; the same
# bound keeps the three alike):
MAX_KEY_BYTES=16384
# NAME's length cap: keeps handoff-NAME.age far under any file system's 255-byte name limit.
MAX_NAME=64
# The largest payload, in bytes, handed to age. Twin of consume.py's
# MAX_BLOB_FILE (65536 characters); a change to one changes both:
#   a blob is at most MAX_BLOB_FILE / 4 * 3 = 49152 bytes (base64: 3 bytes in 4 characters)
#   Go age's blob = header + 32 (payload nonce 16 + tag 16) + payload, where the
#     header (version line, recipient stanza, MAC) is 168 bytes for a classic
#     (X25519) recipient and 1627 for a post-quantum one: the larger counts
#   margin for one rage grease stanza (about 200 bytes at most) = 256
#   MAX_PAYLOAD = 49152 - 1627 - 32 - 256 = 47237
# run-test.sh checks this arithmetic against consume.py and a real blob.
MAX_PAYLOAD=47237

# The age key types accepted: the allowlist (DESIGN.md, Key types), kept
# equal to consume.py's KEY_TYPES (and agent-setup.sh's and handoff.ps1's).
# Constants only: nothing here ever comes from the environment, a file or a
# store, and a type not listed (age1tag1..., a plugin) is refused. One row
# per type: name, recipient prefix and length, identity prefix and length,
# stanza type. After each prefix come only characters of the bech32
# alphabet, lowercase in a recipient and uppercase in an identity (listed,
# not a range, so no locale changes them). MAX_KEY_BYTES above stays a
# ceiling of its own. (A length test, not a {1952} repeat: macOS's regex
# library repeats at most 255 times.)
KEY_TYPES='classic age1 62 AGE-SECRET-KEY-1 74 X25519
post-quantum age1pq1 1959 AGE-SECRET-KEY-PQ-1 77 mlkem768x25519'
BECH32_LOWER=qpzry9x8gf2tvdw0s3jn54khce6mua7l
BECH32_UPPER=QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L
RECIPIENT_TYPE=
# --check-setup's note for a classic recipient.
CLASSIC_NOTE="a classic age key: it works, and an agent with age 1.4.0 or newer makes a post-quantum key when it rotates (ROTATION.md)"

# A key's fingerprint, for a person to compare where a whole recipient line
# (1959 characters for a post-quantum one) is too long to: the first 16 bytes
# of SHA-256 of the recipient line, as 8 groups of 4 hex digits (DESIGN.md,
# "Key types"; the app is to show the same). sha256sum, else shasum (macOS);
# with neither working, a line naming this side, which can't match the
# agent's line, so a comparison fails rather than passes.
fingerprint_of() {  # RECIPIENT
  local h
  h=$(printf '%s' "$1" | sha256sum 2>/dev/null) || h=
  if ! [[ "$h" =~ ^[0-9a-f]{64}[[:space:]] ]]; then
    h=$(printf '%s' "$1" | shasum -a 256 2>/dev/null) || h=
  fi
  if [[ "$h" =~ ^[0-9a-f]{64}[[:space:]] ]]; then
    echo "${h:0:4} ${h:4:4} ${h:8:4} ${h:12:4} ${h:16:4} ${h:20:4} ${h:24:4} ${h:28:4}"
  else
    echo "unavailable on your side (no working sha256sum or shasum): compare the whole recipient line, by searching for it, not by eye"
  fi
}

# Prints the KEY_TYPES name of TEXT as a recipient or an identity line, or
# fails if it is neither of a listed type. Its argument only. agent-setup.sh
# has the same function. run-test.sh checks that the KEY_TYPES tables and the
# alphabets are the same; the two functions are not compared, only each one's
# refusals, through its own script's tests.
key_type() {  # recipient|identity TEXT
  local kind=$1 text=$2 row prefix len alpha body IFS
  # One row at a time, split on blanks (no here-document: bash before 5.1
  # backs one with a temporary file).
  IFS=$'\n'
  for row in $KEY_TYPES; do
    IFS=' '
    # shellcheck disable=SC2086 # the row's words, from the constants above
    set -- $row
    IFS=$'\n'
    if [ "$kind" = recipient ]; then
      prefix=$2 len=$3 alpha=$BECH32_LOWER
    else
      prefix=$4 len=$5 alpha=$BECH32_UPPER
    fi
    case "$text" in "$prefix"*) ;; *) continue ;; esac
    [ "${#text}" -eq "$len" ] || continue
    body=${text#"$prefix"}
    case "$body" in ''|*[!"$alpha"]*) continue ;; esac
    printf '%s\n' "$1"
    return 0
  done
  return 1
}


# A path in a message, quoted as the shell would (printf %q), in C: a name with
# a newline or other control character can't pass for a line of output, and
# every byte outside printable ASCII is escaped (\303\251 for an é), so no
# character can hide, reorder or pass for another (in a UTF-8 locale, %q
# leaves a bidi override or a tag character as it is). As agent-setup.sh's qp.
qp() {
  ( LC_ALL=C; printf '%q' "$1" )
}

# A tool's version, for a message: its first line, printable ASCII only, so no
# hidden or control character in it reaches the terminal, and without the
# blanks around it. As consume.py's, without its cap of 40 characters.
version_line() {  # TEXT
  ( LC_ALL=C; v=${1%%$'\n'*}; v=${v//[! -~]/}
    v=${v#"${v%%[! ]*}"}; v=${v%"${v##*[! ]}"}; printf '%s' "$v" )
}

usage() {
  cat >&2 <<'USAGE'
Usage:
  handoff.sh [--to NAME]                 paste or type JSON, then Enter and Ctrl-D
  handoff.sh [--to NAME] FILE            read JSON from FILE
  handoff.sh [--to NAME] --fingerprint   print the agent's recipient and fingerprint, and exit
  handoff.sh [--to NAME] --check-setup   check that age and jq work on this machine
  handoff.sh [--to NAME] --diagnostics   the setup check, as a block to paste into an issue
  handoff.sh --help                      print this usage and exit
NAME (default muse; up to 64 letters, digits, _ and -, not starting with -)
picks the agent's recipient file, handoff-NAME.age, in this script's
directory.
FILE is read as UTF-8. At the prompt, one line can hold about 4 KB on Linux
and 1 KB on macOS: Linux cuts a longer line, and macOS beeps and ignores
the rest of it, Enter and Ctrl-D too (press Ctrl-C). For a long payload, use
a pipe (or FILE, which leaves the payload on disk).
stdout is ONLY the base64 ciphertext; all prompts go to stderr.
USAGE
}
usage_error() { echo "handoff.sh: $1" >&2; usage; exit 2; }

# --- arguments ----------------------------------------------------------
to=muse
to_given=0
mode=encrypt
file_given=0
file=
# Options may come before or after FILE; after --, the next argument is FILE
# even if it starts with -.
while [ $# -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --fingerprint) [ "$mode" = encrypt ] || [ "$mode" = fingerprint ] || usage_error "one mode at a time"
                   mode=fingerprint ;;
    --check-setup) [ "$mode" = encrypt ] || [ "$mode" = check-setup ] || usage_error "one mode at a time"
                   mode=check-setup ;;
    --diagnostics) [ "$mode" = encrypt ] || [ "$mode" = diagnostics ] || usage_error "one mode at a time"
                   mode=diagnostics ;;
    --to=*) usage_error "write --to NAME, with a space" ;;
    --to)
      # The next word is the NAME; a long option there is a NAME left out.
      [ $# -ge 2 ] || usage_error "--to needs a NAME"
      case "$2" in --*) usage_error "--to needs a NAME" ;; esac
      [ "$to_given" = 0 ] || usage_error "--to given more than once"
      to=$2; to_given=1; shift ;;
    --)
      shift
      [ $# -le 1 ] || usage_error "at most one FILE"
      if [ $# -eq 1 ]; then
        [ "$file_given" = 0 ] || usage_error "at most one FILE"
        file=$1; file_given=1; shift
      fi
      break ;;
    -?*) usage_error "unknown option $(qp "$1")" ;;
    *)
      [ "$file_given" = 0 ] || usage_error "at most one FILE"
      file=$1; file_given=1 ;;
  esac
  shift
done
[ "$mode" = encrypt ] || [ "$file_given" = 0 ] || usage_error "--$mode takes no FILE"

# The name becomes part of a file name: plain ASCII letters, digits, _ and -
# only (listed, not ranges, which can match more in some locales), so it
# can't name another directory; not starting with -, so it never reads as an
# option.
case "$to" in
  -*) usage_error "--to NAME can't start with - (got $(qp "$to"))" ;;
  ''|*[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-]*)
    usage_error "--to NAME takes only letters, digits, _ and - (got $(qp "$to"))" ;;
esac
[ "${#to}" -le "$MAX_NAME" ] || usage_error "--to NAME is at most $MAX_NAME characters"

# --- the tools: refused here, before any prompt or file is read -------------
# age encrypts; jq checks the payload's shape (a refusal, not a warning: a
# payload that fails the consume side's checks should fail here, where the
# human can see why). Both come first, ahead of the recipient file.
if [ "$mode" = encrypt ]; then
  command -v jq >/dev/null 2>&1 \
    || { echo "handoff.sh: jq not found. Install jq 1.6 or newer (README.md, Installing age, lists it beside age)" >&2; exit 1; }
  jq_version=$(jq --version 2>/dev/null) || jq_version=
  jq_version=$(version_line "$jq_version")
  jq_re='^jq-([0-9]+)\.([0-9]+)'
  if [[ "$jq_version" =~ $jq_re ]] \
     && { [ "${BASH_REMATCH[1]}" -gt 1 ] || { [ "${BASH_REMATCH[1]}" -eq 1 ] && [ "${BASH_REMATCH[2]}" -ge 6 ]; }; }; then
    :
  else
    echo "handoff.sh: jq 1.6 or newer is required; found ${jq_version:-no version output}. Install a newer jq (README.md, Installing age, lists it beside age)" >&2
    exit 1
  fi
fi
age_version="(not run)"
if [ "$mode" != check-setup ] && [ "$mode" != diagnostics ]; then   # these report a missing age themselves
  command -v age >/dev/null 2>&1 \
    || { echo "handoff.sh: age not found. Install it (README.md, Installing age)" >&2; exit 1; }
  # Read once, for the messages when age fails. Every age run gets an
  # environment of only PATH (never AGE_PASSPHRASE, AGEDEBUG and the like).
  age_version=$(env -i PATH="${PATH-}" age --version 2>/dev/null | head -n 1) || age_version=
  age_version=$(version_line "$age_version")
  [ -n "$age_version" ] || age_version="(version unknown)"
fi

# --- --check-setup: prove the tools work on this machine, by running them -----
# One line per check on stdout (PASS, INFO or FAIL, a name, a detail), nothing
# else there; exit 0 unless a line is FAIL. No version floor is compared for
# age: it is run. The round trip uses a throwaway identity in a private
# temporary directory, removed on every exit. No prompt, no stdin, no real key.
cs_failed=0
cs_tmp=
cs_out() {  # STATUS NAME DETAIL
  local d=${3//$'\n'/ }
  printf '%s %s: %s\n' "$1" "$2" "$d"
  [ "$1" != FAIL ] || cs_failed=1
}
# consume.py's check_age_header, as an awk routine: a binary age file for
# exactly one recipient of a KEY_TYPES type (other stanzas only "*-grease").
# Prints the reason and nothing else when the file is refused; prints nothing
# when it's fine.
cs_header() {  # FILE
  local stanzas
  stanzas=" $(printf '%s\n' "$KEY_TYPES" | LC_ALL=C awk '{ printf "%s ", $6 }')"
  LC_ALL=C awk -v stanzas="$stanzas" '
    function bad(m) { print m; stop = 1; exit }
    NR == 1 {
      if ($0 == "-----BEGIN AGE ENCRYPTED FILE-----") bad("armored (ASCII) age text, not the binary format")
      if ($0 != "age-encryption.org/v1") bad("not a binary age file")
      next
    }
    $0 == "---" || substr($0, 1, 4) == "--- " { done = 1; exit }
    substr($0, 1, 3) == "-> " {
      in_stanza = 1
      kind = substr($0, 4)
      i = index(kind, " ")
      if (i) kind = substr(kind, 1, i - 1)
      if (index(stanzas, " " kind " ")) x++
      else if (substr(kind, length(kind) - 6) != "-grease") bad("a recipient kind other than classic (X25519) or post-quantum")
      next
    }
    !in_stanza { bad("the header is malformed") }
    END {
      if (stop) exit
      if (!done) print "the header has no end line"
      else if (x != 1) print "expected exactly one recipient stanza, found " (x + 0)
    }' "$1"
}
check_setup() {
  local p v rc blob rcpt="" rt="" hdr="" b64="" payload jq_re have_age=0 have_keygen=0 have_jq=0
  local probe_rc=1 probe_info=0 probe_msg="" probe_rcpt=""
  set +e
  cs_out PASS bash "$BASH_VERSION"
  # The traps first, so no signal can fall between the folder and its cleanup.
  trap '[ -z "$cs_tmp" ] || rm -rf "$cs_tmp"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM HUP
  cs_tmp=$(mktemp -d "${TMPDIR:-/tmp}/handoff-check.XXXXXX" 2>/dev/null) && [ -d "$cs_tmp" ] \
    || { cs_tmp=; cs_out FAIL tempdir "cannot make a private temporary directory (check TMPDIR)"; exit 1; }
  chmod 700 "$cs_tmp"

  # age: found, and it runs.
  if p=$(command -v age 2>/dev/null) && [ -n "$p" ]; then
    if v=$(env -i PATH="${PATH-}" age --version </dev/null 2>/dev/null | head -n 1) && v=$(version_line "$v") && [ -n "$v" ]; then
      cs_out PASS age "$v"; have_age=1
    else
      cs_out FAIL age "found at $(qp "$p"), but 'age --version' did not run; reinstall age (README.md, Installing age)"
    fi
  else
    cs_out FAIL age "not found on PATH; install it (README.md, Installing age)"
  fi

  # age-keygen: the user side never needs it, so a missing one is INFO.
  if p=$(command -v age-keygen 2>/dev/null) && [ -n "$p" ]; then
    if env -i PATH="${PATH-}" age-keygen -o "$cs_tmp/id.txt" </dev/null >/dev/null 2>&1 && [ -s "$cs_tmp/id.txt" ]; then
      v=$(env -i PATH="${PATH-}" age-keygen --version </dev/null 2>/dev/null | head -n 1)
      v=$(version_line "$v")
      cs_out PASS age-keygen "${v:-made a throwaway identity}"; have_keygen=1
    else
      cs_out FAIL age-keygen "found at $(qp "$p"), but it did not make an identity; reinstall age"
    fi
  else
    cs_out INFO age-keygen "not found; this side never needs it. The round trip below is encrypt-only (decrypt skipped)"
  fi

  # jq 1.6 or newer, and --rawfile.
  payload='{"svc":"check","password":"pässwörd-ü-日本"}'
  if command -v jq >/dev/null 2>&1; then
    v=$(jq --version </dev/null 2>/dev/null) || v=
    v=$(version_line "$v")
    jq_re='^jq-([0-9]+)\.([0-9]+)'
    if [[ "$v" =~ $jq_re ]] \
       && { [ "${BASH_REMATCH[1]}" -gt 1 ] || { [ "${BASH_REMATCH[1]}" -eq 1 ] && [ "${BASH_REMATCH[2]}" -ge 6 ]; }; }; then
      cs_out PASS jq "$v"; have_jq=1
    else
      cs_out FAIL jq "jq 1.6 or newer is required; found ${v:-no version output}. Install a newer jq (README.md, Installing age)"
    fi
  else
    cs_out FAIL jq "not found. Install jq 1.6 or newer (README.md, Installing age)"
  fi
  if [ "$have_jq" = 1 ]; then
    printf '%s' "$payload" >"$cs_tmp/payload"
    if jq -j -n --rawfile p "$cs_tmp/payload" '$p' </dev/null >"$cs_tmp/jq-out" 2>/dev/null && cmp -s "$cs_tmp/payload" "$cs_tmp/jq-out"; then
      cs_out PASS "jq rawfile" "--rawfile reads a file's bytes unchanged"
    else
      cs_out FAIL "jq rawfile" "this jq's --rawfile did not return the file's bytes; install a current jq"
    fi
  fi

  # The saved recipient file, probed with this script's own --fingerprint (so
  # the one recipient check is the one the encrypt path runs).
  if [ "$nopath" = 1 ]; then
    probe_msg="no script path to find the recipient file beside; save handoff.sh to a file and run that file"
    probe_info=1
  elif [ ! -e "$keyfile" ] && [ ! -L "$keyfile" ]; then
    probe_msg="no $(qp "$keyfile") yet; save the agent's recipient there (SETUP.md, setup step 3)"
    probe_info=1
  else
    # With age: this script's own --fingerprint, in a clean environment (the
    # whole recipient check). Without: the file and its shape alone, read by
    # the same function in a subshell (the checksum needs age).
    if [ "$have_age" = 1 ]; then
      v=$(env -i PATH="${PATH-}" "$BASH" "$src" --fingerprint --to "$to" </dev/null 2>"$cs_tmp/probe-err")
    else
      v=$( (load_recipient && printf 'recipient: %s\n' "$RECIPIENT") </dev/null 2>"$cs_tmp/probe-err")
    fi
    probe_rc=$?
    probe_rcpt=$(printf '%s\n' "$v" | sed -n 's/^recipient: //p')
    probe_msg=$(head -n 1 "$cs_tmp/probe-err" 2>/dev/null)
    probe_msg=${probe_msg#handoff.sh: }
  fi

  # The round trip. With age-keygen: a throwaway recipient, encrypt as
  # handoff.sh does, decrypt with age -d -i. Without it: encrypt to the saved
  # recipient, and check the blob only.
  if [ "$have_age" = 1 ]; then
    if [ "$have_keygen" = 1 ]; then
      rcpt=$(env -i PATH="${PATH-}" age-keygen -y "$cs_tmp/id.txt" </dev/null 2>/dev/null)
      key_type recipient "$rcpt" >/dev/null || { rcpt=""; rt="FAIL|age-keygen -y did not print a recipient for the throwaway identity"; }
    elif [ "$probe_rc" = 0 ] && [ -n "$probe_rcpt" ]; then
      rcpt=$probe_rcpt
    else
      rt="INFO|skipped: with no age-keygen there is no throwaway recipient, and no usable recipient file to encrypt to"
    fi
    if [ -n "$rcpt" ]; then
      # The same command handoff.sh runs.
      blob=$(printf '%s' "$payload" | env -i PATH="${PATH-}" age -r "$rcpt" 2>/dev/null | base64 | tr -d '\n')
      rc=$?
      if [ "$rc" -ne 0 ] || [ -z "$blob" ]; then
        rt="FAIL|age failed to encrypt to the recipient"
      else
        # base64: decodes (GNU and BSD spellings) and re-encodes to the same text.
        if printf '%s' "$blob" | base64 -d >"$cs_tmp/blob.bin" 2>/dev/null || printf '%s' "$blob" | base64 -D >"$cs_tmp/blob.bin" 2>/dev/null; then
          if [ "$(base64 <"$cs_tmp/blob.bin" | tr -d '\n')" = "$blob" ]; then
            b64="PASS|the blob decodes and re-encodes to itself ($(wc -c <"$cs_tmp/blob.bin" | tr -d ' ') bytes)"
          else
            b64="FAIL|base64 does not round-trip the blob here"
          fi
        else
          : >"$cs_tmp/blob.bin"
          b64="FAIL|this base64 cannot decode the blob"
        fi
        v=$(cs_header "$cs_tmp/blob.bin")
        if [ -z "$v" ]; then hdr="PASS|exactly one recipient stanza"; else hdr="FAIL|$v"; fi
        if [ "$have_keygen" = 1 ]; then
          printf '%s' "$payload" >"$cs_tmp/expected"
          if env -i PATH="${PATH-}" age -d -i "$cs_tmp/id.txt" <"$cs_tmp/blob.bin" >"$cs_tmp/decrypted" 2>/dev/null; then
            if cmp -s "$cs_tmp/expected" "$cs_tmp/decrypted"; then
              rt="PASS|encrypted and decrypted $(wc -c <"$cs_tmp/expected" | tr -d ' ') bytes of UTF-8, unchanged"
            else
              rt="FAIL|the decrypted bytes differ from what was encrypted"
            fi
          else
            rt="FAIL|age could not decrypt what it had just encrypted"
          fi
        else
          rt="INFO|encrypt-only: decrypt skipped (no age-keygen here, so no throwaway key); the blob's header and base64 are checked"
        fi
      fi
    fi
    [ -z "$rt" ] || cs_out "${rt%%|*}" "round trip" "${rt#*|}"
    [ -z "$hdr" ] || cs_out "${hdr%%|*}" header "${hdr#*|}"
    [ -z "$b64" ] || cs_out "${b64%%|*}" base64 "${b64#*|}"
  fi

  # The recipient file, if it's saved.
  if [ "$probe_rc" = 0 ] && [ "$have_age" = 0 ]; then
    cs_out INFO recipient "$(qp "$keyfile") has the shape of a $(key_type recipient "$probe_rcpt") age recipient; its checksum is not checked (no age)"
  elif [ "$probe_rc" = 0 ]; then
    cs_out PASS recipient "$(qp "$keyfile") is a valid $(key_type recipient "$probe_rcpt") age recipient"
    [ "$(key_type recipient "$probe_rcpt")" != classic ] || cs_out INFO "key type" "$CLASSIC_NOTE"
  elif [ "$probe_info" = 1 ]; then
    cs_out INFO recipient "$probe_msg"
  else
    cs_out FAIL recipient "${probe_msg:-the recipient check failed}"
  fi
  exit "$cs_failed"
}

# --- the agent's recipient, from handoff-NAME.age beside this script --------
# The recipient is public: what matters is that it's the agent's (the user
# compares it with what the agent reports) and that it's the only recipient
# this script can use. There's none in the script and no fallback: without a
# usable recipient file, nothing is encrypted.
src=${BASH_SOURCE[0]-}
# Fed on stdin or through bash -c, the script has no path, so no directory to
# find the file in (and the working directory isn't a stand-in for it).
nopath=0
no_path() {
  # --check-setup says so on its recipient line instead of stopping.
  if [ "$mode" = check-setup ]; then nopath=1; return 0; fi
  echo "handoff.sh: save handoff.sh to a file and run that file: its recipient file is found beside it" >&2; exit 1
}
[ -n "$src" ] || no_path
case "$src" in
  */*) dir=${src%/*}; [ -n "$dir" ] || dir=/ ;;
  *) dir=. ;;
esac
case "$dir" in /*|.|./*) ;; *) dir=./$dir ;; esac   # shown as a path, never like an option
# Run as bash <(cat handoff.sh) or bash /dev/stdin, the path is a descriptor's,
# and its directory isn't where the user keeps the file. Compared after
# resolving, so //dev/fd or /dev/./fd is caught too.
cdir=$(cd -P -- "$dir" 2>/dev/null && pwd -P) || cdir=
while case "$cdir" in //*) true ;; *) false ;; esac; do cdir=${cdir#/}; done   # bash keeps a leading //
case "$cdir" in /dev|/dev/fd|/proc/*/fd) no_path ;; esac
keyfile=${dir%/}/handoff-$to.age

no_key() { echo "handoff.sh: $1" >&2; exit 1; }
# The recipient file must be one no other account can change: whoever can
# write it can put their own recipient there. Owned by this user or root, and
# writable by neither its group nor others. One exception: Ubuntu and Debian
# save files group-writable by default (umask 002), the group being the user's
# own, so a group with the user's name and nobody else in it is fine: no other
# member, and no other account with it as its primary group (which the member
# list leaves out; a directory service that doesn't list its accounts can hide
# one). Not with an access control list (ls's +), where the group's w can be
# another account's, nor with BusyBox's or Toybox's ls, which shows no +. On
# macOS a list is apart from the mode bits, so it's read
# too (/bin/ls: another ls first on PATH has no -e). ls -n, because it's POSIX
# and reads the mode and owner at once. Not on Windows (Git Bash), where the
# mode and owner shown aren't the real access; handoff.ps1 has no such check
# either.
check_recipient_owner() {
  local perms uid gid rest me line name members own os acl others
  os=$(uname -s 2>/dev/null) || os=
  case "$os" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac
  own="keep handoff.sh in a folder only you can write, remove any old handoff-$to.age (rm: saving over it keeps its owner), save the agent's recipient there again, then compare the fingerprint --fingerprint prints with the one the agent reports"
  # shellcheck disable=SC2012  # only the fields before the name are read
  rest=$(LC_ALL=C ls -ldn -- "$keyfile" 2>/dev/null | LC_ALL=C awk 'NR == 1 { print $1 " " $3 " " $4 }') || rest=
  perms=${rest%% *}; gid=${rest##* }; uid=${rest#* }; uid=${uid%% *}
  me=$(id -u 2>/dev/null) || me=
  case "$uid" in ''|*[!0123456789-]*) me= ;; esac
  [ -n "$me" ] || no_key "cannot tell who owns $(qp "$keyfile"): check that ls and id work here"
  [ "$uid" = "$me" ] || [ "$uid" = 0 ] \
    || no_key "$(qp "$keyfile") is owned by another account (uid $uid), which could change the recipient: $own"
  if [ "$os" = Darwin ]; then
    # shellcheck disable=SC2012  # the list's lines, after the file's own
    acl=$(LC_ALL=C /bin/ls -lde -- "$keyfile" 2>/dev/null | LC_ALL=C awk 'NR > 1 && / allow (.*,)?(write|append|writesecurity|chown)(,|$)/ { n++ } END { print n + 0 }') || acl=
    [ -n "$acl" ] || no_key "cannot read the access control list of $(qp "$keyfile"): check that /bin/ls works here"
    [ "$acl" = 0 ] \
      || no_key "$(qp "$keyfile") has an access control list that lets an account change it: remove the list (in its folder, run chmod -N handoff-$to.age), then compare the fingerprint --fingerprint prints with the one the agent reports, in case the file was changed"
  fi
  case "$perms" in
    ?????w??[!w]*) ;;        # the group can write it: whose group, below
    ?????[!w]??[!w]*) return 0 ;;
    *) gid= ;;               # others can
  esac
  case "$perms" in *+) gid= ;; esac
  # shellcheck disable=SC2012  # its help text, not a listing
  case "$(LC_ALL=C ls --help 2>&1 | head -n 1)" in BusyBox*|Toybox*) gid= ;; esac
  if [ -n "$gid" ] && line=$(getent group "$gid" 2>/dev/null) \
     && others=$(getent passwd 2>/dev/null | LC_ALL=C awk -F: -v g="$gid" -v u="$me" '$4 == g && $3 != u { n++ } END { print n + 0 }'); then
    name=${line%%:*}; members=${line##*:}
    if [ "$others" = 0 ] && [ "$name" = "$(id -un 2>/dev/null)" ] && { [ -z "$members" ] || [ "$members" = "$name" ]; }; then return 0; fi
  fi
  [ "$uid" = "$me" ] \
    || no_key "$(qp "$keyfile") can be changed by other accounts on this computer ($perms): $own"
  no_key "$(qp "$keyfile") can be changed by other accounts on this computer ($perms): remove their access (in its folder, run chmod go-w handoff-$to.age), then compare the fingerprint --fingerprint prints with the one the agent reports, in case the file was changed. If chmod makes no difference (a Windows drive in WSL: use your Linux home folder instead), $own"
}
# The recipient file: found, read, and its shape checked. Sets RECIPIENT;
# a refusal is no_key (exit 1). --check-setup runs it in a subshell when
# there is no age to ask about the checksum.
load_recipient() {
  # A symlink is refused, resolving or not: whoever can repoint it changes the
  # recipient without touching the file the user checked.
  if [ -L "$keyfile" ]; then
    # The remedy says to remove the link first: saving "there" (> or cp)
    # writes through it to its target and leaves the link in place.
    [ -e "$keyfile" ] || no_key "$(qp "$keyfile") is a symlink that doesn't resolve to a file: remove the link itself (rm), then save the agent's recipient there as a plain file"
    no_key "$(qp "$keyfile") is a symlink: remove the link itself (rm, which leaves its target alone), then save the agent's recipient there as a plain file (a link can be repointed without its target changing)"
  fi
  if [ ! -e "$keyfile" ]; then
    # A near miss beside it is named, from a short allow-list only: a _ or . in
    # place of the -, another case (handoff_muse.age, handoff-Muse.age), or an
    # editor's extra extension (handoff-muse.age.txt, handoff-muse.age.age). Anything
    # else, such as a kept old file (handoff-muse.age.old, .2025-06-01), isn't
    # offered, and the hint asks for a check, never a rename on its own.
    near=
    restore=$(shopt -p nullglob nocaseglob || true)
    shopt -s nullglob nocaseglob
    for f in "${dir%/}"/handoff[-_.]"$to".age "${dir%/}"/handoff[-_.]"$to".age.txt "${dir%/}"/handoff[-_.]"$to".age.age; do
      # ASCII names only: in a UTF-8 locale bash folds case with towlower, so
      # a look-alike such as the KELVIN SIGN would pass for k.
      case "${f##*/}" in *[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-]*) continue ;; esac
      if [ "$f" != "$keyfile" ] && [ -f "$f" ] && [ ! -L "$f" ]; then near=${f##*/}; break; fi
    done
    eval "$restore"
    lc() { printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]'; }
    # The NAME in the near miss's own spelling: handoff and its separator off
    # the front, the .age (and an editor's extra extension) off the end.
    nm=${near:8}
    case "$(lc "$nm")" in
      *.age.txt|*.age.age) nm=${nm:0:${#nm}-8} ;;
      *.age) nm=${nm:0:${#nm}-4} ;;
    esac
    # For a NAME given with --to (other than the default) whose case differs
    # from the file's: the remedy keeps the file's own NAME, which --to then
    # names. With no --to, or --to naming the default, the rename below to the
    # default name is the one a run with no --to needs (a "did you mean --to
    # Muse" would have the user add --to to every run).
    if [ -n "$near" ] && [ "$nm" != "$to" ] && [ "$to_given" = 1 ] && [ "$to" != muse ]; then
      # Only NAME's case differs (--to Muse, with handoff-muse.age there): the
      # remedy is the other --to, not a rename the default run would then miss.
      [ "$near" != "handoff-$nm.age" ] \
        || no_key "no recipient file for '$to': $(qp "$keyfile") doesn't exist, but $(qp "$near") does. Names are case-sensitive: did you mean --to $nm?"
      # The case and something else differ (handoff_muse.age for --to Muse).
      no_key "no recipient file for '$to': $(qp "$keyfile") doesn't exist, but $(qp "$near") does. If that file is the agent's current recipient, rename it to handoff-$nm.age and run with --to $nm (names are case-sensitive), then compare the fingerprint --fingerprint prints with the one the agent reports"
    fi
    [ -z "$near" ] || no_key "no recipient file for '$to': $(qp "$keyfile") doesn't exist, but $(qp "$near") does. If that file is the agent's current recipient, rename it to handoff-$to.age, then compare the fingerprint --fingerprint prints with the one the agent reports"
    # A 0.1.0 install: the RSA public key is beside it, the age recipient isn't.
    if [ -f "${dir%/}/handoff-$to.pem" ]; then
      no_key "found handoff-$to.pem but no $(qp "$keyfile"). Version 0.2.0 uses age, not RSA keys: ask your agent for its recipient (agent-setup.sh --fingerprint prints it) and save it as handoff-$to.age beside handoff.sh"
    fi
    no_key "no recipient file for '$to': $(qp "$keyfile") doesn't exist. Save the agent's recipient there (SETUP.md, setup step 3), or name another agent with --to NAME"
  fi
  [ -f "$keyfile" ] || no_key "$(qp "$keyfile") is not a regular file"
  check_recipient_owner
  # One bounded read, and the size checked on what was read: a file swapped
  # after the check above can't bring back an unbounded read.
  # (The x keeps $(...) from dropping trailing newlines before they're counted,
  # and NULs, which $(...) would drop too, are counted as another byte.)
  raw=$( { LC_ALL=C head -c "$((MAX_KEY_BYTES + 1))" -- "$keyfile" | LC_ALL=C tr '\000' '\001' && printf x; } 2>/dev/null ) || no_key "cannot read $(qp "$keyfile")"
  size=$(( $(printf '%s' "$raw" | LC_ALL=C wc -c) - 1 ))
  [ "$size" -le "$MAX_KEY_BYTES" ] || no_key "$(qp "$keyfile") is over $MAX_KEY_BYTES bytes; not a recipient file"
  RECIPIENT=${raw%x}
  case "$RECIPIENT" in   # matched in place: a pipe to head -c 2 could break the writer's pipe
    $'\xff\xfe'*|$'\xfe\xff'*) no_key "$(qp "$keyfile") is saved as UTF-16: save it as UTF-8 or plain text" ;;
  esac
  RECIPIENT=${RECIPIENT#$'\xef\xbb\xbf'}   # a UTF-8 byte-order mark, as some Windows editors save
  # A copy saved on Windows or by an editor, or copied from an indented block,
  # can carry CRLF line endings, leading or trailing blanks or blank lines: drop
  # them before the checks. In C, by bytes: BSD tr and sed (macOS) stop at a
  # byte sequence that isn't valid in a UTF-8 locale.
  RECIPIENT=$(printf '%s\n' "$RECIPIENT" | LC_ALL=C tr -d '\r' | LC_ALL=C sed 's/^[[:blank:]]*//;s/[[:blank:]]*$//' | LC_ALL=C grep -v '^$' || true)
  # Copied with more than the recipient: the "recipient: " agent-setup.sh
  # prints before it, or quotes or backticks around it. Said in the refusals
  # below (the file is the user's to fix; nothing is stripped).
  extra=
  case "$RECIPIENT" in
    *[Rr]ecipient:*|*\"*|*\'*|*\`*|*$'\xe2\x80\x98'*|*$'\xe2\x80\x99'*|*$'\xe2\x80\x9c'*|*$'\xe2\x80\x9d'*) extra=". Keep only the age1... text, without \"recipient:\", quotes or backticks" ;;
  esac
  # An identity (private key) here means it left the agent's machine.
  if printf '%s\n' "$RECIPIENT" | LC_ALL=C grep -q -e '^AGE-SECRET-KEY-' -e '^AGE-PLUGIN-'; then
    no_key "$(qp "$keyfile") holds a private key. Only the agent's recipient (age1...) belongs here: delete this file now. If it's the agent's identity, it has left the agent's machine: treat it as leaked (README.md, Rotation, and compromise)"
  fi
  case "$RECIPIENT" in
    ''|*$'\n'*) no_key "$(qp "$keyfile") must hold exactly one age recipient line (age1...), as agent-setup.sh prints it$extra" ;;
  esac
  # A recipient of a KEY_TYPES type exactly: classic (age1 and 58 more
  # lowercase characters, 62 in all) or post-quantum (age1pq1..., 1959). That
  # refuses age1tag1... and every plugin recipient, which also begin age1.
  RECIPIENT_TYPE=$(key_type recipient "$RECIPIENT") \
    || no_key "$(qp "$keyfile") is not an age recipient of a type handoff.sh accepts (classic: age1 and 58 more lowercase characters; post-quantum: age1pq1 and 1952 more), as agent-setup.sh prints it$extra"
}
[ "$mode" != check-setup ] || check_setup

# --- --diagnostics: the setup check, as a block to paste into an issue --------
# This script's sha256 (a release's SHA256SUMS names it), the platform, and the
# setup check's lines, run by this same file. Nothing in it names the user or
# the key: the check prints no recipient or fingerprint, and the home folder
# (as is, and as qp shows it) becomes ~ and a path segment that is the user's
# name becomes <user>. Nothing is sent: the user reads it and pastes it.
diag_sub() {  # TEXT FROM TO: TEXT with FROM replaced by TO where FROM ends a
  # folder name: a /, a quote, a space or the end follows it. (Not ${l//...}:
  # /home/al is no part of /home/alice, and bash 3.2 matches nothing with a
  # quoted pattern that holds a /.)
  local s=$1 from=$2 to=$3 out='' c
  while :; do
    case "$s" in *"$from"*) ;; *) break ;; esac
    out=$out${s%%"$from"*}
    s=${s#*"$from"}
    c=${s:0:1}
    case "$c" in '' | / | "'" | ' ') out=$out$to ;; *) out=$out$from ;; esac
  done
  printf '%s' "$out$s"
}
diag_unwrap() {  # TEXT: qp's form of TEXT without a $'...' around it, as it
  # appears inside a longer path that qp shows
  local q
  q=$(qp "$1")
  case "$q" in "\$'"*"'") q=${q#"\$'"}; q=${q%"'"} ;; esac
  printf '%s' "$q"
}
diag_redact() {  # LINE
  local l=$1 h u
  # The home folder, as itself and as qp shows it, becomes ~.
  h=${HOME-}
  if [ -n "$h" ] && [ "$h" != / ]; then
    h=${h%/}
    l=$(diag_sub "$l" "$(diag_unwrap "$h")" "~")
    l=$(diag_sub "$l" "$h" "~")
  fi
  # A folder named for the user, as itself and as qp shows it, becomes <user>.
  u=${USER:-${LOGNAME-}}
  if [ -n "$u" ]; then
    l=$(diag_sub "$l" "/$(diag_unwrap "$u")" "/<user>")
    l=$(diag_sub "$l" "/$u" "/<user>")
  fi
  printf '%s\n' "$l"
}
if [ "$mode" = diagnostics ]; then
  # The check's status is the block's: a FAIL still prints the block.
  d_rc=0
  d_out=$("$BASH" "$src" --check-setup --to "$to" </dev/null 2>&1) || d_rc=$?
  d_sum=$(sha256sum <"$src" 2>/dev/null) || d_sum=
  [[ "$d_sum" =~ ^[0-9a-f]{64}[[:space:]] ]] || { d_sum=$(shasum -a 256 <"$src" 2>/dev/null) || d_sum=; }
  if [[ "$d_sum" =~ ^[0-9a-f]{64}[[:space:]] ]]; then d_sum="sha256 ${d_sum:0:64}"; else d_sum="sha256 unavailable (no working sha256sum or shasum)"; fi
  d_os=$(version_line "$(uname -srm 2>/dev/null)")
  if [ "$(uname -s 2>/dev/null)" = Darwin ] && d_mac=$(sw_vers -productVersion 2>/dev/null); then
    d_os="macOS $(version_line "$d_mac") ($(version_line "$(uname -m 2>/dev/null)"))"
  fi
  echo "----- handoff.sh diagnostics: read every line, then paste the whole block into the issue -----"
  echo "script: handoff.sh, $d_sum"
  echo "platform: ${d_os:-unknown}"
  # A pipe, not a here-string: bash before 5.1 backs one with a temporary file.
  printf '%s\n' "$d_out" | while IFS= read -r d_line; do
    diag_redact "$d_line"
  done
  echo "----- end of diagnostics -----"
  exit "$d_rc"
fi
load_recipient
# The bech32 checksum: age itself rejects a recipient that fails it. Asked
# now, on nothing, so a mistyped file is refused before the secret is typed.
if ! env -i PATH="${PATH-}" age -r "$RECIPIENT" </dev/null >/dev/null 2>&1; then
  # age before 1.3.0 knows no post-quantum recipient at all.
  [ "$RECIPIENT_TYPE" != post-quantum ] \
    || no_key "$(qp "$keyfile") holds a post-quantum recipient, and age $age_version did not accept it: post-quantum keys need age 1.3.0 or newer (README.md, Installing age). If this age is that new, check the file for a typo and copy it again from the agent"
  no_key "$(qp "$keyfile") is not a valid age recipient: age $age_version did not accept it. Check the file for a typo and copy it again from the agent, or check that age itself runs (age --version)"
fi

if [ "$mode" = fingerprint ]; then
  echo "key file: $(qp "$keyfile")" >&2
  echo "recipient: $RECIPIENT"
  echo "fingerprint: $(fingerprint_of "$RECIPIENT")"
  exit 0
fi
# A classic key still works; the move is the agent's, so this only says so.
[ "$RECIPIENT_TYPE" != classic ] || echo "handoff.sh: note: $(qp "$keyfile") is a classic age key. An agent with age 1.4.0 or newer makes a post-quantum key when it rotates: see ROTATION.md" >&2

# --- read the secret --------------------------------------------------
# Single-line `read` is unsafe here: pasting multi-line JSON would leave the
# extra lines in the terminal input buffer, where the interactive shell would
# EXECUTE them after the script exits (password in shell + history, invisible
# because echo is off). So: file argument, or read everything up to Ctrl-D.
#
# At a terminal this uses `stty -echo` + `cat`, not `read -d ''`: bash puts
# the terminal in character mode for `read -d ''`, where Ctrl-D is just
# another byte and the script would wait forever.
#
# Every read maps a NUL byte to \001 before the $(...): a substitution drops
# NULs (with only a warning), so a raw NUL, a NUL between tokens or a BOM-less
# UTF-16 file would otherwise be encrypted shortened. \001 is a control byte,
# which no JSON text holds raw: the check after the read refuses it.
#
# Every read is bounded: READ_CAP bytes and one more, so an endless FILE
# (/dev/zero) or pipe ends, and nothing larger reaches the pattern work below,
# whose time grows with the square of the input. The cap leaves room for what
# is dropped before the count: a byte-order mark and trailing line feeds. The
# x keeps $(...) from dropping trailing line feeds before they're counted; the
# printf after it drops them, as a plain $(...) read did.
READ_CAP=$((MAX_PAYLOAD + 4096))
too_big() {  # SIZE-TEXT
  echo "handoff.sh: payload is $1 bytes; the most handoff.sh sends is ${MAX_PAYLOAD} bytes." >&2
  echo "Shorten the JSON. (Larger payloads need a larger limit on both sides;" >&2
  echo "see README.md.)" >&2
  exit 1
}
read_capped() { LC_ALL=C head -c "$((READ_CAP + 1))" | LC_ALL=C tr '\000' '\001'; printf x; }
over_cap() { [ "$(( $(printf '%s' "$raw" | LC_ALL=C wc -c) - 1 ))" -gt "$READ_CAP" ]; }
from_tty=0
if [ "$file_given" = 1 ]; then
  [ ! -d "$file" ] || { echo "handoff.sh: $(qp "$file") is a directory, not a payload file" >&2; exit 1; }
  [ -r "$file" ] || { echo "handoff.sh: cannot read $(qp "$file")" >&2; exit 1; }
  raw=$(read_capped <"$file")   # note: plaintext is already on disk in this path
elif [ -t 0 ]; then
  {
    echo "Paste or type the JSON, then press Enter and Ctrl-D."
    echo 'Example: {"svc": "example", "username": "u", "password": "p"}  or  {"svc": "example", "api_key_id": "k", "api_key_secret": "s"}'
    echo "(input is hidden and is not written to shell history)"
    # Said before the paste: on macOS a line past 1 KB can't be ended at all
    # (the kernel drops every later byte, Enter and Ctrl-D too), so no
    # message after the read could reach the user.
    echo "(one line can hold about 4 KB, 1 KB on macOS: for a longer one, such as a private_key on one line, press Ctrl-C and use a pipe or a FILE)"
  } >&2
  tty_saved=$(stty -g)
  trap 'stty "$tty_saved"' EXIT          # always give the terminal its echo back
  trap 'exit 130' INT TERM
  stty -echo
  raw=$(read_capped)
  # Over the cap, the rest of a paste is still in the terminal's input, where
  # the shell would run it after this script exits: read it to the Ctrl-D and
  # drop it, with echo still off.
  if over_cap; then LC_ALL=C cat >/dev/null || true; fi
  stty "$tty_saved"
  trap - EXIT INT TERM
  echo >&2
  from_tty=1
else
  raw=$(read_capped)   # piped input: no terminal to manage
fi
if over_cap; then raw=; too_big "over $READ_CAP"; fi
SECRET_JSON=$(printf '%s' "${raw%x}")
raw=

# --- validate ---------------------------------------------------------
# The refusal for a payload that isn't the JSON object asked for, with a hint
# for the likeliest causes it can see (fixed text, nothing from the payload).
bad_json() {
  echo "handoff.sh: input must be a single JSON object with a string \"svc\" and string values only, aborting" >&2
  case "$SECRET_JSON" in
    $'\xef\xbb\xbf'*) echo "handoff.sh: it starts with a second byte-order mark (U+FEFF): save the file as UTF-8 without them" >&2 ;;
  esac
  case "$SECRET_JSON" in
    *$'\xe2\x80\x98'*|*$'\xe2\x80\x99'*|*$'\xe2\x80\x9c'*|*$'\xe2\x80\x9d'*) echo "handoff.sh: it has typographic quotes (U+2018, U+2019, U+201C or U+201D): JSON takes only straight quotes (\") around a name or a value, so retype any that are meant as those (some editors and chat apps change them); inside a value, they're part of it" >&2 ;;
  esac
  # A line Linux's terminal cut arrives at its cap, 4095 bytes; on macOS the
  # line can't be ended past 1023 bytes (MAX_INPUT 1024), so one arrives here
  # only if the user deleted a character first. Only a line about that long
  # can have been cut. (awk reads the payload on a pipe, as jq does.)
  # 4095 off macOS, 1000 on it: a shorter line with an unrelated JSON error
  # wasn't cut, and the hint would send the user to a FILE for nothing.
  cut_at=4095
  [ "$(uname -s 2>/dev/null)" != Darwin ] || cut_at=1000
  if [ "$from_tty" = 1 ] && printf '%s\n' "$SECRET_JSON" | LC_ALL=C awk -v n="$cut_at" 'length >= n { f = 1 } END { exit !f }'; then
    echo "handoff.sh: a line reached the terminal's line limit (about 4 KB, 1 KB on macOS), so it may have been cut: for a long payload, use a pipe (or a FILE)" >&2
  fi
  exit 1
}
# A UTF-16 file (Windows PowerShell 5.1's > and Out-File write it): a
# byte-order mark, or NULs (read as \001) alternating with the first two
# characters, the first a { or blank. Said before the control-byte check,
# which would give only the JSON message. (One raw NUL beside the { alone is
# a control byte, and gets that check's message.)
utf16_lead=$'{ \t\r\n'
case "$SECRET_JSON" in
  $'\xff\xfe'*|$'\xfe\xff'*|["$utf16_lead"]$'\001'?$'\001'*|$'\001'["$utf16_lead"]$'\001'?*)
    echo "handoff.sh: the payload is saved as UTF-16: save it as UTF-8 (handoff.sh reads UTF-8 only), aborting" >&2; exit 1 ;;
esac
# A UTF-8 byte-order mark, as some Windows editors save: dropped, as
# handoff.ps1 does (consume.py would refuse the payload with one). A second
# one is refused: jq would skip it too, and consume.py would not.
SECRET_JSON=${SECRET_JSON#$'\xef\xbb\xbf'}
case "$SECRET_JSON" in $'\xef\xbb\xbf'*) bad_json ;; esac
# The cap (MAX_PAYLOAD, above) keeps the blob within consume.py's limit:
# checked first, before the pattern work. $(( )) drops the padding BSD wc
# (macOS) puts before the count.
n=$(( $(printf '%s' "$SECRET_JSON" | LC_ALL=C wc -c) ))
[ "$n" -le "$MAX_PAYLOAD" ] || too_big "$n"
[ -n "${SECRET_JSON//[[:space:]]/}" ] || { echo "handoff.sh: empty, aborting" >&2; exit 1; }

# No raw control byte (a NUL arrives as \001, above): JSON allows only tab, LF
# and CR, and only between tokens, which jq checks next. Checked here too, in
# this shell, so it doesn't rest on each jq version's parser. The bytes are
# listed, not a range, which can match more in some locales.
ctl=$(printf '\001\002\003\004\005\006\007\010\013\014\016\017\020\021\022\023\024\025\026\027\030\031\032\033\034\035\036\037')
case "$SECRET_JSON" in *["$ctl"]*) bad_json ;; esac
# UTF-8 text only, as consume.py decodes it: jq -R replaces each invalid
# byte sequence with U+FFFD, so its copy differs from the input exactly when
# the input isn't valid UTF-8. (printf is a builtin: the secret is in no
# command's arguments, and <(...) is a pipe, not a file.)
printf '%s' "$SECRET_JSON" | jq -Rjs . 2>/dev/null | cmp -s - <(printf '%s' "$SECRET_JSON") || bad_json
# Exactly one JSON value, an object, carrying a non-empty string "svc"
# and only string values: `jq -e .` alone also accepts arrays, bare
# strings, and several concatenated values. With the checks below, this
# refuses every payload consume.py would refuse for its shape or fields
# (not UTF-8, a lone surrogate, no "svc", a value that isn't a string, a
# NUL, an empty credential field, no known credential field), and an "svc"
# no --label can equal, here, early, where the human can see why; only the
# label match is left to consume.py.
printf '%s' "$SECRET_JSON" | jq -e -s \
  'length==1 and (.[0]|type)=="object"
   and (.[0].svc|type)=="string" and (.[0].svc|length)>0
   and (.[0]|all(.[]; type=="string"))' >/dev/null 2>&1 \
  || bad_json
# No \uD800-\uDFFF escape that isn't half of a pair (a lone surrogate): jq
# accepts some (1.8 takes a lone low half), and consume.py refuses them as
# not UTF-8 text. jq has parsed the JSON, so once the escaped backslashes are
# gone every \u left starts an escape with four hex digits; the valid pairs
# go next, and any surrogate escape still there is a lone one. Bash
# patterns, so the secret stays in this shell; the hex digits are listed,
# not ranges, which can match more in some locales.
bs=\\   # one backslash
hx='[0123456789abcdefABCDEF]'
sj=${SECRET_JSON//"$bs$bs"/}
sj=${sj//"$bs"u[dD][89abAB]$hx$hx"$bs"u[dD][cdefCDEF]$hx$hx/}
case "$sj" in
  *"$bs"u[dD][89abcdefABCDEF]$hx$hx*) sj=; bad_json ;;
esac
sj=
# The fields consume.py refuses (its check_payload), on the values jq has
# parsed (a repeated key counts the last one, as in consume.py): a NUL in any
# value (\u0000; consume.py refuses one in a credential field, and a NUL
# can't go into an environment variable), an empty credential field, and no
# credential field at all. And an "svc" that consume.py refuses as a --label
# (issue #16): a character outside printable ASCII, or only spaces.
# KNOWN_FIELDS is consume.py's DEFAULT_ENV_MAP's keys, and handoff.ps1's
# $KNOWN_FIELDS; run-test.sh and run-test.ps1 check that they agree.
# jq prints only one of five fixed words, never anything from the payload.
KNOWN_FIELDS='username password api_key_id api_key_secret token_id token_secret private_key app_id installation_id'
fields=$(printf '%s' "$SECRET_JSON" | jq -r -s --arg known "$KNOWN_FIELDS" \
  '.[0] as $p | ($known | split(" ")) as $k
   | if any($p[]; any(explode[]; . == 0)) then "nul"
     elif any($p.svc | explode[]; . < 32 or . > 126) or all($p.svc | explode[]; . == 32) then "svc"
     elif any($k[]; . as $f | $p[$f] == "") then "empty"
     elif any($k[]; . as $f | $p | has($f)) then "ok"
     else "none" end' 2>/dev/null) || fields=
case "$fields" in
  ok) ;;
  nul) printf '%s\n' 'handoff.sh: a value contains a NUL character (\u0000), aborting' >&2; exit 1 ;;
  svc) echo 'handoff.sh: "svc" can use only unaccented English letters (a-z, A-Z), digits, spaces and common punctuation, and not spaces alone. Use the exact label your agent gave you. If it looks right, type it by hand instead of pasting it. Other fields, such as the password, can use any language. Aborting' >&2; exit 1 ;;
  empty) echo "handoff.sh: a credential field is empty, aborting" >&2; exit 1 ;;
  none) echo "handoff.sh: no known credential field (one of: ${KNOWN_FIELDS// /, }), aborting" >&2; exit 1 ;;
  *) bad_json ;;
esac
# Fields consume.py doesn't know are ignored there (it counts them, no more),
# so a misspelled one (usrename) never reaches the agent: counted here,
# before encrypting, where the user can fix it. Nothing from the payload is
# printed, its names included: a value typed in a name's place can be a
# secret, and common passwords are a few edits from "password". So the note
# names the KNOWN field each likely misspelling is close to (within two
# edits, ignoring ASCII case; the closest, the first in KNOWN_FIELDS on a
# tie), never the payload's name. (A name longer than the longest known
# field plus 2 can't be within two edits, so the distance isn't computed for
# it: that only saves time.) jq prints [count, close, [known names]], the
# names from KNOWN_FIELDS alone.
unknown=$(printf '%s' "$SECRET_JSON" | jq -c -s --arg known "$KNOWN_FIELDS" '
  def lev($a; $b): ($a | explode) as $s | ($b | explode) as $t
    | reduce range(0; $s | length) as $i ([range(0; ($t | length) + 1)];
        . as $prev
        | reduce range(0; $t | length) as $j ([$i + 1];
            . + [[$prev[$j + 1] + 1, .[$j] + 1, $prev[$j] + (if $s[$i] == $t[$j] then 0 else 1 end)] | min]))
    | .[-1];
  ($known | split(" ")) as $k
  | (($k | map(length) | max) + 2) as $longest
  | [.[0] | keys_unsorted[] | select(. != "svc") | select(. as $n | any($k[]; . == $n) | not)]
  | if length == 0 then empty
    else [.[] | select(length <= $longest) | ascii_downcase as $n
          | [$k | to_entries[] | {i: .key, f: .value, d: lev($n; .value)} | select(.d <= 2)]
          | select(length > 0) | min_by([.d, .i])] as $close
      | [length, ($close | length), ($close | map(.i) | unique | map($k[.]))] end' 2>/dev/null) || unknown=
if [ -n "$unknown" ]; then
  # [count,close,[names]]: the two counts are digits, so the first two commas
  # end them; the names (known field names, plain ASCII) follow the second.
  u_rest=${unknown#"["}
  u_count=${u_rest%%,*}; u_rest=${u_rest#*,}
  u_close=${u_rest%%,*}; u_rest=${u_rest#*,}
  u_names=${u_rest#"["}; u_names=${u_names%"]]"}; u_names=${u_names//\",\"/\", \"}
  u_text="consume.py ignores $u_count field(s) it doesn't know"
  [ "$u_close" = 0 ] || u_text="$u_text, $u_close of them close to $u_names (misspelled?)"
  echo "handoff.sh: note: $u_text. It uses: ${KNOWN_FIELDS// /, }. If one is misspelled, fix it and run again: an ignored field never reaches the agent" >&2
fi

# --- encrypt (no plaintext ever touches disk) -------------------------
# The recipient is public, so it can be an argument; the secret goes in on
# stdin through a pipe, never on a command line. age writes the binary
# format; base64 makes it one line (tr drops the line breaks that some
# base64 programs add).
blob=$(printf '%s' "$SECRET_JSON" | env -i PATH="${PATH-}" age -r "$RECIPIENT" 2>/dev/null | base64 | tr -d '\n') \
  || { echo "handoff.sh: age failed to encrypt (age $age_version), aborting" >&2; exit 1; }
echo "recipient: $RECIPIENT (from $(qp "$keyfile"))" >&2
echo "fingerprint: $(fingerprint_of "$RECIPIENT")  <- compare with the fingerprint" >&2
echo "   your agent reports for its key before trusting this output" >&2
echo "--- paste everything below into chat with $to (recipient file $(qp "$keyfile")) ---" >&2
printf '%s\n' "$blob"

echo "--- end ---" >&2
