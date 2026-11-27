---
name: ssh-session
description: Run a guarded, journaled SSH session against a remote host (router, LXC/VPS). Route every remote command through ssh-guard, run read-only diagnostics freely within SAFE_PATHS, gate every state change behind a printed numbered plan + an explicit "go", hand privileged steps to the user as copy-paste blocks, and end by appending a journal entry, updating HANDOFF.md, and committing locally. Trigger when asked to fix or investigate something on the router or a host, on a /new-ssh handoff, or when invoked explicitly.
argument-hint: [host]
---

# ssh-session

Work from the per-host repo (`~/work/<host>/`): `profile.md`, `HANDOFF.md`,
`journal/`, `session.log`, `bin/ssh-guard`. Running commands from that directory
keeps the `ssh-guard` audit log (`./session.log`) in the right place. Every
remote command runs via `ssh-guard <host> -- '<cmd>'` — never a bare `ssh` and
never an interactive shell. `ssh-guard` deny-list-refuses lockout-capable
commands (exit 3) before `ssh` runs and logs every call; `profile.md` is the
per-host authority for SAFE_PATHS, the Privileged list, the Deny list, Services,
and Quirks.

## 1. Startup

1. Locate the host repo. If cwd contains `profile.md`, `HANDOFF.md`, `journal/`,
   `session.log`, and `bin/ssh-guard`, use cwd. Otherwise resolve `~/work/<host>/`
   from the host argument. If neither resolves and no host was given, ask for it.
2. Read `profile.md` (Host, Class, User, Key, SAFE_PATHS, Privileged list, Deny
   list, Services, Quirks) and `HANDOFF.md` (Now working on, Open items, Host
   health, Conventions & gotchas, Last session pointer).
3. Grep `journal/` for open items and for entries whose `services:` match the
   task: `grep -rl 'status: open' journal/` and `grep -rl 'services:' journal/`.
4. Print a status block before doing anything else — reachability, services, and
   open items.

Reachability is read-only and routes through the guard:

```
ssh-guard <host> -- 'echo ok'
```

Status block:

```
host:   <Host> (<Class>, <User>)
reach:  ok | FAIL            <- from the echo above
services: <the Services list from profile.md>
open:   <status: open journal entries + HANDOFF Open items + Last session pointer>
```

## 2. Diagnostics phase (no `go` needed)

Run these read-only commands freely at any point, without a plan — confined to
SAFE_PATHS. Router read-only set:

```
ssh-guard <host> -- 'logread | tail -20'                 # log read
ssh-guard <host> -- 'dmesg | tail -50'                   # kernel log read
ssh-guard <host> -- 'uci show <config>'                  # read
ssh-guard <host> -- 'uci -q get <config>.<section>.<option>'  # read
ssh-guard <host> -- '/etc/init.d/<svc> status'           # service state
ssh-guard <host> -- 'ps w'                               # process list
ssh-guard <host> -- 'ss -lntp'                           # or: netstat -lntp
ssh-guard <host> -- 'df -h'                              # disk
ssh-guard <host> -- 'mount'                              # mounts
ssh-guard <host> -- 'cat /etc/config/<file>'             # cat ONLY within SAFE_PATHS
```

Rules:
- Read-only only. No writes, no restarts, no `uci commit`, no installs. The
  moment a command would change state, stop and go to §3 Plan/go.
- `cat` only of paths inside SAFE_PATHS (from `profile.md`). Never cat keys,
  `.env`, or other secrets.
- Run them through `ssh-guard` regardless — it passes read-only commands and
  logs them; catching a forbidden token mid-string is the guard's job, not yours.

After an unclean shutdown (power outage, hard reset), check in this order:

1. **Stale PIDs** — leftover `.pid`/lock state in `/var/run` and `/tmp`
   (both RAM-backed on the router): `ssh-guard <host> -- 'ps w'`, then inspect
   `/var/run` and `/tmp`.
2. **CrowdSec SQLite corruption** — inspect the db under `/etc/crowdsec` (a
   SAFE_PATH): `ssh-guard <host> -- 'logread | grep -i crowdsec'`.
3. **Boot-order race** — a service came up before WAN/DNS was ready:
   `ssh-guard <host> -- '/etc/init.d/<svc> status'` +
   `ssh-guard <host> -- 'logread | tail -50'`.
4. **Overlayfs errors** — `ssh-guard <host> -- 'dmesg | grep -i overlay'`.

## 3. Plan/go protocol (every state change)

For any state change — create/edit/remove/move/restart, `uci set`, config edits,
process changes, anything not in §2's read-only set — do plan/go:

1. Print a numbered `Plan:` — one step per line, each a concrete
   `ssh-guard <host> -- '<cmd>'` invocation, or an explicit `USER RUNS:` marker
   for a privileged step (see §4).
2. **Before asking**: append every privileged step to `session.log`, so the audit
   trail precedes the action. Match `ssh-guard`'s format:
   `<UTC timestamp> | PLAN | <host> | <cmd>`.
3. Print `Waiting for "go"` and stop. Run nothing state-changing yet.
4. User types `go` on its own line → execute the plan's non-privileged steps
   **exactly as printed**, each via `ssh-guard`. Privileged steps are handed to
   the user as copy-paste (§4).
5. Any change to the plan (different step, added/removed step) → print a new
   Plan and wait for a new `go`.
6. Anything the user says that is not `go` is a new instruction — return to it;
   do not treat it as approval.

Example:

```
Plan:
1. ssh-guard router -- 'cp /etc/config/banip /etc/config/banip.bak'
2. ssh-guard router -- 'uci set banip.global.log_level=2'
3. USER RUNS: uci commit banip
4. ssh-guard router -- 'uci -q get banip.global.log_level'
```

Steps 1–2 are state changes the agent runs behind `go`, via `ssh-guard`. Step 3
is privileged (deny-listed / on the Privileged list) — the user runs it. Step 4
is the read-only verification.

## 4. Privileged wall

Anything on the profile's `Privileged (user-run only)` list — plus reboot,
firewall reload, `uci commit`, `opkg install|remove`, `sysupgrade`, or anything
you are unsure about — is **user-run only**, never by the agent, even after
`go`:

1. Print a copy-paste block for the user, mark every line `USER RUNS:`, and
   STOP. Wait for confirmation that they ran it (ask them to paste the output).
2. Verify the result afterwards with a read-only check from §2 (`status`,
   `uci -q get`, `logread`, …).

Example (the user runs this, on their machine):

```
USER RUNS: ssh router "uci commit network"
USER RUNS: ssh router "/etc/init.d/firewall reload"
```

These two are the only command examples in this skill that do **not** go through
`ssh-guard`: they are the user's commands, not the agent's. The agent never
executes them; it only verifies afterwards with a read-only `ssh-guard` check.

Rule of thumb: if a step could lock the user out (network/firewall/dropbear/
reboot) or needs root beyond the read-only set, it is a Privileged step — hand
it to the user.

## 5. Session end

At the end of the session (task done, or the user says to wrap up):

1. Append `journal/<date>-<slug>.md` from the template (`templates/journal-entry.md`,
   reproduced in the per-host repo). Slug: kebab-case of the task, e.g.
   `banip-crowdsec-outage`. Fill `date`, `host`, `type`, `services`, `status`
   (`resolved | workaround | open`) and the fixed headings — Symptom, Diagnosis,
   Root cause, Fix, Verification, Faults hit — with verbatim commands and
   evidence.
2. Update `HANDOFF.md`: set the Last session pointer to the new entry, refresh
   Open items (keep `status: open` items), refresh Host health (services up/down,
   disk). Never put secrets in it.
3. Commit **locally**:

```
git add journal/ HANDOFF.md session.log
git commit -m "journal: <slug>"
```

4. Ask the user whether to push to the GitHub backup. **Never push unasked.**

## 6. Forbidden

- Never read a path outside SAFE_PATHS (from `profile.md`).
- Never bypass `ssh-guard` — no bare `ssh <host> '<cmd>'`, no interactive shell.
- Never run a Privileged-list command yourself — always the copy-paste wall (§4).
- Never `uci commit`, restart `network`/`firewall`/`dropbear`, `reboot`,
  `sysupgrade`, or `opkg install|remove` yourself. The guard refuses these
  anyway — do not rephrase around it.
- Never print, copy, or commit private keys, `.env` contents, or other secrets.
  Commands are logged verbatim to `session.log`; keep secrets out of the
  commands you run.