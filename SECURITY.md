# Security policy — Credential Lockbox

This project is a security pattern; flaws in it matter more than most bugs.

## Supported versions

Security fixes go into the latest release only: <https://github.com/credential-lockbox/credential-lockbox/releases/latest>. Older releases get no backports. This section (the table and the upgrade notes) is updated with each release.

| Version | Supported | Released as |
| --- | --- | --- |
| 0.5.1 (the latest release) | Yes | `v0.5.1`, from this repository |
| 0.5.0 | No (same scripts as 0.5.1) | `v0.5.0`, from this repository |
| 0.4.0 | No (same scripts as 0.5.1) | `v0.4.0`, from this repository |
| 0.3.2 | No (same scripts as 0.5.1) | `v0.3.2`, from this repository |
| 0.3.1 | No (same scripts as 0.5.1) | `v0.3.1`, from this repository |
| 0.3.0 | No (same scripts as 0.5.1) | `credential-lockbox-v0.3.0`, from `cmeans/muse-field-kit` |
| 0.2.1 | No | `encrypted-credential-handoff-v0.2.1`, from `cmeans/muse-field-kit` |
| 0.2.0 | No | `v0.2.0`, from `cmeans/muse-field-kit` |
| 0.1.0 | No | `v0.1.0`, from `cmeans/muse-field-kit` |

**What an upgrade involves:**

- **From 0.5.0.** The scripts are byte-identical, and 0.5.1 changes only the instructions ([`CHANGELOG.md`](CHANGELOG.md), 0.5.1). A fetch that works as recorded needs no variable added, and adding one to a recorded `env -i` line is a mechanism change. One check: 0.5.0 never said how a custom-connection fetch carries the surrogate, so read each recorded fetch and write program, and if one puts the surrogate on a command line or in a file, propose the form that keeps it in memory, as a mechanism change ([`SETUP.md`](SETUP.md) step 7's fetch rules). Credentials already staged keep working; moving one that the Secure Credentials Store can serve is the user's call ([`DESIGN.md`](DESIGN.md), "Why not a built-in vault?").
- **From 0.4.0.** Everything for 0.5.0 (above), and what 0.5.0 itself brought. The scripts are byte-identical, and 0.5.0 changes only the instructions ([`CHANGELOG.md`](CHANGELOG.md), 0.5.0), so a setup with the script as the user's side runs day to day as before. With the app sending by Copy and paste, the check for a copy already Saved in the app now ignores whitespace, so it also catches one when the paste picked up wrapping ([`SETUP.md`](SETUP.md)'s item 7). It defines the store contract an app build's Save follows, so an app build with Save is usable only once it meets [`SETUP.md`](SETUP.md)'s "The app as the user's side" item 10, and rebuilding the app to get it is a changed build (item 4). After a rotation, the user waits for the new key's confirmation before encrypting a real credential ([`ROTATION.md`](ROTATION.md) step 3).
- **From 0.3.2.** Everything for 0.4.0 (above), and what 0.4.0 itself brought. What 0.4.0 brought changes nothing for a setup with the script as the user's side: the scripts are byte-identical, and 0.4.0 changes only the instructions, adding the app as an optional user side ([`CHANGELOG.md`](CHANGELOG.md), 0.4.0). An app setup made under 0.3.2 as a mechanism change of its own can now follow [`SETUP.md`](SETUP.md)'s "The app as the user's side": check it against that section, record what it asks for, and do step 4's comparison in chat if it wasn't done (the app's own setup text let its key check replace it). In particular, the app pre-selected Save, so a credential may be Saved in the app's own storage beside the key: handle it as that section's item 7 says (encrypt it again, Copy and paste it, record the Saved copy, and tell the user its copy lacks the separation the design promises).
- **From 0.3.0 or 0.3.1.** Everything for 0.3.2 (above): at a rotation, wait for the new key's confirmation, and check the recorded fetch and write programs for the surrogate ("From 0.5.0"). Otherwise, no new key, recipient or re-staging. 0.3.0's, 0.3.1's, 0.3.2's, 0.4.0's, 0.5.0's and 0.5.1's scripts are byte-identical, so such an install's scripts need nothing fixed. One still on a `cmeans/muse-field-kit` clone keeps working at its tag: field-kit's `main` no longer holds the scripts, so don't update that clone to `main`. Pointing its wrappers at a clone of this repository changes the helper's path, which [`SETUP.md`](SETUP.md) counts as a mechanism change: a written proposal, the user's approval and a fresh dummy round-trip. Make that change when a release changes a script, or earlier if you choose. Its installed skill can be reinstalled from this repository; that changes nothing that runs.
- **From 0.2.1.** No new key. All four scripts changed in 0.3.0, which also renamed the folder and the skill ([`CHANGELOG.md`](CHANGELOG.md), 0.3.0). So the user downloads their platform's script (`handoff.sh` or `handoff.ps1`) from the latest release, the agent's recorded sums change (a mechanism change), and the skill is reinstalled as `credential-lockbox`.
- **From 0.2.0.** Everything for 0.2.1, and first check each wrapper and the key folder against 0.2.1's new refusals (CHANGELOG, 0.2.1): `consume.py` refuses an `--env` target that isn't a credential variable's name (#78), and a key folder owned by another account (not this one or root), or that a group or others can write to (#86). Changing a wrapper or moving the key is a mechanism change too.
- **From 0.1.0.** Set up again: 0.2.0 replaced the cryptography (RSA through OpenSSL) with `age`.

## Reporting

- Report it privately at https://github.com/credential-lockbox/credential-lockbox/security/advisories/new (or: this repository's **Security and quality** tab, which may be under the "…" menu on a narrow window, then **Report a vulnerability**). You need to be signed in to GitHub. Only you and the repository's maintainers see the report, and it and any fix can be discussed there before disclosure.
- Please do **not** open a public issue for a security problem. If you can't use a private advisory, open a public issue with the [Security contact request](../../issues/new?template=security_contact.yml) form instead: it asks for no details, and the maintainer arranges a private channel.
- Reports about the *pattern* (a way the invariants fail even when the scripts are used as documented) are as welcome as reports about the scripts.
- Reports about the releases made in `cmeans/muse-field-kit` (0.3.0 and older) come here too.

## Scope notes

- The threat model and the ten invariants in [`README.md`](README.md) define what this pattern claims to defend against. A report that something in the “does not defend against” list is indeed not defended is a documentation discussion, not a vulnerability — but if the README's wording anywhere overstates the defended side, that overstatement is itself worth reporting.
- **A move to a post-quantum key protects what is sent after it.** A blob is as strong as the key it was encrypted to when it was made. After a move to a post-quantum key ([`ROTATION.md`](ROTATION.md), "Moving to a post-quantum key"), a blob sent earlier to a classic key is still classic ciphertext wherever a copy was kept (chat history, a store's history, a backup), and whoever saved one could decrypt it with a large enough quantum computer, should one be built. Rewrapping replaces the store's copy, not those. Where that matters for a credential, change it at its service after the move.
- The identity under `test/` (`test-dummy-identity.txt`) is a published, throwaway test vector. It protects nothing; never use it for a real credential.
