# ssh-scaffold

A template repo that gives an AI coding agent safe, journaled SSH access to
remote hosts — the ImmortalWrt router at `<ROUTER_IP>` first, then VPS/LXC app
hosts. Every remote command routes through `ssh-guard` (a deny-list tripwire),
state changes run behind a printed plan + explicit `go`, and every fix leaves a
durable journal entry in a per-host git repo.

## How it fits together

- `bin/ssh-guard` — deny-list wrapper. `ssh-guard <host> -- <cmd>` refuses
  lockout-capable commands (exit 3) before `ssh` runs, and logs every call to
  `session.log`.
- `templates/` — the per-host file set `/new-ssh` copies: `profile.router.md` /
  `profile.server.md` (connection + SAFE_PATHS + Privileged + Deny list +
  Services + Quirks), `HANDOFF.md`, and a journal entry template.
- `skills/ssh-session/` — the global skill that reads the profile + handoff,
  greps `journal/` for open items, enforces plan/go, and writes the session-end
  journal entry.
- `commands/new-ssh.md` — the `/new-ssh <host>` command (scaffold or reopen a
  per-host repo).

`/new-ssh <host>` clones this repo into `~/work/<host>/`, re-initializes git,
sets the remote to `git@github.com:f43d/<host>.git` (via the `~/.ssh/<host>_deploy`
deploy key), fills `profile.md` from the SSH facts + your answers, copies
`bin/ssh-guard` into place, and hands off to the `ssh-session` skill for the
actual task.

## Install

```
bash install.sh
```

Copies `bin/ssh-guard` → `~/.local/bin/ssh-guard` (chmod +x), the skill →
`~/.config/opencode/skills/ssh-session/SKILL.md`, and the command →
`~/.config/opencode/commands/new-ssh.md`. Add `--cross-tool` to also copy the
skill to `~/.agents/skills/ssh-session/SKILL.md`. Idempotent — safe to re-run.

## Guardrails: forcing remote access through `ssh-guard`

`opencode.jsonc` (this repo) and `templates/opencode.ssh-workspace.jsonc`
(scaffolded into each per-host workspace) hard-deny raw `ssh`/`scp`/`sftp`/
`rsync` and `.ssh` reads at the policy level, so every remote command must go
through `ssh-guard <host> -- <cmd>`. To enforce the same outside a scaffold
workspace, copy the `policies` block into your global
`~/.config/opencode/opencode.jsonc` — global policies outrank project ones.

## Manual steps (you run these — the agent cannot)

These are the one manual half of the standing-access model. The agent prints the
public key and stops; you paste it onto the target by hand.

### Key add — router (ImmortalWrt / Dropbear)

The router is root-only and runs Dropbear; its authorized keys live at
`/etc/dropbear/authorized_keys` (one key per line, `chmod 600`):

```
ssh root@<ROUTER_IP> "cat >> /etc/dropbear/authorized_keys" < ~/.ssh/<host>_agent.pub
ssh root@<ROUTER_IP> "chmod 600 /etc/dropbear/authorized_keys"
```

If your Dropbear build supports the `from=` restriction, add it as the key
option on the same line so only the control plane (`<CONTROL_PLANE_IP>`) can use it:

```
from="<CONTROL_PLANE_IP>" ssh-ed25519 AAAA… <host>-agent-key
```

### Key add — server (LXC/VPS)

Append the public key to the `agent` user's `authorized_keys`:

```
ssh <host> "mkdir -p ~/.ssh && chmod 700 ~/.ssh"
ssh <host> "cat >> ~/.ssh/authorized_keys" < ~/.ssh/<host>_agent.pub
ssh <host> "chmod 600 ~/.ssh/authorized_keys"
```

### Revoke / teardown (manual, by design)

Standing-access revocation is a rare, manual op — there is no script. To revoke
a host's access, delete its key line from the target's authorized-keys file:

```
# Router
ssh root@<ROUTER_IP> "sed -i '/<host>-agent-key/d' /etc/dropbear/authorized_keys"

# Server
ssh <host> "sed -i '/<host>-agent-key/d' ~/.ssh/authorized_keys"
```

To remove the local half: delete the key pair (`~/.ssh/<host>_agent`
and `~/.ssh/<host>_agent.pub`), remove the `Host <host>` block from
`~/.ssh/config`, and delete the deploy key `~/.ssh/<host>_deploy` from the
repo's GitHub settings (Settings → Deploy keys). The `~/work/<host>/` journal
repo is history and can be deleted or kept.
