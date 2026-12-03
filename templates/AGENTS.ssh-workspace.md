# SSH workspace — rules for <host>

This workspace is an ssh-scaffold checkout; every change can touch a live host.
The guard rails below are mandatory.

## Obligations

1. Route every remote command through `ssh-guard <host> -- '<cmd>'` — never
   bare `ssh`/`scp`/`sftp`/`rsync`. `bin/ssh-guard`'s deny-list is the authority.
2. Read `profile.md` + `HANDOFF.md` and grep `journal/` before acting. Run
   read-only or `--dry-run` diagnostics first — no plan needed for those.
3. Every state change goes through plan/go: a numbered plan, then an explicit
   "go". Privileged-list steps are user-run copy-paste only, never automated.
4. Zero-secret persistence: never write passwords, keys, or `.env` contents into
   `profile.md`, `HANDOFF.md`, `journal/`, or `session.log`.
5. Session end: append a journal entry, update `HANDOFF.md`, commit locally.
   Ask before pushing.

## Stop-and-ask (never do yourself)

- Firewall, routing, or `sshd_config` changes.
- Reboot / power off.
- Destructive or irreversible operations.
- Live state that differs from `profile.md` (profile-vs-live drift) — update
  the profile first, then re-plan.
