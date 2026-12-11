# ssh-scaffold — repository conventions

Prose is English and terse; numbered steps; STOP where the user must act.

## 1. What this repo is

Template repo. `/new-ssh <host>` clones it into `~/work/<host>/`, re-inits git,
re-points the remote, and starts a per-host workspace from `templates/` +
`bin/ssh-guard`.

## 2. Layout

- `bin/ssh-guard` — deny-list tripwire; every remote command routes through it.
- `templates/` — per-host file set: profiles, `HANDOFF.md`, journal entry,
  `AGENTS.ssh-workspace.md`.
- `skills/ssh-session/SKILL.md` — source of the global `ssh-session` skill.
- `commands/new-ssh.md` — the `/new-ssh` command (OpenCode).
- `install.sh` — copies deliverables into their OpenCode V2 global homes.
- `tests/` — plain-bash harnesses (no network; `ssh` is stubbed).
- `session.log` — committed by design; it is the audit trail.

`bin/ssh-guard` and `install.sh` are Bash `set -euo pipefail`; tests are plain
`sh`/`bash`, no extra dependencies.

## 3. Install

Run `bash install.sh` to install the deliverables. Idempotent — re-running is
safe. `--cross-tool` also installs the skill to `~/.agents/skills/`.
`session.log` is committed by design (the audit trail); ignore nothing
generated, add `.gitignore` entries only for editor droppings.

## 4. Verified commands

- `bash tests/test-ssh-guard.sh`
- `bash tests/test-ssh-guard.sh --filter <pat>`
- `bash tests/test-install-and-integrity.sh`
- `shellcheck bin/ssh-guard install.sh tests/*.sh`
- `HOME=$(mktemp -d) bash install.sh`

Run the first three before committing; `shellcheck` runs in CI only (not
installed locally, per D2); the last is a sandboxed `HOME=$(mktemp -d)`
install dry-run (no real `$HOME` writes).

## 5. Prohibitions + alternatives

- Never connect to real hosts during repo dev/testing. Use the mocked tests in
  `tests/test-ssh-guard.sh` (no network; `ssh` is stubbed) instead.
- Never commit private keys or `.env` contents.
- Never bypass `ssh-guard`: raw `ssh`/`scp`/`sftp`/`rsync` are hard-denied by
  `opencode.jsonc` policy.

## 6. Stop-and-ask

STOP and confirm before: altering `bin/ssh-guard` block/allow lists; changing
`install.sh` host target paths; relaxing any `opencode.jsonc` `policy` (`deny`
entry); or a test failing twice in a row.

## 7. Documentation archive

`docs/superpowers/` is a read-only historical design archive. Its plans and
specs are not active rules — do not treat them as such or edit them.
