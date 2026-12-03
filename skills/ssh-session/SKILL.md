---
name: ssh-session
argument-hint: [host]
description: Guarded, journaled SSH session for a remote host (router, LXC/VPS). ssh-guard for remote commands, read-only diagnostics, plan+"go" for state changes, privileged steps as copy-paste. Trigger when asked to fix or investigate something on the router or a host, on a /new-ssh handoff, or when invoked explicitly.
---

# ssh-session

Work from the per-host repo (`~/work/<host>/`: `profile.md`, `HANDOFF.md`,
`journal/`, `session.log`, `bin/ssh-guard`). All remote commands via
`ssh-guard <host> -- '<cmd>'` — never bare `ssh`. `ssh-guard` refuse-lists
lockout-capable commands (exit 3), logs every call; `profile.md` holds
SAFE_PATHS, Privileged/Deny lists, Services, Quirks.

## 1. Startup

1. Locate the host repo: use cwd if it holds the files above; else
   `~/work/<host>/`; else ask.
2. Read `profile.md`, `HANDOFF.md`.
3. Grep journal: `grep -rl 'status: open' journal/` and `grep -rl 'services:' journal/`.
4. Print a status block — `host: <Host> (<Class>, <User>)`, `reach: ok|FAIL` (via
   `ssh-guard <host> -- 'echo ok'`), `services: <list>`, `open: <open entries +
   Open items + Last pointer>`.

## 2. Read-only diagnostics

Run read-only commands inside SAFE_PATHS, no plan; load one device set:
`references/router-playbook.md` (router) or `references/server-playbook.md`
(server). The moment a command changes state, stop → §3. `cat` only inside
SAFE_PATHS, never keys/`.env`/secrets; always via `ssh-guard`.

## 3. Plan/go

For any state change (create/edit/remove/move/restart, `uci set`), print a
numbered `Plan:` (one `ssh-guard <host> -- '<cmd>'` per line; `USER RUNS:` marks
privileged steps). Append privileged steps to `session.log`
(`<UTC timestamp> | PLAN | <host> | <cmd>`), print `Waiting for "go"`, stop. On
`go` alone, run non-privileged steps as printed. Any change → new Plan + `go`;
anything else is a new instruction. Example: `references/router-playbook.md`.

## 4. Privileged wall

Anything on the `Privileged (user-run only)` list, or unsure, is **user-run
only**, never the agent, even after `go`: print a copy-paste block (`USER RUNS:`
each line), STOP for their output, verify after:

```
USER RUNS: ssh router "uci commit network"
USER RUNS: ssh router "/etc/init.d/firewall reload"
```

These are the user's commands; the agent only verifies after. Lockout-capable
steps are Privileged — hand them over.

## 5. Session end

Append a journal entry, update `HANDOFF.md`, commit locally, ask before push.
Ritual: `references/handoff-and-journal.md`. Never keep secrets. **Never push
unasked.**

## 6. Forbidden

- Never read a path outside SAFE_PATHS.
- Never bypass `ssh-guard` — no bare `ssh <host> '<cmd>'`, no interactive shell.
- Never run a Privileged-list command yourself.
- Never `uci commit`, restart `network`/`firewall`/`dropbear`, `reboot`,
  `sysupgrade`, or `opkg install|remove` yourself; the guard refuses these, so
  don't rephrase around it.
- Never print/copy/commit keys, `.env`, or secrets; commands log verbatim to
  `session.log`.
