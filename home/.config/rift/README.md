# rift

Rift configuration (`config.toml`).

## No helper programs

Rift is a fork (see the fork repository) and does everything itself: group focus commands (`next_sibling`, `next_slot`,
`move_focus_in_group`), accordion roots through the `stacked_root` workspace rule, workspace switching and the
JankyBorders border (`[settings.borders]`). `config.toml` runs no helper: do not add Go, Python, shell or Node scripts for a
handler. A behaviour that is missing belongs in the fork, with a test next to it.

The config only loads with the fork: stock Rift stops on the new keys. Every macOS account runs its own LaunchAgent for the shared
`/usr/local/libexec/rift-fork/current/rift` and may need to approve that executable in Accessibility.

## The fork

The fork is the submodule `vendor/rift`: its `dotfiles` branch is ONE commit on top of upstream Rift, in the Rift fork
repository on GitHub. It is also the working copy: change code there, run `./rift-dev.sh test`, then
`git -C vendor/rift commit --amend` (never a second commit, that keeps every rebase to one conflict at most).

| Task | Command (from the dotfiles root) |
|---|---|
| Build, sign, install and restart Rift | `./rift-dev.sh build` |
| Take the newest upstream Rift | `./rift-dev.sh update` (rebase onto `upstream/main`, then the tests) |
| Publish a new version | `./rift-dev.sh ship`, then commit the staged `vendor/rift` pointer |
| Install or update on another Mac | `git pull`, then `./install.sh` |
| Install or update only Rift | `./rift-install.sh` |

The installer verifies the archive checksum and installs one shared pair of matching `rift` and `rift-cli`
executables. It switches both paths together. The first install and updates may require administrator
access. Further accounts reuse the pinned pair. Run the installer in each account to attach its agent or
reload it after an update. A migrated agent also picks up the new binaries at its next login.

The installer holds a shared kernel lock while it selects the current pair and attaches the account agent.
Its transaction moves through prepared, switching, attaching, stopping the old agent, starting the new
agent, and committed states. The selector and LaunchAgent executable path and digest must agree at commit.
Previous executable generations stay in place so a rejected reload can restore the selector, account files,
and previous agent. An interruption before commit triggers rollback and releases the lock when the installer exits.

Legacy apps, launchers, Homebrew packages, and old `build.*` directories remain as recovery copies.
The installer stops a running Homebrew Rift before starting the fork and restores that service if the
fork fails to attach. A registered but inactive Homebrew service is unregistered after attachment.
When macOS requests Accessibility approval, check the CLI after approving the current executable.

Run `rift` in Terminal to start the agent and `rift-cli query workspaces` to check the connection. When
migrating from the shared app, the installer keeps it available for other accounts. After all accounts
have migrated, the old shared app can be moved to the Trash.

On the publishing Mac, amend the fork commit and run `./rift-dev.sh ship`. This builds the executable pair
from the committed fork, publishes the archive and checksum, then stages the submodule pointer. A push of
the current dotfiles `main` is blocked if the local fork or installer has unpublished edits, the fork
commit differs from the outgoing pointer, or the release is missing.

### Rebuild the app from checkpoint `1172903`

The original app build can be recovered without checking out over the binary migration edits or fetching
the fork. Run this from the current dotfiles root. It extracts the checkpoint into a new temporary directory,
uses the local `vendor/rift` object store, and builds a separately named app there:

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
path; the packaging command refuses to overwrite an existing app. Do not run the old `rift-dev.sh build`
from this recovery directory for an isolated rebuild, because it also installs the app and restarts the
current login session.

Set `RIFT_SIGN_IDENTITY` to an available Developer ID Application identity on the publishing Mac to keep
the signing identity across releases. The default is ad hoc signing. macOS may request Accessibility
again after an update.
