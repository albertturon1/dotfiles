# rift

Rift configuration (`config.toml`).

## No helper programs

Rift is a fork (see the fork repository) and does everything itself: group focus commands (`next_sibling`, `next_slot`,
`move_focus_in_group`), accordion roots through the `stacked_root` workspace rule, workspace switching and the
JankyBorders border (`[settings.borders]`). `config.toml` runs no helper: do not add Go, Python, shell or Node scripts for a
handler. A behaviour that is missing belongs in the fork, with a test next to it.

The config only loads with the fork: stock Rift stops on the new keys. Each macOS account approves Accessibility for
the shared `/Applications/Rift Fork.app` and runs it in its own login session.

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

The installer installs the build pinned by the current dotfiles commit and removes the old dotfiles launchers
and Homebrew Rift installations. Further accounts reuse a matching shared app and its bundled CLI. Run the
installer in another account to attach its agent or reload it after an update. An existing agent also picks up
the new app at its next login.

On the publishing Mac, amend the fork commit and run `./rift-dev.sh ship`. This builds the app from the committed
fork, publishes the archive and checksum, then stages the submodule pointer. A push of the current dotfiles
`main` is blocked if the local fork or installer has unpublished edits, the fork commit differs from the outgoing
pointer, or the release is missing.

The published build includes the signed app. Set `RIFT_SIGN_IDENTITY` to an available Developer ID Application
identity on the publishing Mac to keep the signing identity across releases. Without it, the build is signed ad hoc and
macOS may request Accessibility again after an app update.
