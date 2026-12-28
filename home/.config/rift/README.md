# rift

Rift configuration (`config.toml`).

## No helper programs

Rift is a fork (see the fork repository) and does everything itself: group focus commands (`next_sibling`, `next_slot`,
`move_focus_in_group`), accordion roots through the `stacked_root` workspace rule, workspace switching and the
JankyBorders border (`[settings.borders]`). `config.toml` runs no helper: do not add Go, Python, shell or Node scripts for a
handler. A behaviour that is missing belongs in the fork, with a test next to it.

The config only loads with the fork: stock Rift stops on the new keys. Each macOS account runs its own LaunchAgent
pointing at the fixed app `/Applications/Rift Fork.app` and may need to approve that app in Accessibility.

## The app and signing

Rift is installed as one signed app bundle at `/Applications/Rift Fork.app`, with bundle identifier
`local.rift-fork`. The app contains the daemon (signing identifier `local.rift-fork`), the CLI (signing
identifier `local.rift-fork.cli`), the small swap helper `rift-swap` (signing identifier
`local.rift-fork.swap`) compiled from `rift-app/swap.c`, and the upstream app icon assets
`Contents/Resources/Rift.icns` and `Contents/Resources/Assets.car` from `rift-app/Resources`. The
Info.plist declares `CFBundleIconFile=Rift` and `CFBundleIconName=Rift`; the daemon's embedded Info.plist
also uses bundle identifier `local.rift-fork`. The Info.plist records the fork revision as
`RiftBuildRevision`, and every release verifies exact, matching versions in the form `rift X.Y.Z+<rev12>` and
`rift-cli X.Y.Z+<rev12>` on arm64; a `.dirty` or extra version suffix is rejected.

Signing uses the persistent local certificate `Rift Fork Local Signing` from the login keychain. The defaults
live in `rift-app/signing.env` (`RIFT_SIGN_IDENTITY`, optional `RIFT_SIGN_KEYCHAIN`, bundle and signing
identifiers, and the pinned certificate-leaf requirements). The installer verifies the daemon, CLI and app
against those pinned requirements and never falls back to ad hoc signing. Changing the certificate changes the
signing requirement, so keep the identity stable across builds and updates.

**Back up the signing key.** Export the `Rift Fork Local Signing` certificate and private key from the login
keychain to a safe place outside this repository (for example a password-protected `.p12` in a password
manager). The certificate and key are not committed. If the key is lost and a new certificate must be created,
macOS treats the app as a different program and asks for Accessibility and Screen Recording approval again.

The local certificate is for this Mac. Distributing the app to other Macs needs a Developer ID Application
certificate and notarization; that is not part of the current setup and can be configured later through the
signing settings. Never commit private keys or key backups.

## The fork

The fork is the submodule `vendor/rift`: its `dotfiles` branch adds local commits on top of upstream Rift, in the
Rift fork repository on GitHub. It is also the working copy: change code there, run `./rift-dev.sh test`, and
commit the fork changes there; keep local commits focused so `./rift-dev.sh update` rebases cleanly.

| Task | Command (from the dotfiles root) |
|---|---|
| Build, sign, install and restart Rift | `./rift-dev.sh build` |
| Run the fork tests | `./rift-dev.sh test` |
| Take the newest upstream Rift | `./rift-dev.sh update` (rebase onto `upstream/main`, then the tests) |
| Publish a signed release archive and checksum | `./rift-dev.sh publish` |
| Publish, write the release pin and stage the pointer | `./rift-dev.sh ship` |
| Install the pinned app and attach the current account | `./rift-install.sh` |
| Update the app and attach the current account | `./rift-install.sh --update` |
| Attach only the current account | `./rift-install.sh --attach` |
| Install/update the app and attach every local account | `./rift-install.sh --all-accounts` |
| Roll back to the previous valid app | `./rift-install.sh --rollback` |
| Show app, backup, agent and CLI state | `./rift-install.sh --status` |
| Install or update on this Mac for all local accounts | `git pull`, then `./install.sh` |
| Install on another Mac | publish a release first; use a signing identity trusted there (Developer ID for general use) |

`./rift-dev.sh build` requires a clean `vendor/rift` worktree, builds it at the `vendor/rift` HEAD revision
into a signed `Rift Fork.app` in a temporary directory, signs the swap helper, CLI and then the app with the
persistent identity, verifies signatures, requirements, architecture and exact versions, and runs
`RIFT_APP_SOURCE=<built app> RIFT_FORCE_INSTALL=1 ./rift-install.sh --update`. It installs the app as a local
development build and restarts the current account's agent.

`./rift-dev.sh publish` builds a signed app from a clean committed revision, archives it as
`rift-fork-macos-arm64.tar.gz` with a matching `.sha256`, verifies the local archive, uploads it as a draft and
only then publishes release `build-<sha12>`. The published release is verified by downloading the archive and
checksum and checking signature, requirements, revision and versions, not only against local HEAD. A failed
remote tag lookup refuses publication; if post-publish verification fails, the release is left in place for
manual inspection rather than automatically deleting a possibly pre-existing tag. `./rift-dev.sh ship` runs
publish, writes `rift-release.pin` with `REVISION=` and `SHA256=`, and stages the pin together with the
`vendor/rift` pointer; it does not commit.

`./rift-install.sh` with no arguments is the default install: it ensures the pinned app is installed and then
attaches the current account. A remote install reads `rift-release.pin` and requires the pinned revision to
match the `vendor/rift` commit; it verifies the archive checksum, rejects archive members outside
`Rift Fork.app/` or containing absolute paths, `..` or symlink escapes, extracts the app, stores world-readable
modes, and verifies bundle identifier, revision, signatures against the pinned requirements, architecture and
exact matching versions before changing the installed app. Without a release pin, a remote install fails with
a clear message; local development uses a local source instead.

Installed releases record their origin in hidden sidecar files `.Rift Fork.app.release` and
`.Rift Fork.app.previous.release` (revision, source release or local, pinned archive checksum and the content
digest of the installed bundle). A matching release pin and matching bundle digest skip another download; a
local build, a different pin or a different payload under the same revision is never mistaken for the pinned
release. If the installed bundle already matches the verified candidate but its sidecar is missing or stale,
the installer repairs the sidecar in place and keeps the distinct backup. The swap helper atomically exchanges
the app directories so `/Applications/Rift Fork.app` never disappears during an update or rollback. If a later
backup or legacy rotation fails, the previous app is preserved in a hidden staging recovery directory instead
of being deleted.

`./rift-install.sh --update` installs or updates the app from a local source (`RIFT_APP_SOURCE`, verified
against the expected revision and skipping pin and network) or from the pinned release, then attaches the
current account. `./rift-install.sh --all-accounts` first ensures and installs the shared app and attaches
the invoking account, then discovers the other local human accounts (`dscl`), filters out system and service
accounts, and attaches each one by running a world-readable temporary copy of only `rift-install.sh` and
`rift-app/signing.env` as that account with `sudo -u <account> -H`. Target accounts always receive
`--attach`, never `--all-accounts`; the installer never runs as root and does not write other accounts'
home files directly. `./rift-install.sh --attach` only attaches the current account: it requires an already
installed valid app, downloads nothing and needs no administrator access. `./rift-install.sh --rollback` swaps
the previous valid app from the hidden backup back into place and reattaches. `./rift-install.sh --status`
prints the installed app revision and bundle identifier, the backup revision, the agent path and program, and
the CLI link, without changing anything. For tests and non-default locations, the installer accepts
`RIFT_APPLICATIONS_DIR` and `RIFT_RELEASE_PIN`.

## Accounts, updates and migration

There is one shared app in `/Applications/Rift Fork.app`. Installing or updating it is one administrator
operation per Mac (`sudo` is used for the shared app only when `/Applications` is not writable, and by
`--all-accounts` to run each other account's attach as that user). Each macOS account gets its own
LaunchAgent at `~/Library/LaunchAgents/git.acsandmann.rift.plist` whose program arguments are fixed to
`/Applications/Rift Fork.app/Contents/MacOS/rift`, with no version or digest in the plist. The installer also
writes the wrapper `~/.local/bin/rift` (which starts or kickstarts the account's own agent) and the CLI symlink
`~/.local/bin/rift-cli` to the app's CLI. Run `rift` in Terminal to start the agent and
`rift-cli query workspaces` to check the connection.

Updates run under the hidden lock `.Rift Fork.app.lock`, stage and verify a copy, atomically swap it into place
and keep the lock through the current account's attach. Provenance recovery is reconciled only while that lock is
held, so a released lock keeps an old failure from overwriting a newer update's sidecar. A previous valid app is
kept at the hidden `.Rift Fork.app.previous` for `--rollback`; an older backup is replaced only after the atomic
swap succeeds. A pre-existing app that is invalid or from the legacy ad hoc build is moved to the hidden
`.Rift Fork.app.legacy` recovery path and never silently deleted. There is no root helper and no transaction
journal; the installer holds the lock for one operation and releases it on exit. A plain update never edits
another account's LaunchAgent: other accounts keep the fixed path and pick up the new app at their next
launch or login, while `--all-accounts` explicitly attaches each account as described below.
A differing previous LaunchAgent is saved as `<agent>.previous` before being replaced. If attaching the
current account fails or is interrupted, the installer restores the previous plist, wrapper and CLI link. If it
had already changed launchd, it returns the loaded service to its previous state: when one was loaded it reloads
the previous agent if its plist can be restored and otherwise leaves the running service loaded, and when none
was loaded it unloads the replacement and leaves no service. A failure before any launchd change leaves the
running service untouched. If restarting an unchanged agent fails, a pending-restart marker makes the next attach
retry the restart.

`./install.sh` installs or updates the shared app with `./rift-install.sh --all-accounts`, so every local
human account is attached automatically, including admin and standard users. `--attach` remains for attaching
one explicit account in the current account's own session. For each other account, the installer uses
administrative privilege only to run the target account's own attach as that user; an active GUI session is
reloaded in that account's `gui/<uid>` domain. If an account has no active GUI session or domain, its wrapper,
CLI link and LaunchAgent files are still written in its home, the live launchd restart is skipped with a clear
message, and the agent starts at its next login. A failed sudo or attach for an account prints a clear error
and makes `--all-accounts` exit nonzero while the current account's install and attach result is still
reported. Each account has its own agent and its own permissions. Auto-launch and the LaunchAgent per account
still require one-time OS Accessibility and Screen Recording approval in each GUI account; the installer
cannot automate those approvals. The installer stops an unmanaged running instance through the app's
save-and-exit command when needed, starts the agent with a transient retry, and restores the previous agent
plist if starting fails. When macOS asks for Accessibility approval, the installer prints guidance without
treating the pending approval as a failed install; approve the app in System Settings and then check
`rift-cli query workspaces`.

Migrating from the old shared layout (a shared pair under `/usr/local/libexec/rift-fork/current/rift` and a
legacy ad hoc `/Applications/Rift Fork.app`) moves the legacy app to `.Rift Fork.app.legacy`, rewrites each
attached account's agent to the fixed app path and attaches the current account. `./install.sh` and
`./rift-install.sh --all-accounts` now attach other local accounts as well; `--attach` still migrates one
explicit account. The old shared binaries are left in place until every account has migrated, after which the
old shared copy can be moved to the Trash.
Because the old ad hoc executables and the new signed app have different code identities, macOS may request
Accessibility and Screen Recording approval once after this migration. The persistent identity and fixed app
path keep the same signature requirement across later updates; verify on a real update in each account whether
macOS reuses the approvals without prompting again.

## Historical: rebuilding the checkpoint `1172903` app

This section records the recovery procedure for the old checkpoint `1172903` app bundle. It is not part of the
current signed-app workflow: the rebuilt bundle is a historical ad hoc build, is not signed with
`Rift Fork Local Signing` and does not satisfy the current installer's pinned requirements. It is kept only for
inspection and recovery:

```bash
recovery="$(mktemp -d /private/tmp/rift-app-recovery.XXXXXX)"
git archive 1172903 | tar -x -C "$recovery"
git clone --shared --no-checkout "$PWD/vendor/rift" "$recovery/vendor/rift"
revision="$(git ls-tree 1172903 -- vendor/rift | awk '{print $3}')"
git -C "$recovery/vendor/rift" checkout --detach "$revision"
mkdir "$recovery/build"
(cd "$recovery/vendor/rift" && RIFT_BUILD_REVISION="$revision" cargo build --locked --release --bin rift --bin rift-cli)
cp "$recovery/vendor/rift/target/release/rift" "$recovery/build/rift-fork"
cp "$recovery/vendor/rift/target/release/rift-cli" "$recovery/build/rift-cli"
bash "$recovery/rift-app/package.sh" "$recovery/build" "$recovery/build/Rift Fork.app" "$revision"
/usr/bin/codesign --verify --deep --strict "$recovery/build/Rift Fork.app"
```

The rebuilt bundle is at `$recovery/build/Rift Fork.app`. Keep it there for inspection or copy it to a new
path; the packaging command refuses to overwrite an existing app. Do not run the old `rift-dev.sh build` from
this recovery directory for an isolated rebuild, because it also installs the app and restarts the current
login session.
