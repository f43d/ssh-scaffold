> Status: Historical Design Archive
> Superseded by the V2 hardening plan; do not treat as active spec — read-only.
# ssh-scaffold — Design

Date: 2026-11-27
Status: approved-pending (builder check done)

## Intent and why

OpenCode (running in the control-plane LXC) needs to SSH into remote hosts — an
ImmortalWrt router today, VPS/LXC app hosts tomorrow — to diagnose and fix issues
(e.g. banIP/CrowdSec/report-frontend dead after a power outage). Two things must
be true:

1. **Safe.** The agent works under explicit guardrails: standing per-host keys,
   plan/go approval, per-host SAFE_PATHS, an audit log, and no
   network/firewall/reboot footguns that could lock the user out.
2. **Remembered.** Every fix and enhancement leaves a durable, human- and
   LLM-readable record in a per-host git repo: what was done, why, the issue,
   the faults hit along the way. Future sessions (human or agent) grep the
   journal for instant context.

The entry point mirrors the existing `/new-project` shortcut: run `/new-ssh
<host>` and OpenCode prepares everything needed to start a guarded SSH session.

## Goals

- `/new-ssh <host>` creates or reopens a per-host repo under `~/work/<host>/`
  and starts a guarded session against that host.
- Standing access model: one dedicated SSH key per host (`~/.ssh/<host>_agent`),
  registered in `~/.ssh/config`, verified once at setup.
- Every state-changing remote command requires a printed numbered plan and an
  explicit `go` from the user (borrowed from tomekness/agent-ssh-access).
- SAFE_PATHS per host: the agent only reads remote paths listed in the host
  profile.
- All privileged steps (anything needing root, plus restarts of `network`,
  `firewall`, dropbear/ssh, or a host reboot) are executed **by the user
  manually** — never by the agent. Global opencode policies already deny
  `sudo`/`reboot`; the scaffold restates this as a workflow rule.
- Session end: agent appends a journal entry, updates `HANDOFF.md`, and
  commits **locally**; it asks the user about pushing to the GitHub backup and
  never pushes unasked.

## Non-goals

- No SSH MCP server. The shell tool + `~/.ssh/config` aliases + a skill cover
  everything an SSH MCP would; an MCP adds a key-holding moving part.
- No SSHFS mounts.
- No agent-side sudo, ever, on any host.
- No generic "agent lives on the remote host" mode (snez/opencode-ssh style).

## Anti-goals

- Agent editing firewall/network/SSH config or issuing `uci commit`,
  `sysupgrade`, `reboot` — one bad reload locks the user out of the router.
- One shared key across hosts — revoking router access must not touch LXC keys.
- Throwaway session dirs with no record — the whole point is durable history.

## Constraints

- Control plane is `<CONTROL_PLANE_IP>` (agent-lxc); targets are registered in
  `~/.ssh/config`. Never touch the PVE host.
- Router (ImmortalWrt): root-only user model, Dropbear (not OpenSSH),
  authorized keys in `/etc/dropbear/authorized_keys`, `/tmp` and `/var/run` are
  RAM-backed, overlayfs root. No sudo layer — root commands are either agent-run
  (safe set) or user-run (privileged set).
- Existing LXCs (`target-test`, `pipeline`, …) keep their `agent` user +
  `id_agent` key; they are grandfathered — new hosts get their own key.
- GitHub push via per-repo deploy key (`~/.ssh/<host>_deploy`), org `f43d`,
  same convention as `/new-project`.

## Approaches considered

1. **Convention repo + skill + `/new-ssh` command (chosen).** `ssh-scaffold`
   is a template repo; each host gets its own repo cloned from it. The
   `ssh-session` skill (installed globally) enforces plan/go, SAFE_PATHS,
   journaling. Mirrors `/new-project`, no new runtime parts, per-host isolation.
2. **Fork agent-ssh-access and extend for routers.** Fast start, but inherits
   its agentuser-creation and sudo-grant assumptions and leaves a fork to
   maintain; its repo-per-install layout also fights the per-host-repo journal
   requirement.
3. **snez/opencode-ssh plugin (ControlMaster wrapping every bash call).**
   Different model — agent "lives remotely"; disables local file tools needed
   for the journal/handoff side. Rejected.

## The design

### Repositories

- **Template repo** `github.com/f43d/ssh-scaffold` (the one this design lives
  in): `AGENTS.md` (rules template), `profile.md` templates (router + server
  variants), `HANDOFF.md` template, `journal/` convention + entry template,
  lifecycle scripts, `SKILL.md` source for the global `ssh-session` skill,
  `/new-ssh` command definition.
- **Per-host repo** `github.com/f43d/<host>` created by `/new-ssh` in
  `~/work/<host>/`: cloned from ssh-scaffold, `.git` re-initialized, remote set
  to the host repo, pushed with `~/.ssh/<host>_deploy`.

### Per-host repo layout

```
~/work/<host>/
├── AGENTS.md          # rules (from scaffold) + host-specific section
├── profile.md         # connection + SAFE_PATHS + services + quirks
├── HANDOFF.md         # living state, updated every session
├── journal/           # one entry per session, ordered by date
│   └── 2026-11-27-banip-crowdsec-outage.md
└── session.log        # raw audit trail (plan/confirmed/cmd/info lines)
```

`session.log` and nothing else machine-generated is gitignored? No —
`session.log` **is committed**: it is the audit trail, and it is text.
(Private keys never appear; commands are logged verbatim.)

### profile.md (per host)

```markdown
Host: <alias in ~/.ssh/config>
IP: 192.168.x.x
Port: 22
User: root            # router | agent (LXC/VPS)
Key: ~/.ssh/<host>_agent
Class: router | server

SAFE_PATHS
- /etc/config          # router variant: explicit UCI files in scope
- /etc/crowdsec
- /var/log
- /proc
- /tmp

Privileged (user-run only)
- /etc/init.d/<svc> restart|enable|disable
- uci commit; /etc/init.d/firewall reload; reboot; sysupgrade
- opkg install|remove

Services
- banip, crowdsec, <report-frontend>  # what runs here, ports, quirks

Quirks
- power outage 2026-11: banip/crowdsec race with WAN — see journal/…
```

The router variant is stricter: `User: root`, a minimal SAFE_PATHS list of the
exact UCI files in scope, and a Privileged list that includes every
lockout-capable command.

### The `ssh-session` skill (global, `~/.agents/skills/ssh-session/`)

Loaded from the scaffold repo at install time (copy, so it is versioned with
the scaffold). On trigger ("fix X on the router", `/new-ssh`, or explicit
invocation) it:

1. Locates the host repo (cwd, else `~/work/<host>`), reads `profile.md` and
   `HANDOFF.md`, and greps `journal/` for open items touching the task.
2. Prints a session status block (reachability, services, open journal items).
3. **Diagnostics phase (no `go` needed):** read-only commands only — the agent
   may run these freely within SAFE_PATHS. On the router: log reads, `uci show`
   (read), `/etc/init.d/<svc> status`, `ps`, `dmesg`, `logread`.
4. **Plan/go for every state change** (borrowed verbatim from
   agent-ssh-access): numbered plan printed, privileged steps logged to
   `session.log` *before* asking, user types `go`, agent executes exactly that
   plan, plan changes → new `go`.
5. **Privileged wall:** anything in the profile's Privileged list (or a reboot,
   firewall reload, `uci commit`, package install, or anything the agent is
   unsure about) is printed as a copy-paste command block for the user to run
   manually. The agent verifies the result afterwards with a read-only check.
6. **Session end:** append `journal/<date>-<slug>.md`, update `HANDOFF.md`,
   commit locally, and ask the user whether to push. Never push unasked.

### Journal entry format

```markdown
---
date: 2026-11-27
host: router
type: fix | enhancement | investigation
services: [banip, crowdsec, report-frontend]
status: resolved | workaround | open
---
# <title>
## Symptom        — observed behavior, since when
## Diagnosis      — commands run + evidence (quoted, brief)
## Root cause    — the actual cause, one paragraph
## Fix           — exact commands/config changes applied, verbatim
## Verification  — how it was proven (incl. reboot survival if relevant)
## Faults hit    — dead ends, surprises, "don't do this again"
```

Fixed headings + frontmatter make it greppable by a future LLM and scannable by
a human. `status: open` entries surface in every future session's status block.

### HANDOFF.md (living state)

Sections: *Now working on* · *Open items* · *Host health* · *Conventions &
gotchas* · *Last session pointer* (link to latest journal entry). Updated by
the agent at session end before commit; never contains secrets.

### `/new-ssh <host>` command (`~/.config/opencode/command/new-ssh.md`)

Mirrors `/new-project`:

1. **Key** — if `~/.ssh/<host>_agent` missing, generate it. Print `.pub` and
   STOP: user adds it on the target (router: `/etc/dropbear/authorized_keys`
   with `--from <CONTROL_PLANE_IP>` restriction if supported; LXC/VPS:
   `authorized_keys`). Resume on confirmation.
2. **Register host** — append the `Host <host>` block to `~/.ssh/config`
   (BatchMode, IdentitiesOnly, ConnectTimeout, ServerAliveInterval). Verify
   `ssh <host> 'echo ok'`.
3. **Scaffold repo** — clone ssh-scaffold to `~/work/<host>`, re-init git,
   remote = `git@github.com:f43d/<host>.git` via `~/.ssh/<host>_deploy`
   (deploy key generated like `/new-project` step 1, user adds it with write
   access).
4. **Fill profile** — ask class (router/server), fill `profile.md` from the
   SSH facts + user answers (services list at minimum).
5. **First commit + push.**
6. **Hand off to the ssh-session skill** for the actual task.

If `~/work/<host>/` already exists, `/new-ssh <host>` skips to a reopen:
read profile + HANDOFF + open journal items, print status block, wait for the
task.

### Router-specific rules (in AGENTS.md of router repos)

- Every remote command runs via `ssh <host> '<cmd>'` (BatchMode alias) — never
  an interactive shell.
- Read-only set the agent may run freely: `logread`, `dmesg`, `uci show|-q
  get` (read), `/etc/init.d/* status`, `ps`, `netstat`/`ss`, `opkg list`,
  `df`/`mount`, `cat` within SAFE_PATHS.
- After an unclean shutdown, check in order (Gemini's checklist, kept):
  stale PIDs in `/var/run`,`/tmp`; CrowdSec SQLite corruption; boot-order race
  (service vs WAN/DNS); overlayfs errors (`dmesg`).
- The agent never pipes a command that both mutates and restarts networking in
  one go; each state change is its own plan step.

## Resolved decisions (from the builder check)

1. **Guardrails are a hybrid gate, not prose only.** Every remote command
   routes through `ssh-guard <host> -- <cmd>` (a small wrapper shipped in the
   scaffold, installed to `~/.local/bin/`): it regex-scans the full command
   string (including compound commands, pipes, and quoted segments) for a hard
   deny-list — reboot, sysupgrade, factory reset, firewall/network/dropbear
   restart, `uci commit`, `opkg install|remove`, flash/erase — and refuses
   with exit code + explanation. Everything else passes through with a
   `session.log` line. It is a tripwire, not a shell parser; plan/go and
   SAFE_PATHS remain instruction-level on top of it. The deny-list lives in
   the host profile so router vs server variants differ.
2. **Router facts:** ImmortalWrt at `<ROUTER_IP>`; control plane `<CONTROL_PLANE_IP>`
   has no key or password access yet. Router onboarding (user adds the agent
   key to `/etc/dropbear/authorized_keys`) is the final step of this build,
   followed by a real end-to-end smoke test. The router-variant profile and
   guard deny-list are validated against the live router, not shipped blind.
3. **Acceptance scope:** scaffold repo + installed `ssh-session` skill +
   `/new-ssh` command + **router onboarded and smoke-tested end-to-end**
   (user does the two manual key adds). Grandfathered hosts: when `/new-ssh`
   finds the host already in `~/.ssh/config`, it reuses that entry and key
   (e.g. `target-test` with `id_agent`); new per-host keys are generated only
   for hosts not yet registered.
4. **Session-end git ritual:** the agent commits locally at session end
   (journal entries must not be lost) and asks the user about pushing to the
   GitHub backup; it never pushes unasked. Skill step 6 corrected accordingly.
5. **Skill lifecycle (builder's call):** scaffold ships a re-runnable
   `install.sh` that copies the skill into `~/.agents/skills/ssh-session/`
   and the command into `~/.config/opencode/command/`; the skill is added to
   `config/skills.manifest.md` so it is restored after an LXC rebuild.

## What is left to the builder (implementation plan)

- Exact file contents: `AGENTS.md` template, `profile.md` templates, skill
  `SKILL.md`, `/new-ssh` command, journal entry template, HANDOFF template.
- Lifecycle scripts worth keeping in minimal form: key-gen wrapper +
  host-registration snippets; activate/deactivate/revoke adapted or dropped
  (decision: **dropped** — standing-access model makes deactivate/revoke rare
  manual ops; document the manual commands in the scaffold README instead of
  shipping scripts).
- Install step: copying the skill into `~/.agents/skills/ssh-session/` and the
  command into `~/.config/opencode/command/`.
- GitHub repo creation for the scaffold + first push (user does the repo +
  deploy-key adds; agent generates keys).
```
