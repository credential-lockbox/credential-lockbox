#!/usr/bin/env python3
"""Checks of consume.py that need a faked system call, run by run-test.sh.

    python3 -I check-key-dir.py IDENTITY BLOB_FILE

IDENTITY is an owner-only copy of test-dummy-identity.txt in an owner-only
directory, and BLOB_FILE a blob for it. Each check prints "ok: ..." or exits
non-zero with "FAIL: ...":

  other-owner   a key directory owned by another (non-root) account is
                refused (no such directory can be made without root, so the
                directory's stat result is faked)
  shared-dir    a root-owned, world-writable sticky key directory (/tmp's
                kind) is refused with advice to move the key, never chmod
  root-shared   for an agent running as root, a root-owned key or blob
                directory that looks shared (sticky, setgid, or another
                group's) gets advice to move the file, and any other chmod
  proc-fd       with /dev/fd missing, age is given /proc/self/fd/N and
                decrypts (Linux only; skipped elsewhere)
  no-fd         with neither /dev/fd nor /proc/self/fd, the refusal names
                them, not a wrong key
"""
import base64
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import consume


def fail(msg):
    print("FAIL: " + msg, file=sys.stderr)
    sys.exit(1)


def refusal(fn, *args):
    try:
        fn(*args)
    except SystemExit as e:
        return str(e)
    return None


def main(identity, blob_file):
    key_dir = os.path.dirname(os.path.abspath(identity))
    real_stat = os.stat

    def other_owner_stat(path, *a, **k):
        st = real_stat(path, *a, **k)
        if isinstance(path, str) and os.path.abspath(path) == key_dir:
            fields = list(st)
            fields[4] = os.geteuid() + 4242  # st_uid
            return os.stat_result(fields)
        return st

    os.stat = other_owner_stat
    try:
        msg = refusal(consume.check_key_dir, identity)
    finally:
        os.stat = real_stat
    if not msg or f"is owned by another account (uid {os.geteuid() + 4242});" not in msg:
        fail("other-owner: a key directory owned by another account wasn't refused: %r" % msg)
    print("ok: other-owner")

    # A shared directory, root's and world-writable like /tmp: refused, and
    # the advice is to move the key, never chmod (it would change /tmp for
    # everyone).
    def shared_stat(path, *a, **k):
        st = real_stat(path, *a, **k)
        if isinstance(path, str) and os.path.abspath(path) == key_dir:
            fields = list(st)
            fields[0] = (st.st_mode & ~0o7777) | 0o1777  # st_mode
            fields[4] = 0  # st_uid: root
            return os.stat_result(fields)
        return st

    os.stat = shared_stat
    try:
        msg = refusal(consume.check_key_dir, identity)
    finally:
        os.stat = real_stat
    if not msg or "is writable by others" not in msg or "chmod" in msg \
            or "belongs in a directory only this account can write" not in msg:
        fail("shared-dir: a root-owned 1777 key directory got the wrong refusal: %r" % msg)
    print("ok: shared-dir")

    # Run as root, the account owns every system directory too, so the owner
    # can't tell /var/mail (root:mail, 2775) from a directory the agent made.
    # (uid, gid) of the account, the directory's mode and group, and whether
    # chmod is the advice. The directory and the blob file are the account's.
    blob = os.path.realpath(blob_file)
    blob_dir = os.path.dirname(blob)
    cases = (
        ((0, 0), 0o770, 0, True),
        ((0, 0), 0o775, 0, True),
        ((0, 0), 0o777, 0, True),
        ((0, 1000), 0o770, 1000, True),
        ((0, 1000), 0o770, 0, True),
        ((0, 0), 0o2775, 8, False),
        ((0, 0), 0o2770, 0, False),
        ((0, 0), 0o770, 8, False),
        ((0, 0), 0o1770, 0, False),
        ((1000, 1000), 0o2770, 8, True),
        ((1000, 1000), 0o1770, 8, True),
    )
    real_ids = os.geteuid, os.getegid
    for (uid, gid), mode, dir_gid, chmod in cases:
        for what, directory, check, path in (
                ("key", key_dir, consume.check_key_dir, identity),
                ("blob", blob_dir, consume.check_blob_file, blob)):
            if what == "blob" and mode & 0o1000:
                continue  # a sticky blob directory is accepted

            def account_stat(p, *a, directory=directory, uid=uid, mode=mode, dir_gid=dir_gid, **k):
                st = real_stat(p, *a, **k)
                fields = list(st)
                fields[4] = uid
                if isinstance(p, str) and os.path.abspath(p) == directory:
                    fields[0] = (st.st_mode & ~0o7777) | mode
                    fields[5] = dir_gid
                else:
                    fields[0] = (st.st_mode & ~0o7777) | 0o600
                return os.stat_result(fields)

            os.stat = account_stat
            os.geteuid, os.getegid = (lambda uid=uid: uid), (lambda gid=gid: gid)
            try:
                msg = refusal(check, path)
            finally:
                os.stat = real_stat
                os.geteuid, os.getegid = real_ids
            if not msg or "directory" not in msg or f"is writable by others (mode {mode:04o})" not in msg:
                fail(f"root-shared: uid {uid}, a {mode:04o} {what} directory of group {dir_gid} wasn't refused: {msg!r}")
            if ("chmod" in msg) != chmod or ("only this account can write" in msg) == chmod:
                fail(f"root-shared: uid {uid}, gid {gid}, a {mode:04o} {what} directory of group {dir_gid} got the wrong advice: {msg!r}")
    print("ok: root-shared")

    _, data = consume.load_key(identity)
    raw = base64.b64decode(Path(blob_file).read_text().strip())
    real_exists = os.path.exists

    def exists_without(*prefixes):
        def fake(p):
            if isinstance(p, str) and p.startswith(prefixes):
                return False
            return real_exists(p)
        return fake

    if real_exists("/proc/self/fd"):
        real_run = consume.subprocess.run
        seen = []

        def recording_run(argv, *a, **k):
            seen.append(list(argv))
            return real_run(argv, *a, **k)

        os.path.exists = exists_without("/dev/fd/")
        consume.subprocess.run = recording_run
        try:
            plain = consume.age_decrypt(raw, data)
        finally:
            os.path.exists = real_exists
            consume.subprocess.run = real_run
        if plain is None:
            fail("proc-fd: with /dev/fd missing, age didn't decrypt through /proc/self/fd")
        if not seen or not any(a.startswith("/proc/self/fd/") for a in seen[-1]):
            fail("proc-fd: age wasn't given /proc/self/fd/N: %r" % (seen[-1:] or None))
        print("ok: proc-fd")
    else:
        print("skipped: proc-fd (no /proc/self/fd here)")

    os.path.exists = exists_without("/dev/fd/", "/proc/self/fd/")
    try:
        msg = refusal(consume.age_decrypt, raw, data)
    finally:
        os.path.exists = real_exists
    if not msg or "neither /dev/fd nor /proc/self/fd is available" not in msg:
        fail("no-fd: without /dev/fd or /proc/self/fd, the refusal didn't say so: %r" % msg)
    print("ok: no-fd")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        fail("usage: check-key-dir.py IDENTITY BLOB_FILE")
    main(sys.argv[1], sys.argv[2])
