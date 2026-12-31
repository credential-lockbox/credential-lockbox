# Contributing to Credential Lockbox

Thanks for your interest. This is a small, one-person project, and a security pattern, so changes come in a particular way. Please read this short document first.

## How to contribute: issues, not pull requests

**Pull requests are open to the project's collaborators only** (the repository's "Collaborators only" pull request setting). Everyone can read them, and everyone can open an issue.

So the way to contribute is an issue:

- **[Bug report](../../issues/new?template=bug_report.yml):** something doesn't work as the docs say. On the user's side, paste the block `./handoff.sh --diagnostics` (`.\handoff.ps1 -Diagnostics` on Windows) prints: the setup check, the script's sha256 and the platform, with no recipient, fingerprint, home folder or user name in it. Nothing is collected or sent otherwise: the project has no telemetry.
- **[Feature request](../../issues/new?template=feature_request.yml):** a new capability, or a change to how something works.
- **[Platform test report](../../issues/new?template=platform_test_report.yml):** what happened when you ran it on a platform or tool version we don't test (macOS, Windows, a phone, an older `bash`).
- **Security problems:** an exploitable flaw never goes in a public issue; report it privately as [`SECURITY.md`](SECURITY.md) says (or, if you can't use a private advisory, ask for a private channel with the [Security contact request](../../issues/new?template=security_contact.yml) form, which takes no details). (Hardening work that isn't embargoed is tracked as issues with the `security` label.)

A good issue is specific: the version, your platform, what you ran, what you expected and what happened, and output with any secret removed. A proposed fix in the issue (a diff, or the exact wording) is welcome; the maintainer's side turns an agreed fix into a pull request and credits you in it.

Why not outside pull requests: the scripts here handle credentials, and every change to them is reviewed in several rounds before it merges (below). Taking changes as issues keeps outside code from running in this repository's CI and keeps every mechanism change on the review path described below.

## License of contributions

**By contributing (an issue's proposed fix, a diff, or text), you agree that it may be used under the [MIT License](LICENSE)**, the license of the rest of the project. You keep your copyright; you grant everyone the MIT License's permissions for what you contributed. Please don't attach extra terms (payment, bounty claims, restrictions on use): they have no effect, and the contribution will be asked to drop them.

There are no bug bounties or paid contributions. Sponsoring the maintainer through the repository's **Sponsor** button is separate: it supports the project as a whole and buys no change, priority or review.

## What changes need agreement first

Some changes are decided before anyone writes them:

- **Mechanism changes.** [`SETUP.md`](SETUP.md) lists what counts as one (its section "What counts as a mechanism change": for example the crypto, the payload schema, how input is read, key generation and permissions). These need the maintainer's agreement and the review of Muse, the agent it's written for, before a pull request.
- **Designs and plans** for larger work are written and reviewed first, then implemented.
- **New dependencies** for the people who use it: each costs every adopter an install, and is the maintainer's call. Test-only and CI-only tools are fine.

## How a change is made and reviewed (collaborators)

1. **Branch from `main`.** One concern per pull request.
2. **Run the checks locally** (below).
3. **Open the PR** with a body that has a `## Summary` (what changed and why), a `## QA` checklist the reviewer can run (each item names the exact command or file and the expected result), and `Closes #N` for any issue it fixes. The pull request template has these sections.
4. **Labels track the review.** CI runs on every push (`Awaiting CI`), then the PR is `Ready for QA`. QA reviews it and applies `QA Failed` with findings, or `Ready for QA Signoff`. Muse reviews it as its user (`Muse Approved` or `Muse Failed`). A PR merges only after the maintainer applies `QA Approved` and approves the PR's latest push in a review, and Dev's merge also waits for `Muse Approved` on that push. `main` requires an approval of the latest push from an account with write access that neither opened the PR nor made that push. Today that means the maintainer's account: Dev's app opens every PR, and workflows can't approve. So the maintainer doesn't push to, or update, a PR's branch (Dev merges `main` in), and the gate holds only as long as no other installed app has Pull requests: write, since one that did could approve. A push after the approval needs a new one. The `QA Gate` status (`qa-gate.yml`, run from `main`'s copy on `pull_request_target`) turns green only when the maintainer applied the label; it's a signal, not the gate, since any workflow can post a status. So is `Ready for QA`: `pr-labels-ci.yml` promotes a PR only on a run of `ci.yml` itself, never another workflow named CI, but a branch can still edit `ci.yml`, which the review sees. A push, or reopening the PR, removes the review labels, `QA Approved`, `Muse Approved` and `Muse Failed` included, and starts the round again: each verdict counts only until the next push or reopen. That holds for a push whose head commit skips CI (`[skip ci]` and the like) too: `pr-labels-skip-ci.yml` resets the labels and leaves the PR at `Awaiting CI`, since no CI runs on that head until a push without the marker. `main` requires a branch to be up to date before it merges.
5. **The exit bar:** a PR merges with no open High or Medium finding; Lows block only when marked blocking; the rest are filed as issues before signoff.
6. **Squash merge.** The squashed commit's message is built from the PR's own commit messages (and a single-commit PR's subject is that commit's), so write each commit message for someone reading `git log` a year from now.

## Local checks

From the repository root:

```bash
./test/run-test.sh        # interop and refusal tests; ends ALL INTEROP CHECKS PASSED
shellcheck *.sh test/*.sh .github/scripts/*.sh
pipx run ruff==0.17.6 check . .github/scripts/md-links.py
# every script executable in git, as CI checks first (prints nothing when right):
git ls-files -s | awk '$1 != "100755" && $4 ~ /(\.sh|\.py)$/ { print $4 }'
# CHANGELOG headings, SECURITY's table and ci.yml's release loop agree (prints nothing when right):
.github/scripts/changelog-structure.sh CHANGELOG.md SECURITY.md .github/workflows/ci.yml
```

A local run can print `skip:` lines for checks the machine can't run: no zsh, dash, ksh or mksh; no owner-only file owned by another user, and no key directories or recipient files owned by another account and by root (CI makes them); running as root; no `/proc`, UTF-8 locale, `script(1)`, `setsid -w` or writable `/dev/shm`; a hard core-file limit of 0. They're expected, and the suite still ends with ALL INTEROP CHECKS PASSED. CI runs those checks.

The suite runs each script through `bash` or `python3`, so a new script committed without its execute bit passes it and fails only in CI: `chmod 755` it and `git add` it again.

The suite needs only what the scripts need: `bash`, `python3` 3.7 or later, the crypto tool (`age`, with `age-keygen`), and `jq`. `test/run-test.ps1` checks the Windows script, `handoff.ps1`, under PowerShell 7 (on any OS) or Windows PowerShell 5.1. CI also parses the scripts under bash 3.2 (macOS's `/bin/bash`) and fails on any skipped check.

## Style

- Scripts: `bash` that parses under bash 3.2; Python from the standard library only, no third-party packages on the user's or the agent's side.
- Messages never print a secret or anything derived from one, and errors say what to do next.
- Docs and messages use American English spelling (behavior, color, license).
- [`CHANGELOG.md`](CHANGELOG.md) gets an entry for every change, one line per change: `- Short title (#PR)`, adding `closes #N` for issues it closes. What changed, the reasons and the edge cases go in the PR and the docs. A release's section is what its release page shows, as short bullets: `### Highlights` first (what's new for a user, whether the scripts change, who has to do anything), then the entries under whichever of `### Added`, `### Changed`, `### Fixed`, `### Removed` and `### Security` apply, then `### Upgrading` (with a link to its upgrade note) and `### How it was checked` (how it was reviewed, what was run live and what wasn't run).

## Releases

Releases are tagged `vX.Y.Z`. Before the move here, releases were made in cmeans/muse-field-kit, as `credential-lockbox-v0.3.0`, and before the rename as `encrypted-credential-handoff-v0.2.1`, `v0.2.0` and `v0.1.0`. Those tags and releases stay there. A release tag can be created only by a repository admin or the Dev bot app, `cmeans-claude-dev` (the "release tag creation" ruleset), and moved or deleted only by a repository admin (the "release tags" ruleset). So the steps below that delete or move a tag are the maintainer's. To release:

For the first release in this repository, first run Release as a dry run on `main` (Actions, Release, "Run workflow" on `main`, `dry_run` true): it builds and checks the assets here before any tag exists.

1. Merge a PR that turns the `## Unreleased` section into `## X.Y.Z — YYYY-MM-DD — <title>`, in the shape "Style" above gives, with a link to the release's upgrade note (`[SECURITY.md, "From X.Y.Z"](SECURITY.md#supported-versions)`, for the release before), updates [`SECURITY.md`](SECURITY.md)'s Supported versions section (the table and the upgrade notes), and adds the version to `ci.yml`'s real-CHANGELOG release-notes check. CI fails until the heading, the table and that check list the same versions, the table marks only the new version "(the latest release)" and "Yes", and every earlier release has one "From X.Y.Z" note (`.github/scripts/changelog-structure.sh`). Before it merges, check what [README](README.md#status)'s "Status" and the release's notes say about a real setup (the author's, Muse's) with the agent whose setup it is, and fix any claim that has drifted in the same PR (#8). "Status" says only what lasts, or carries a date: what has been used in production, tried with dummies, or not field-tested. A setup's changing details (its version, counts, formats, readiness) stay in its own records.
2. Wait for `ci-ok` to pass on that merge commit on `main`.
3. **Run a full round of live tests on that commit, the release candidate.** An agent follows the candidate's own text on a test instance, with dummy credentials, a test key and a test store only: never a production label, key or store.
   - **What it covers:** setup, staging, rotation, changing stores, upgrades, and the agent's duties and refusals ([`SKILL.md`](SKILL.md)). It includes every procedure the release changes.
   - **Installing the candidate:** it has no tag or release yet, and the agent rightly refuses unpublished files that are sent through chat or offered as an upgrade. So the test instance starts with no setup, and the user openly chooses [`SETUP.md`](SETUP.md) step 1's way to go on without a release, naming the candidate commit. The user's script comes from their own clone of that commit.
   - **The official install:** that way skips step 1's release checks and tells the agent it's a test. So also run a normal install of the newest published release, with README's setup prompt and no mention of a test. It covers the candidate's install text only where that text is the same (`git diff <that release's tag> <candidate>` for `SETUP.md` steps 1 to 5, the INSTALL pages, README's setup prompt and the four scripts); list any difference as not run.
   - **After the release:** run one normal install of it, and one upgrade from the release before, which can't be tried earlier. A failure is fixed in the next release.
   - **How:** cold: each run is a fresh session with only the candidate's files and, for a procedure that starts from an existing setup, that test setup's own recorded notes. It isn't told the expected result, or anything about an earlier run. Someone other than the agent under test plays the user: gives the approvals, encrypts the dummy credentials and pastes the ciphertext, and tries the requests the agent must refuse. Repeat each procedure, since an agent can read the same text differently twice; agree the number of runs with the maintainer before the round.
   - **A defect in the text of a procedure this release changes blocks the release:** fix it by PR, then start again from step 2 and run the affected tests again. A defect in an unchanged procedure goes to the maintainer, who decides whether it blocks. Runs that differ without a defect in the text are filed on the tracking issue and don't block. If it isn't clear which one a finding is, the maintainer decides.
   - **Record the results** where the maintainer and QA can read them: the commit, each procedure, how many runs, and pass or fail, with the step that failed. No blob, secret or label name. Before the tag, update the release notes by PR: under "How it was checked", what was run live and a "Not run" list with only what the round didn't cover, and the heading's date, if the tag will be pushed on a later day. Update README's "Status" in the same PR if the round tried something it lists as untested, with the new date.
   - **If `main` moves before the tag** (that PR moves it): tag the newest commit on `main`, once its own `ci-ok` has passed (step 2). First compare it with the tested commit (`git diff <tested> <newest>`). A change to instructions an agent or a user follows, `SECURITY.md`'s upgrade notes included, or to one of the four scripts, needs the affected tests again. A change only to the CHANGELOG, README's "Status", this file or CI doesn't.
4. Tag it and push the tag: `git tag vX.Y.Z <commit>`, then `git push origin vX.Y.Z`.

`release.yml` then checks that the commit is on `main`, that its `ci-ok` passed, that the CHANGELOG has the heading and, from #42 on, that the version is newer than every published release (older releases get no backports, and the CHANGELOG keeps headings for 0.1.0 to 0.3.0, released elsewhere; a tag on an older commit runs that commit's `release.yml`, without this check), builds and attests the assets, and publishes the release. If it refuses because of `ci-ok` (`missing` or `pending` while CI on that commit is still running, since `ci-ok` starts only after the other jobs), open the commit's CI run in Actions and wait for it to finish. If it says `unreadable`, the call that reads `ci-ok` failed, and `gh`'s error is above it in the log, followed by `jq`'s: open the commit's CI run all the same. Then:

- **CI passed** (or a job failed on a flake, and re-running the failed jobs made it pass): run Release again on the tag (Actions, Release, "Run workflow" on the tag, `dry_run` false).
- **CI failed for real, or never ran on that commit:** delete the tag (`git push --delete origin vX.Y.Z`), so no setup picks a version that has no release; fix `main`; and release the fix under a new version.

If it refuses over the CHANGELOG heading (no `## X.Y.Z` section) or the tag's form (anything but `vX.Y.Z`): delete the tag (`git push --delete origin vX.Y.Z`), fix [`CHANGELOG.md`](CHANGELOG.md) on `main` by PR, wait for `ci-ok` on the merge, and tag again.

If it refuses because the version isn't newer than the newest release (the message names it): the tag is left without a release, and only the maintainer can delete it (`git push --delete origin vX.Y.Z`). Then release a version newer than the one the message names, through the steps above from the start: its CHANGELOG section merged by PR, `ci-ok` passed on the merge, the live tests (step 3), then its tag.

If it refuses over the tag itself (it checks the tag before attesting and again right before creating the release):

- **The tag was moved on purpose** during the run: nothing to do for this run. Pushing the moved tag started a new Release run for its commit.
- **The tag was moved by mistake** during the run: moving it was a tag push too, so it started a Release run for the wrong commit. First cancel that run (Actions, Release), or, if it already published, delete its release (`gh release delete vX.Y.Z --yes`, which keeps the tag). Then put the tag back on the built commit the message names, locally and on GitHub (`git tag -f vX.Y.Z <commit>`, then `git push --force origin vX.Y.Z`), so a later push of your local tag can't move it again. The force push starts a new Release run; run Release again on the tag only if none starts. If the scripts were already attested, the new run attests the same files again, which is harmless.
- **The tag couldn't be read** (the API call failed): run Release again on the tag. If the tag was deleted, release a new version instead.

If it stops because it `could not tell whether release vX.Y.Z exists` (`gh`'s error follows, such as a network error or a rate limit), nothing was attested or published: run Release again on the tag.

**An attestation can outlive its release.** Each run that reaches the attest step records one attestation of all four scripts, by their SHA-256 digests and the tag's ref, even if that run's release is then refused or deleted. A run whose release was deleted, or a run that stopped after attesting (the tag moved or couldn't be read, or creating the release failed), leaves an attestation for files that aren't, or are no longer, on any release, and `gh attestation verify --source-ref refs/tags/vX.Y.Z` passes for them. Those files were built from a commit on `main` whose `ci-ok` passed, and `SHA256SUMS` on the release page still names only the shipped ones. Leaving it is harmless. To remove it, find its ID on the repository's Attestations page (Actions, then Attestations), which lists each one with its tag; its own page shows the commit and the run, so check those first. The run's attest step log prints the same ID (`…/attestations/<id>`). Then delete that one, on that page or with `gh api -X DELETE orgs/credential-lockbox/attestations/<id>` (an organization endpoint: it needs the right to delete the organization's attestations). Never delete by digest: that removes every attestation that names the digest, with the other scripts in it, from every release that shipped the unchanged file (v0.5.1's `consume.py` is named by one from each release since v0.3.1).

## Contact

Open an issue. This is a one-person project, so response times vary.
