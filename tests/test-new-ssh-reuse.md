# test-new-ssh-reuse — `/new-ssh` decision-table trace

Manual, prompt-driven test. The logic under test lives in `commands/new-ssh.md` (its
decision table + steps 1–4); there is no executable CLI to run. The executor does a
**paper walk-through**: read the real `~/.ssh/config` and `~/work/`, resolve each
case against the command's decision table, and record the verdict. **No real SSH, no
key generation, no file writes outside the repo** — `ssh-keygen`/`ssh`/`git` are only
reasoned about, never invoked.

## Decision table under test (from `commands/new-ssh.md`)

| If | Then |
|----|------|
| (a) `~/work/<host>/` exists | reopen — read state, print status, hand off to `ssh-session`. No key-gen, no config change. |
| (b) `<host>` already in `~/.ssh/config` | reuse the existing entry + key. Do NOT generate `~/.ssh/<host>_agent`. |
| (c) neither | full path — generate `~/.ssh/<host>_agent`, STOP for the user key-add, then register + scaffold. |

The command checks (a) → (b) → (c) in that order; the `~/.ssh/config` idempotency
guard in step 4 ("never duplicate an existing entry") is the second line of defense
for case (b).

## Trace (recorded 2026-11-27, against the live control-plane state)

### Case (a) — existing dir → reopen

- Test name: `target-test` (dir `~/work/target-test/` exists — contains only an
  `AGENTS.md`, **not** a scaffold repo: no `profile.md`/`HANDOFF.md`/`journal/`).
- Walk: step 1 first — dir exists, but the scaffold-repo check fails.
- Verdict: `STOP and ask the user how to proceed` (guard against clobbering a
  non-scaffold dir) — **not** silent reopen, **no** key-gen, **no** config change. ✔

  > Note: exercising the pure (a) reopen on a real scaffold repo needs a host that has
  > completed a prior `/new-ssh`; none exists yet (Task 5 is the first). The
  > non-scaffold-dir guard is the correct observable for the current state, and it is
  > the part of (a) that would otherwise destroy user data.

### Case (b) — in `~/.ssh/config`, no scaffold dir → reuse, no key-gen

- Test name: `target-test` (assuming `~/work/target-test/` were *not* present, or for
  any other already-registered host; `target-test` appears in `~/.ssh/config` as
  `Host target-test` → `User agent`, `IdentityFile ~/.ssh/id_agent`).
- Walk: step 2 — `Host target-test` matched → reuse entry + key; skip step 3; step 4 →
  no append (entry already present).
- Verdict: **reuse entry, no `<host>_agent` key-gen**. ✔
- Expected key: `~/.ssh/id_agent` (the existing entry), re-used as-is.

### Case (c) — fresh name → generate key, STOP

- Test name: `router` (not in `~/.ssh/config`; `~/work/router/` does not exist;
  `~/.ssh/router_agent` does not exist).
- Walk: step 1 → no dir; step 2 → no config entry; step 3 → key missing → run
  `ssh-keygen -t ed25519 -C "router-agent-key" -N "" -f ~/.ssh/router_agent`, print
  `.pub`, STOP until the user adds it.
- Verdict: **generate key, STOP** for the user key-add. ✔

### Idempotency / anti-duplication checks

- [ ] Case (c) re-run after full path → dir exists → falls back to (a) reopen; config
      entry already present → step 4 skips append. No duplicate `Host` block. (Follow-up
      after Task 5 creates the first real host repo.)
- [ ] Case (b) must never write `~/.ssh/<host>_agent` — step 2 explicitly skips step 3.

## Summary

| Case | Name | Verdict | Pass |
|------|------|---------|------|
| (a) | `target-test` (non-scaffold dir) | STOP, ask (guard) | ✔ |
| (b) | `target-test` (in config) | reuse entry, no key-gen | ✔ |
| (c) | `router` (fresh) | generate key, STOP | ✔ |