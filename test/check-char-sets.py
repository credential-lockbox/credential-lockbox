#!/usr/bin/env python3
"""Compare the three copies of the hidden-character set (issue #16).

    python3 -I check-char-sets.py

agent-setup.sh's has_ctl (what it refuses in a path), its cs_out (what
--check-setup folds to a space) and handoff.ps1's Format-Shown (what it shows
as <U+XXXX>) each spell the set out. This takes the functions from the
scripts, runs every code point from U+0001 to U+10FFFF through each, and
fails on any difference. Left out: U+0000, which no bash string can hold, and
the surrogates, which aren't characters (run-test.ps1 covers a lone one).

Needs bash and pwsh. Prints "ok: ..." or exits non-zero with "FAIL: ...".
"""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BLOCK = 256
POINTS = [c for c in range(1, 0x110000) if not 0xD800 <= c <= 0xDFFF]
BLOCKS = [POINTS[i:i + BLOCK] for i in range(0, len(POINTS), BLOCK)]

# stdin: strings, each ended by a NUL. has_ctl answers 1 or 0 for each;
# cs_out's line for each is ended by a NUL.
BASH = r"""
set -eu
export LC_ALL=C
fns=$(sed -n "/^$2() {/,/^}/p" "$1")
[ -n "$fns" ] || { echo "no $2 in $1" >&2; exit 1; }
eval "$fns"
while IFS= read -r -d '' s; do
  case "$2" in
    has_ctl) if has_ctl "$s"; then printf 1; else printf 0; fi ;;
    cs_out) cs_out INFO x "$s"; printf '\0' ;;
  esac
done
"""

# Format-Shown is nested in handoff.ps1's own block, so it's found by the
# parser, not by a pattern.
PWSH = r"""
param([string]$Script, [string]$Out)
$ErrorActionPreference = 'Stop'
$errs = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$errs)
if ($errs) { throw "$Script doesn't parse" }
$fn = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Format-Shown' }, $true))
if ($fn.Count -ne 1) { throw "found $($fn.Count) Format-Shown functions in $Script" }
. ([scriptblock]::Create($fn[0].Extent.Text))
$w = New-Object IO.StreamWriter($Out, $false, (New-Object Text.UTF8Encoding($false)))
$sb = New-Object Text.StringBuilder
for ($c = 1; $c -le 0x10FFFF; $c++) {
  if ($c -eq 0xD800) { $c = 0xE000 }
  [void]$sb.Append([char]::ConvertFromUtf32($c)).Append('|')
  if ($sb.Length -ge 4096) { $w.Write((Format-Shown $sb.ToString())); [void]$sb.Clear() }
}
$w.Write((Format-Shown $sb.ToString()))
$w.Close()
"""


def fail(msg):
    print("FAIL: " + msg, file=sys.stderr)
    sys.exit(1)


def run(cmd, stdin=b""):
    try:
        p = subprocess.run(cmd, input=stdin, capture_output=True, timeout=600, check=False)
    except FileNotFoundError:
        fail(f"{cmd[0]} isn't installed")
    if p.returncode != 0 or p.stderr:
        fail(f"{cmd[0]} exited {p.returncode}: {p.stderr.decode(errors='replace')}")
    return p.stdout


def bash(function, strings):
    data = b"".join(s.encode() + b"\0" for s in strings)
    return run(["bash", "--norc", "-c", BASH, "_", str(ROOT / "agent-setup.sh"), function], data)


def has_ctl_set():
    # has_ctl says whether a string holds any flagged character, so only a
    # flagged block's characters are asked about one by one.
    def ask(strings):
        out = bash("has_ctl", strings)
        if len(out) != len(strings):
            fail(f"has_ctl gave {len(out)} answers for {len(strings)} strings")
        return [a == ord("1") for a in out]

    hits = ask(["".join(map(chr, b)) for b in BLOCKS])
    points = [c for b, hit in zip(BLOCKS, hits) if hit for c in b]
    return {c for c, hit in zip(points, ask([chr(c) for c in points])) if hit}


def replaced(who, points, text, replacement):
    """The points whose character `text` replaces; each is followed by a |."""
    found, at = set(), 0
    for c in points:
        plain, other = (chr(c) + "|").encode(), (replacement(c) + "|").encode()
        if text.startswith(plain, at):
            at += len(plain)
        elif text.startswith(other, at):
            at += len(other)
            found.add(c)
        else:
            fail(f"{who} gave neither U+{c:04X} nor its replacement: {text[at:at + 20]!r}")
    if at != len(text):
        fail(f"{who} gave extra output: {text[at:at + 20]!r}")
    return found


def cs_out_set():
    out = bash("cs_out", ["".join(chr(c) + "|" for c in b) for b in BLOCKS]).split(b"\0")
    if len(out) != len(BLOCKS) + 1 or out.pop():
        fail("cs_out didn't give one line per string")
    found = set()
    for block, line in zip(BLOCKS, out):
        if not (line.startswith(b"INFO x: ") and line.endswith(b"\n")):
            fail(f"cs_out's line isn't as expected: {line[:20]!r}")
        found |= replaced("cs_out", block, line[8:-1], lambda c: " ")
    return found


def format_shown_set():
    with tempfile.TemporaryDirectory() as d:
        script, out = Path(d, "run.ps1"), Path(d, "out.txt")
        script.write_text(PWSH, encoding="ascii")
        run(["pwsh", "-NoProfile", "-NonInteractive", "-File", str(script), str(ROOT / "handoff.ps1"), str(out)])
        return replaced("Format-Shown", POINTS, out.read_bytes(), lambda c: f"<U+{c:04X}>")


def main():
    want = has_ctl_set()
    # Three empty sets would agree.
    if 0x202E not in want or ord("a") in want:
        fail("has_ctl doesn't flag U+202E, or flags a plain letter")
    bad = False
    for who, got in (("agent-setup.sh's cs_out", cs_out_set()), ("handoff.ps1's Format-Shown", format_shown_set())):
        for what, diff in (("misses", want - got), ("adds", got - want)):
            if diff:
                bad = True
                some = " ".join(f"U+{c:04X}" for c in sorted(diff)[:20])
                print(f"{who} {what} {len(diff)} against has_ctl: {some}", file=sys.stderr)
    if bad:
        fail("the three copies of the hidden-character set differ")
    print(f"ok: has_ctl, cs_out and Format-Shown agree on {len(POINTS)} code points ({len(want)} hidden)")


if __name__ == "__main__":
    main()
