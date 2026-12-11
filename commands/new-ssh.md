---
description: Scaffold or reopen a per-host SSH session repo and start a guarded ssh-session
---
Provision (or reopen) a per-host SSH session repo under `~/work/<host>/` and hand off
to the `ssh-session` skill for the actual task. Every remote command routes through
`ssh-guard <host> -- '<cmd>'`; the per-host `profile.md` is the authority for
SAFE_PATHS, the Privileged list, the Deny list, Services, and Quirks.

Inputs — ask for any that are missing (don't guess):
- **host** (also the repo/dir/`~/.ssh/config` alias) = $1
- **class** — `router` (ImmortalWrt/Dropbear, root-only) or `server` (LXC/VPS, agent user)
- **IP / Port / User** — to fill `profile.md` (router: Port 22, User root; server: User agent)
- **Services list** — what runs here, ports, quirks (must-have)
- **SAFE_PATHS adjustments** — optional; else keep the template defaults

Prerequisite (the user does these manually — confirm before starting): the target host
exists and is reachable on port 22, and a GitHub repo `f43d/<host>` will exist for
backup.

Decision table — run these in this exact order:

| If | Then |
|----|------|
| (a) `~/work/<host>/` exists | **reopen** — read state, print status, hand off to `ssh-session`. No key-gen, no config change. |
| (b) `<host>` already in `~/.ssh/config` | **reuse** the existing entry + key. Do NOT generate `~/.ssh/<host>_agent`. |
| (c) neither | **full path** — generate `~/.ssh/<host>_agent`, STOP for the user key-add, then register + scaffold. |

Do this in order, pausing for the user where noted:

1. **Reopen (a).** If `~/work/<host>/` exists, first confirm it is a scaffold repo
   (`profile.md` + `HANDOFF.md` + `journal/` present). If so: read `profile.md` +
   `HANDOFF.md`, grep `journal/` for `status: open`, and print the status block:

   ```
   host:     <Host> (<Class>, <User>)
   reach:    ok | FAIL          <- from: ssh-guard <host> -- 'echo ok'
   services: <Services list from profile.md>
   open:     <status: open journal entries + HANDOFF Open items + Last session pointer>
   ```

   Hand off to the `ssh-session` skill. STOP. If the directory exists but is NOT a
   scaffold repo (no `profile.md`), STOP and ask the user how to proceed — never
   clobber an existing directory.

2. **Reuse (b).** If `~/.ssh/config` already has a `Host <host>` entry, reuse that
   entry and its key. Do NOT generate `~/.ssh/<host>_agent`. Skip step 3 and, in
   step 4, leave the existing entry as-is (no append).

3. **Full path key-gen (c).** If `~/.ssh/<host>_agent` is missing, run:
   `ssh-keygen -t ed25519 -C "<host>-agent-key" -N "" -f ~/.ssh/<host>_agent`.
   Print `~/.ssh/<host>_agent.pub` and the exact manual add for the class, then
   STOP until the user confirms:
   - **router** (Dropbear): `cat >> /etc/dropbear/authorized_keys`, then `chmod 600`;
     if the build supports it, prefix the key line with `from="<CONTROL_PLANE_IP>"` so only
     the control plane can use it.
   - **server**: append to the `agent` user's `~/.ssh/authorized_keys`, `chmod 600`.
   The `-C "<host>-agent-key"` comment is load-bearing (README's revoke-by-comment
   `sed` matches it) — do not change it.

4. **Register host.** If `~/.ssh/config` has no `Host <host>` entry, append (never
   duplicate — check first):
   ```
   Host <host>
       HostName <ip>
       User <agent|root>
       IdentityFile ~/.ssh/<host>_agent
       IdentitiesOnly yes
       BatchMode yes
       ConnectTimeout 5
       ServerAliveInterval 15
       StrictHostKeyChecking accept-new
   ```
   Verify `ssh <host> 'echo ok'`. If it fails, STOP and tell the user the host isn't
   reachable (recheck `authorized_keys` and SSH on the target).

5. **Scaffold the repo.** In `~/work/`:
   - `git clone https://github.com/f43d/ssh-scaffold.git <host>`
   - `cd <host> && rm -r .git && git init -b main`
   - If `~/.ssh/<host>_deploy` is missing, run
     `ssh-keygen -t ed25519 -C "<host>-deploy-key" -N "" -f ~/.ssh/<host>_deploy`.
     Print `~/.ssh/<host>_deploy.pub` and STOP — ask the user to add it as a deploy
     key with **write access** on `github.com/f43d/<host>` (Settings → Deploy keys →
     Add). Do not continue until they confirm.
   - `git remote add origin git@github.com:f43d/<host>.git`
   - `git config core.sshCommand "ssh -i ~/.ssh/<host>_deploy -o IdentitiesOnly=yes"`

6. **Fill the host repo.** The clone ships the full scaffold (`bin/ssh-guard`,
   `AGENTS.md`, `templates/`, `README.md`, `install.sh`, `tests/` — keep what it
   ships). Confirm `bin/ssh-guard` is present — if not, STOP. Then:
   - Copy `templates/opencode.ssh-workspace.jsonc` → `opencode.jsonc` (the
     per-host workspace guardrails) and `templates/AGENTS.ssh-workspace.md` →
     `AGENTS.md`, overwriting the scaffold's dev-oriented `AGENTS.md`. Both copy
     over the in-repo `templates/*` source, not inline content.
   - Ask class → copy `templates/profile.router.md` or `templates/profile.server.md`
     to `profile.md`; fill `Host`/`IP`/`Port`/`User`/`Key` (`Key: ~/.ssh/<host>_agent`,
     or the existing key in case (b)) from the SSH facts.
   - Copy `templates/HANDOFF.md` → `HANDOFF.md`.
   - Create `journal/` (empty; `templates/journal-entry.md` stays as the in-repo
     template) and an empty `session.log` (committed by design — it is the audit trail).
   - Ask the **Services** list (must-have) and **SAFE_PATHS** adjustments; leave the
     rest of the template defaults.
   - Materialize the deny-list: extract the profile's `Deny list` `- ` bullets into
     `deny.list` (one regex per line, drop the parenthetical prose) — the guard reads
     it via `SSH_GUARD_DENY` pointing at the file.

7. **First commit + push** via the `~/.ssh/<host>_deploy` deploy key. Pushing here is
   allowed: it is the scaffold's own bootstrap, user-directed (not a session-end push).

8. **Status + handoff.** Print the status block (as in step 1) and hand off to the
   `ssh-session` skill for the task.

Keep every file outside `~/work/<host>/` minimal; never touch the PVE host or any host
not in `~/.ssh/config`. Everything past setup is the `ssh-session` skill's job — this
command only provisions the repo and access.