# Your side on Linux and macOS

How to install what `handoff.sh` needs, get and check the script, save your agent's recipient, and check your setup. (Windows: [`INSTALL-windows.md`](INSTALL-windows.md). Phones and other ways to install: [`INSTALL-options.md`](INSTALL-options.md).)

## Install age and jq

`handoff.sh` needs [bash](https://www.gnu.org/software/bash/) (most Linux distributions have it, Alpine with `apk add bash`, and macOS's own `/bin/bash` is fine), [`age`](https://github.com/FiloSottile/age#installation) and [`jq`](https://jqlang.org/download/) 1.6 or newer. The recommended way to install them:

- **Linux:** your distribution's package, for example `sudo apt install age jq` (Debian, Ubuntu) or `sudo dnf install age jq` (Fedora). Packaged versions differ (as of November 2026: Ubuntu 22.04 has 1.0.0, Debian 12 and Ubuntu 24.04 1.1.1, Debian 13 1.2.1, Alpine and Arch 1.3.2), and none is too old for this folder, which has no minimum version. For a newer one, take the release binary from [age's releases](https://github.com/FiloSottile/age/releases) and check it ([`INSTALL-options.md`](INSTALL-options.md)).
- **macOS:** `brew install age jq` ([Homebrew](https://brew.sh)).

## Get the script

Each release carries `handoff.sh`, `handoff.ps1` and `SHA256SUMS`, byte for byte the files in this repository at that tag, with a build-provenance attestation covering the scripts. Releases after 0.2.1 also carry your agent's scripts (`agent-setup.sh`, `consume.py`), which you don't need. Your agent tells you which release to use (the one its own scripts come from) and gives you only its recipient through chat: **it never sends you the script**, and a script that arrives as a file in chat isn't one to run (invariant 6 in [`README.md`](README.md)). Below, replace `X.Y.Z` with that release's version: its tag is `vX.Y.Z`. The releases are listed at <https://github.com/credential-lockbox/credential-lockbox/releases>. (Releases through 0.3.0 were made in `cmeans/muse-field-kit`, tagged `credential-lockbox-v0.3.0`, `encrypted-credential-handoff-v0.2.1`, `v0.2.0` and `v0.1.0` (which has no release files, and whose RSA scripts these don't read): for one of those, the commands below have `cmeans/muse-field-kit` in place of `credential-lockbox/credential-lockbox` and that tag in place of `vX.Y.Z`, and a Git clone has the files in that tag's folder: `muse-field-kit/credential-lockbox/` for 0.3.0, `muse-field-kit/encrypted-credential-handoff/` for the older ones.)

Download `handoff.sh` and `SHA256SUMS` for the tag into the directory you'll run the script from:

```sh
curl -fL --remote-name-all "https://github.com/credential-lockbox/credential-lockbox/releases/download/vX.Y.Z/handoff.sh" "https://github.com/credential-lockbox/credential-lockbox/releases/download/vX.Y.Z/SHA256SUMS"
```

`curl` is needed only to download (macOS and most Linux desktops have it). Without it, `wget` with the same two URLs works, or the release page in a browser, saving both files to one directory. Then check the script against `SHA256SUMS` (the line it prints must say `handoff.sh: OK`) and make it executable:

<!-- verify-macos-linux:start -->
```sh
# Linux:
sha256sum -c --ignore-missing SHA256SUMS
# macOS:
shasum -a 256 -c --ignore-missing SHA256SUMS
```
<!-- verify-macos-linux:end -->

```sh
chmod +x handoff.sh
```

**With `gh`,** you can also check where the file was built: `gh attestation verify handoff.sh --repo credential-lockbox/credential-lockbox --signer-workflow credential-lockbox/credential-lockbox/.github/workflows/release.yml --source-ref refs/tags/vX.Y.Z` proves it came from this repository's release workflow, run for that release's tag. The checksum is what ties it to the release itself: a run whose release was deleted or never created can leave an attestation for that tag too.

**With Git,** `git clone --branch vX.Y.Z https://github.com/credential-lockbox/credential-lockbox` gets the same files, in `credential-lockbox/`; run the script from there. Git isn't required.

**What the checksum proves, plainly:** `SHA256SUMS` comes from the same release page as the script, so it catches a damaged download and a copy swapped on the way (a chat attachment, a mirror), not a compromise of the GitHub account or repository. The attestation ties the file to the release workflow's run. Neither replaces the recipient comparison (invariant 6).

**Upgrading:** to move to a newer release, use the release your agent names, so both sides match, and get `handoff.sh` and `SHA256SUMS` the same way, into the same directory, replacing the old ones. Check it, make it executable, keep your `handoff-<name>.age` file as it is, and run the setup check below. What changes between releases is in [`SECURITY.md`](SECURITY.md#supported-versions), "Supported versions", one note per release.

Save the agent's recipient as `handoff-<name>.age` in the same directory as the script (`handoff-muse.age` for the default name), with a text editor, or, on macOS, by copying the line and running `pbpaste > handoff-muse.age` (this saves the text you copied; no command runs). Don't paste it at a prompt (`cat > handoff-muse.age`, say) on macOS: its terminal keeps at most 1,024 characters of a line, and a post-quantum recipient is longer, so it would be cut. On Linux the limit is 4,095, so `cat > handoff-muse.age`, then paste the line, press Enter and Ctrl-D, works there (`cat` saves the text you paste; no command runs). A recipient is one line of lowercase letters and digits only: a post-quantum one (what `age` 1.4.0 and newer make) is `age1pq1` and 1,952 more, 1,959 characters in all; a classic one is `age1` and 58 more, 62 in all. If what you got has anything else (a quote, a space, a `;`), or another length, don't save it, and tell your agent. The file holds one line, `age1…`, as the agent gives it, without the `recipient: ` that `--fingerprint` prints before it, or any quotes. Then run `./handoff.sh --fingerprint` and compare the `fingerprint:` line it prints, 8 groups of 4 digits and letters a to f, with the one your agent reports: that, not the long recipient line, is what you check by eye. The script reads it from there and nowhere else, and it must be a plain file: a symlink there is refused, since whoever can repoint a link changes the recipient without touching the file you checked. To replace one, remove the link itself first (`rm`): saving over it writes through to its target and leaves the link. A file another account on the computer owns or can write is refused too, since that account could put its own recipient there: the message says how to fix it (usually `chmod go-w handoff-muse.age`; for one another account owns, remove it and save it again), and then you compare the fingerprint again, in case it was changed. A file owned by root that only root can write is fine. So, on Linux, is one that your own group can write (the group with your user name) when nobody else is in it, which is how Ubuntu and Debian save files by default. (Only the file itself is checked: the directory it's in is the one in the path you run the script by, which may itself be a link, as [SETUP](SETUP.md) step 3 says.)

## Check your setup

Run the script's setup check once the tools and the script are in place, and again after any change to them:

```sh
./handoff.sh --check-setup
```

It runs the tools rather than comparing version numbers: `age` and `jq` start, a test payload (never a credential) is encrypted to a throwaway key (never yours) and decrypted with its non-ASCII text unchanged (without `age-keygen`, which only the agent's side needs, it is encrypted to the saved recipient instead and not decrypted, and an `INFO` line says so), the blob's header passes the rule `consume.py` applies, and the saved recipient file is checked if it's there. It prints one line per check, `PASS`, `INFO` or `FAIL`, and nothing else. A path with a character outside plain ASCII in it (a folder named `José`, say) is shown escaped, as `$'…/Jos\303\251/…'`, so no character in it can hide or pass for another. `INFO` is fine (a recipient file not saved yet, say). A **`FAIL`** line means that part of your setup won't work with the agent's side; the line says what and what to do (install `jq` 1.6 or newer, reinstall `age`, fix the recipient file). Fix it and run the check again before you encrypt anything. If it still fails, tell your agent the output (it never contains a secret) and stop there, or report it as an issue: `./handoff.sh --diagnostics` prints the same check as a block to paste into the [bug report](https://github.com/credential-lockbox/credential-lockbox/issues/new?template=bug_report.yml), with this script's sha256 and your platform, and with your home folder shown as `~` and your user name in a path as `<user>`, so it names neither you nor your key. Read it before you paste it: nothing is sent unless you send it ([`CONTRIBUTING.md`](CONTRIBUTING.md) at the repo's root). The agent asks for this result before the recipient comparison ([`SETUP.md`](SETUP.md), step 3), and runs its own check, `./agent-setup.sh --check-setup`, before it makes its key.
