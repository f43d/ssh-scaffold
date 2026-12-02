# ssh-scaffold — repository conventions

This is the **ssh-scaffold** template repo. `/new-ssh <host>` clones it into
`~/work/<host>/`, re-initializes git, and re-points the remote — `templates/`
plus `bin/ssh-guard` are the file set each per-host repo starts from.

## Layout

- `bin/ssh-guard` — deny-list tripwire wrapper; every remote command routes
  through it (`ssh-guard <host> -- <cmd>`).
- `templates/` — the per-host file set: `profile.router.md`, `profile.server.md`,
  `HANDOFF.md`, `journal-entry.md`.
- `skills/ssh-session/SKILL.md` — source for the global `ssh-session` skill.
- `commands/new-ssh.md` — the `/new-ssh` command (OpenCode).
- `install.sh` — copies the three deliverables into their global homes
  (`~/.local/bin/`, `~/.config/opencode/skills/ssh-session/`, `~/.config/opencode/commands/`).
- `tests/` — plain-bash harnesses (no network; `ssh` is stubbed).
- `session.log` is **committed by design** — it is the audit trail. Ignore
  nothing generated; add `.gitignore` entries only for editor droppings.

## Conventions

- Prose in English, terse, numbered steps, STOP where the user must act (mirror
  `/new-project`).
- `bin/ssh-guard` and `install.sh` are Bash with `set -euo pipefail`; tests are
  plain `sh`/`bash` harnesses, no extra dependencies.
- Before committing, run `bash install.sh` and `bash tests/test-ssh-guard.sh`.
- Never commit private keys or `.env` contents. The router (`192.168.1.1`) and
  control plane (`192.168.1.95`) are the real targets; those IPs are fine in
  prose, but no other host-specific secrets.