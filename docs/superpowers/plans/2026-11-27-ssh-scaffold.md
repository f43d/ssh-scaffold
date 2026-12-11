> Status: Historical Design Archive
> Superseded by the V2 hardening plan; do not treat as active spec — read-only.
# ssh-scaffold Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the `ssh-scaffold` template repo (rules, profiles, guard wrapper, skill, `/new-ssh` command) and onboard the ImmortalWrt router end-to-end, giving OpenCode safe, audited, journaled SSH access to remote hosts.

**Architecture:** A template repo at `~/work/opencode-ssh-scaffold` (pushed to `github.com/f43d/ssh-scaffold`). `/new-ssh <host>` clones it into `~/work/<host>/` (or reopens it), fills a `profile.md`, and hands off to the globally-installed `ssh-session` skill, which runs a plan/go protocol with SAFE_PATHS and routes every remote command through `ssh-guard`, a regex deny-list wrapper. Each session ends with a journal entry + `HANDOFF.md` update + local commit.

**Tech Stack:** Bash (scripts, wrapper), Markdown (AGENTS.md, profiles, journal, skill), OpenCode command/skill formats. No new languages, no dependencies beyond coreutils + openssh-client.

**Spec:** `docs/superpowers/specs/2026-11-27-ssh-scaffold-design.md` (same repo, `~/work/opencode-ssh-scaffold/`)

## Global Constraints

- Control plane is `<CONTROL_PLANE_IP>` (agent-lxc); router is `<ROUTER_IP>` (ImmortalWrt, Dropbear, root-only). Never touch the PVE host; never run `pvesh`/`pct`/`qm`.
- Global opencode policies already deny `sudo`, `rm -rf`, `reboot`, `shutdown`, `dd`, `mkfs` — the wrapper adds the *inside-SSH* deny-list the policies cannot see.
- Privileged ops (anything on the host profile's Privileged list) are **user-run only**, printed as copy-paste blocks; agent verifies afterwards with read-only checks.
- Session-end ritual: agent commits locally, asks about push, never pushes unasked.
- Private keys and `.env` contents are never printed, copied, or committed.
- All files ship in the scaffold repo at `~/work/opencode-ssh-scaffold/`; install via `install.sh` copies the skill and command into `~/.agents/skills/` and `~/.config/opencode/command/`.
- Language for all prose: English (matching the existing `/new-project` command style).

## Review Focus

1. **Compound/piped deny-list evasion** — `ssh-guard` must catch `uci commit` hidden inside `cmd1; uci commit; cmd2`, pipes, and `&&`/`||` chains, not just bare commands. Test: a command string with the dangerous token mid-chain must be refused.
2. **Dropbear auth quirks** — BatchMode + key auth against Dropbear can hang or fail differently than OpenSSH. Test: live smoke test in the onboarding task, not just mocks.
3. **`/new-ssh` reopen path** — running `/new-ssh router` a second time must not re-generate keys or duplicate `~/.ssh/config` entries. Test: idempotency check in the command task.
4. **Journal status resurfacing** — an entry with `status: open` must surface in the next session's status block. Test: grep behavior exercised in the skill smoke test.
5. **Grandfathered host reuse** — `/new-ssh` on a host already in `~/.ssh/config` must reuse the existing entry/key and not create `<host>_agent`. Test: unit-test the decision logic in the command task.

---

### Task 1: `ssh-guard` wrapper

**Files:**
- Create: `bin/ssh-guard` (in scaffold repo)
- Test: `tests/test-ssh-guard.bats` (or `tests/test-ssh-guard.sh` if bats unavailable)

**Interfaces:**
- Produces: `ssh-guard <host> -- <cmd>` → exit 0 (ran command, output passed through), exit 3 (refused: denied command; refusal reason on stderr), exit 4 (usage error). Log line appended to `$SSH_GUARD_LOG` (default: `session.log` in repo root — resolved as: `$SSH_GUARD_LOG` if set, else `./session.log`). Reads deny-list from `$SSH_GUARD_DENY` file (one extended-regex per line, `#` comments allowed); if unset, uses the built-in default deny-list (the router variant below).
- Consumes: nothing from other tasks.

**Steps:**

- [ ] **Step 1: Write the failing tests** — `tests/test-ssh-guard.bats` (or plain `sh` harness with an assert function if `bats` is not installed):

```bash
# Refusal cases (exit 3), each with the dangerous token hidden differently:
# 1. bare:            reboot
# 2. mid-chain:       logread | grep x; uci commit; echo done
# 3. &&-chain:        echo ok && /etc/init.d/firewall reload
# 4. pipe segment:    cat /etc/config/firewall | sysupgrade -n
# 5. opkg install:    opkg install busybox
# 6. dropbear rest:   /etc/init.d/dropbear restart
# Pass cases (exit 0, command echo'd by a stubbed ssh):
# 7. logread
# 8. uci show banip
# 9. /etc/init.d/banip status
# 10. cat within safe path
# Edge: usage (no host / no --) → exit 4
# Log: every call (pass or refuse) appends one line to the log file
```

  The test harness stubs `ssh` via `PATH` (a script that prints its args and exits 0) so no real SSH happens in unit tests.

- [ ] **Step 2: Run tests, verify they fail** — `bash tests/test-ssh-guard.sh` (or `bats tests/`). Expected: FAIL, `ssh-guard` not found.

- [ ] **Step 3: Implement `bin/ssh-guard`** — Bash. Parse `<host> -- <cmd...>`; load deny-list (env override → file `$SSH_GUARD_DENY` → built-in default: `reboot|halt|poweroff|sysupgrade|firstboot|factory reset|\buci commit\b|/etc/init\.d/(firewall|network|dropbear) (reload|restart)|opkg (install|remove)\b|flash|erase|mtd\b`); match the **whole command string** case-insensitively (this is what catches compound/piped evasion — the chain `logread; uci commit` contains the token `uci commit` and must be refused *before* ssh ever runs); refuse → exit 3 with the matched pattern on stderr; else exec `ssh <host> '<cmd>'` via the stubbed/real ssh. Append `UTC-timestamp | PASS|DENY | host | cmd` to the log on every call. One design note: match against the full raw command string, not tokenized words — tokenizing BusyBox quoting is out of scope by design (spec: tripwire, not parser).

- [ ] **Step 4: Run tests, verify pass** — Expected: all 10+ cases pass, log lines written.

- [ ] **Step 5: Commit** — `git add bin/ssh-guard tests/ && git commit -m "feat: ssh-guard deny-list wrapper with tests"`.

---

### Task 2: Scaffold repo files (templates + AGENTS.md + install.sh)

**Files:**
- Create: `AGENTS.md` (scaffold repo — install instructions + repo conventions)
- Create: `templates/profile.router.md`, `templates/profile.server.md`
- Create: `templates/HANDOFF.md`, `templates/journal-entry.md`
- Create: `install.sh`
- Create: `README.md`
- Modify: `.gitignore` (create if absent) — ignore nothing generated; `session.log` is committed by design.

**Interfaces:**
- Produces: the file set `/new-ssh` copies into `~/work/<host>/`; `install.sh` copies `skill/ssh-session/SKILL.md` → `~/.agents/skills/ssh-session/SKILL.md` and `command/new-ssh.md` → `~/.config/opencode/command/new-ssh.md` (paths consumed by Tasks 4–5).
- Consumes: Task 1's `bin/ssh-guard` (copied verbatim into host repos by `/new-ssh`).

**Steps:**

- [ ] **Step 1: Write the template files** — exact contents per the spec:
  - `templates/profile.router.md`: fields `Host/IP/Port/User: root/Key/Class: router`, `SAFE_PATHS` (router defaults: `/etc/config`, `/etc/crowdsec`, `/var/log`, `/proc`, `/tmp`, `/root`), `Privileged (user-run only)` list (`uci commit`, `/etc/init.d/{firewall,network,dropbear} reload|restart`, `/etc/init.d/<svc> restart|enable|disable`, `opkg install|remove`, `reboot`, `sysupgrade`), `Deny list` (default router deny-list, one per line, consumed by `ssh-guard` via `SSH_GUARD_DENY`), `Services`, `Quirks`.
  - `templates/profile.server.md`: same fields, `User: agent`, `SAFE_PATHS` defaults (`/home/agent`, `/var/log`, `/proc`, `/etc/os-release`), Privileged list with `sudo …` placeholder marked *user-run only*.
  - `templates/HANDOFF.md`: sections *Now working on / Open items / Host health / Conventions & gotchas / Last session pointer*.
  - `templates/journal-entry.md`: the frontmatter + fixed headings (`Symptom/Diagnosis/Root cause/Fix/Verification/Faults hit`) exactly as the spec's example.
  - `README.md`: what this repo is, how `/new-ssh` uses it, the manual key-add steps for router (dropbear `authorized_keys` with `<CONTROL_PLANE_IP>` from-restriction) and server (`authorized_keys`), manual revoke/teardown commands (documented, not scripted — spec decision), install instructions.
- [ ] **Step 2: Write `install.sh`** — idempotent: copies `bin/ssh-guard` → `~/.local/bin/ssh-guard` (chmod +x), `skill/ssh-session/SKILL.md` → `~/.agents/skills/ssh-session/SKILL.md`, `command/new-ssh.md` → `~/.config/opencode/command/new-ssh.md`. Prints each copy. Safe to re-run.
- [ ] **Step 3: Verify** — run `bash install.sh` twice; second run must succeed and be a no-op diff. `ssh-guard` on `PATH` check: `~/.local/bin/ssh-guard router -- 'logread'` with stubbed ssh prints command.
- [ ] **Step 4: Commit** — `git add -A && git commit -m "feat: scaffold templates, install.sh, README"`.

---

### Task 3: `ssh-session` skill

**Files:**
- Create: `skill/ssh-session/SKILL.md`

**Interfaces:**
- Produces: skill instructions (name `ssh-session`, description triggers on "fix X on the router/host", `/new-ssh` handoff, or explicit invocation). Assumes the host repo layout: `profile.md`, `HANDOFF.md`, `journal/`, `session.log`, `bin/ssh-guard` present in cwd (the host repo).
- Consumes: Task 1's `ssh-guard` (all remote commands route through it), Task 2's `templates/journal-entry.md` + `HANDOFF.md` formats.

**Steps:**

- [ ] **Step 1: Write `skill/ssh-session/SKILL.md`** — frontmatter (name, description, argument-hint `[host]`), body sections:
  1. *Startup*: locate host repo (cwd or `~/work/<host>`), read `profile.md` + `HANDOFF.md`, grep `journal/` for `status: open` and services matching the task; print status block (reachability via `ssh-guard <host> -- 'echo ok'`, services, open items).
  2. *Diagnostics phase (no `go` needed)*: read-only command set the agent may run freely within SAFE_PATHS — router: `logread`, `dmesg`, `uci show`/`uci -q get`, `/etc/init.d/<svc> status`, `ps`, `ss`/`netstat`, `df`, `mount`, `cat` within SAFE_PATHS; after-unclean-shutdown checklist from the spec (stale PIDs in `/var/run`,`/tmp`; CrowdSec SQLite corruption; boot-order race; overlayfs errors via `dmesg`).
  3. *Plan/go protocol*: numbered **Plan:** printed; privileged steps logged to `session.log` **before** asking; user types `go` on its own line; execute exactly that plan via `ssh-guard`; plan changes → new `go`; anything else = new instruction.
  4. *Privileged wall*: anything on the profile's Privileged list (or reboot/firewall/`uci commit`/installs, or anything uncertain) → print copy-paste block for the user to run manually; agent verifies after with read-only check.
  5. *Session end*: append `journal/<date>-<slug>.md` from the template, update `HANDOFF.md` (Last session pointer, Open items, Host health), commit locally with message `journal: <slug>`, ask about push — never push unasked.
  6. *Forbidden*: never read outside SAFE_PATHS, never bypass `ssh-guard`, never run Privileged-list commands, never print/commit keys or secrets.
- [ ] **Step 2: Smoke-verify** — have a subagent (or self-check against the checklist) confirm: every remote command example in the SKILL.md is either read-only-set or behind plan/go; every state-changing example routes through `ssh-guard`.
- [ ] **Step 3: Commit** — `git add skill/ && git commit -m "feat: ssh-session skill (plan/go + SAFE_PATHS + journal ritual)"`.

---

### Task 4: `/new-ssh` command

**Files:**
- Create: `command/new-ssh.md`
- Test: `tests/test-new-ssh-reuse.md` — a checklist-style manual test script (the logic is prompt-driven, not code; the test is a decision-table the executor validates by trace)

**Interfaces:**
- Produces: `/new-ssh <host>` behavior: (a) `~/work/<host>` exists → reopen path; (b) host in `~/.ssh/config` but no repo → repo scaffold + **reuse** existing entry/key; (c) neither → full path: key-gen + STOP for user key-add + config registration.
- Consumes: Task 1 (`bin/ssh-guard` copied into host repo), Task 2 templates.

**Steps:**

- [ ] **Step 1: Write `command/new-ssh.md`** — frontmatter `description: Scaffold or reopen a per-host SSH session repo and start a guarded ssh-session`. Body mirrors `/new-project`'s numbered-with-STOPs style:
  1. If `~/work/<host>` exists (a *reopen*): read profile + HANDOFF + `status: open` journal items, print status, hand off to the `ssh-session` skill. STOP.
  2. If host already in `~/.ssh/config` (b): reuse entry + key (do NOT generate `<host>_agent`); continue to step 4.
  3. Full path (c): if `~/.ssh/<host>_agent` missing → `ssh-keygen -t ed25519 -C "<host>-agent-key" -N "" -f ~/.ssh/<host>_agent`; print `.pub` + the exact manual add instructions (router: dropbear path `/etc/dropbear/authorized_keys`, `chmod 600`, from-restriction `<CONTROL_PLANE_IP>` if supported; server: `authorized_keys`); STOP until user confirms.
  4. Register host in `~/.ssh/config` if absent (BatchMode, IdentitiesOnly, ConnectTimeout 5, ServerAliveInterval 15, StrictHostKeyChecking accept-new) — never duplicate an existing entry; verify `ssh <host> 'echo ok'`.
  5. Scaffold repo: `git clone` ssh-scaffold → `~/work/<host>`, `rm -r .git && git init -b main`, remote `git@github.com:f43d/<host>.git` via `~/.ssh/<host>_deploy` deploy key (generate + STOP for user to add with write access, same as `/new-project` step 1). Class question: ask router or server; copy matching `templates/profile.*.md` → `profile.md`, fill Host/IP/Key, ask for the Services list (must-have) and SAFE_PATHS adjustments.
  6. Copy `bin/ssh-guard` into the host repo (it ships in the scaffold clone already — verify present, else stop).
  7. First commit + push via deploy key (push allowed here: it is the scaffold's own bootstrap, user-directed).
  8. Print status block and hand off to the `ssh-session` skill for the task.
  Include the grandfather decision-table in the command text so the trace test can check it.
- [ ] **Step 2: Verify the decision table** — walk the three cases (a/b/c) in a dry trace against the real `~/.ssh/config`: case (b) with `target-test` must resolve to "reuse entry, no key-gen"; case (c) with a fresh name must resolve to "generate key, STOP". Record the trace output in the task's commit message or a test note.
- [ ] **Step 3: Commit** — `git add command/ tests/ && git commit -m "feat: /new-ssh command with reuse/reopen/full paths"`.

---

### Task 5: Router onboarding + end-to-end smoke test

**Files:**
- Create: `~/work/router/` (the live host repo — first real product of `/new-ssh`)
- Modify: none in scaffold (findings may feed back: deny-list gaps, dropbear quirks → update Task 1–3 files if found)

**Interfaces:**
- Consumes: everything above; the real router at `<ROUTER_IP>`.

**Steps:**

- [ ] **Step 1: Run `/new-ssh router` full path (user in the loop)** — executor runs the command's steps; user does the two manual adds (dropbear `authorized_keys` + GitHub deploy key). Record any dropbear quirks (BatchMode behavior, `--from` restriction support) as they surface.
- [ ] **Step 2: Smoke test** — via `ssh-guard router --` run: `echo ok` (reachability), `logread | tail -20` (log read), `uci show banip | head -5` (read), `/etc/init.d/banip status` + `/etc/init.d/crowdsec status` (service state). Then verify the guard refuses: `ssh-guard router -- 'reboot'` → exit 3. Verify journal ritual: a stub entry with `status: open` in `journal/` resurfaces in a fresh status block.
- [ ] **Step 3: The actual first task (the motivating outage)** — run the diagnostics checklist (spec's router section) against the dead banIP/CrowdSec/report-frontend services; produce a real journal entry with root cause + fix proposal; privileged steps go to the user as copy-paste blocks; user runs them; agent verifies; journal entry + `HANDOFF.md` + local commit. This is the acceptance test — the whole pipeline on the real motivating problem.
- [ ] **Step 4: Fix findings → scaffold** — any deny-list gap or dropbear quirk found in steps 1–3 goes back into `bin/ssh-guard`'s default list or the templates; re-run Task 1 tests; commit + push scaffold updates.
- [ ] **Step 5: Final scaffold push + install re-run** — `bash install.sh` re-run (skill/command refresh), scaffold committed and pushed to `github.com/f43d/ssh-scaffold` (deploy key: `~/.ssh/ssh-scaffold_deploy`, user adds it with write access).

---

### Task 6: skills manifest + wrap-up

**Files:**
- Modify: `~/work/opencode-lxc205/config/skills.manifest.md` (add `ssh-session` entry following the existing entries' format)

**Steps:**

- [ ] **Step 1: Add the manifest entry** — document source repo (`f43d/ssh-scaffold`), install path (`~/.agents/skills/ssh-session/`), re-install command (`bash install.sh` from the scaffold repo).
- [ ] **Step 2: Final verification checklist** — `ssh-guard` unit tests green; `install.sh` idempotent; `/new-ssh` decision trace correct; router smoke test recorded; journal entry from Task 5 committed in `~/work/router/`; scaffold pushed.
- [ ] **Step 3: Commit** — manifest lives in the lxc205 config repo; commit there if that repo tracks it, else note the edit for the user.
