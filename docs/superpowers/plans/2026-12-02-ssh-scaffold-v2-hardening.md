# ssh-scaffold V2 Hardening Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Harden and modernize the `ssh-scaffold` template repo for OpenCode V2 — plural `commands/`/`skills/` dirs, hard guardrail enforcement via `opencode.jsonc`, slimmer modular docs, zero-leak hygiene, and a CI gate — without weakening the existing `bin/ssh-guard` deny-list or the plan/go protocol.

**Architecture:** Keep the existing `bin/ssh-guard` + `templates/` model. Migrate the two distributed docs (`command/`, `skill/`) to OpenCode V2 plural paths, back them with a root `opencode.jsonc` (repo dev) and a `templates/opencode.ssh-workspace.jsonc` (target SSH workspaces) that hard-deny raw `ssh/scp/sftp/rsync` and `~/.ssh/*` reads. Slim the skill into a ≤3 KB core + `references/`, add a lean workspace AGENTS template, sanitize all templates to RFC 5737, and gate everything with shell tests + a GitHub Actions CI.

**Tech Stack:** Bash (guard, install, tests), Markdown (AGENTS/skill/command/templates), JSONC (`opencode.jsonc`), GitHub Actions YAML. No new runtime deps; `shellcheck` is a CI-only tool (not installed locally).

**Spec:** the approved V2-hardening request (S1–S8) in this session, plus two folded decisions: (D1) scrub all real internal IPs to placeholders; (D2) run `shellcheck` via CI only.

## Global Constraints

- Prose in English, terse, numbered steps, STOP where the user must act.
- `bin/ssh-guard`, `install.sh`, and every `tests/*.sh` must be Bash with `set -euo pipefail`.
- **No real internal IPs in any edited/created file.** Use `<ROUTER_IP>` / `<CONTROL_PLANE_IP>` or RFC 5737 (`192.0.2.x`, `198.51.100.x`, `203.0.113.x`). The two real internal IPs (the router and the control plane) must be **removed** from the repo (D1).
- No credentials, tokens, private keys, or `.env` contents committed. `session.log` stays committed by design.
- Root `AGENTS.md` ≤ 110 lines and ≤ 2.5 KB; `templates/AGENTS.ssh-workspace.md` ≤ 60 lines; `skills/ssh-session/SKILL.md` ≤ 3 KB.
- `bin/ssh-guard` interface is unchanged: `ssh-guard <host> -- <cmd...>` only (exit 3/0/4). There are **no** read-only/dry-run/allowlist flags (confirmed in audit) — do not invent any.
- Do **not** commit or push. Present `git status` + `git diff --stat` for review at the end.
- `docs/superpowers/` is historical: after the banner is added (Task 4), the two `2026-11-27-*.md` files are frozen. This new plan file is the active plan.

## Review Focus

1. **Legacy dir collision** — after migration, OpenCode V2 must never see both a singular and plural install (e.g. `~/.config/opencode/command/` + `commands/`) causing an ID collision. → Task 1: install.sh must detect/remove legacy singular paths; pinned by `test-install-and-integrity.sh`.
2. **Raw-ssh policy bypass** — `shell:ssh *` (with the space) must deny bare `ssh <args>` but NOT match `ssh-guard <host> -- <cmd>`. → Task 2: policy strings, pinned by a `test-ssh-guard.sh`-style assertion over the config text and a manual note.
3. **Secret/IP re-leak** — after all edits, `grep -rnE "([0-9]{1,3}\.){3}[0-9]{1,3}"` (minus RFC 5737) and the credential pattern must return zero real hits. → Task 6 sweep + Task 5's `test-install-and-integrity.sh` hygiene check (excludes RFC 5737 ranges).
4. **JSONC syntax break** — a trailing comma or unclosed brace in either config silently breaks OpenCode. → Task 5: `test-install-and-integrity.sh` validates both files' JSONC syntax (comment-strip then parse).
5. **Skill trigger over/under-fire** — the slimmed `ssh-session` description must still fire only for SSH/remote-host work. → Task 3: keep the description specific (verbatim trigger conditions), plus the AGENTS.md recall-check in the final Definition of Done.

---

### Task 1: Migrate to plural dirs + hardened idempotent install.sh (S1)

**Files:**
- Rename (git mv): `command/` → `commands/`, `skill/` → `skills/`
- Rewrite: `install.sh`
- Modify (path refs only): `AGENTS.md`, `README.md`, `commands/new-ssh.md`, `skills/ssh-session/SKILL.md`

**Interfaces:**
- Produces: `install.sh` supporting `[--cross-tool]`, honoring `$HOME`, installing to `~/.config/opencode/commands/new-ssh.md`, `~/.config/opencode/skills/ssh-session/SKILL.md`, `~/.local/bin/ssh-guard`, and (with `--cross-tool`) `~/.agents/skills/ssh-session/SKILL.md`.

- [ ] **Step 1:** `git mv command commands && git mv skill skills`; verify `git status` shows renames pending (no content loss).
- [ ] **Step 2:** Rewrite `install.sh` with `set -euo pipefail`: install the three deliverables to the plural V2 paths above; add `--cross-tool` (extra skill copy to `~/.agents/skills/ssh-session/`); before writing, if legacy singular targets exist (`~/.config/opencode/command/new-ssh.md` or `~/.config/opencode/skill/ssh-session/`), warn to stderr and remove them (so V2 never hits an ID collision); remain idempotent (re-run = same bytes, no error); use `$HOME` not `~`.
- [ ] **Step 3:** Update path refs: `AGENTS.md` layout bullets + install targets (`command/`→`commands/`, `skill/`→`skills/`, `~/.config/opencode/command/`→`commands/`), `README.md` install section + "How it fits together", any `command/new-ssh.md`→`commands/...` and `skill/...`→`skills/...` refs in `commands/new-ssh.md` and `skills/ssh-session/SKILL.md`.
- [ ] **Step 4:** Verify: `HOME=$(mktemp -d) bash install.sh` (no error, files land at expected paths; run twice for idempotency), `bash tests/test-ssh-guard.sh` still green, `bash -n install.sh`.
- [ ] **Step 5:** Commit `git mv` + rewrite.

### Task 2: opencode.jsonc (root) + workspace template (S2)

**Files:**
- Create: `opencode.jsonc`
- Create: `templates/opencode.ssh-workspace.jsonc`
- Modify: `README.md` (optional-mirror note)

**Interfaces:**
- Consumes: Task 1's confirmed `bin/ssh-guard` interface (no flags).
- Produces: two JSONC files.

- [ ] **Step 1:** Verify exact OpenCode V2 config keys (`$schema`, `permissions`/`policies` arrays with `action`/`effect`/`resource`, `compaction` block) against the OpenCode skill/docs; note any delta in the commit message.
- [ ] **Step 2:** Write `opencode.jsonc` — `"$schema": "https://opencode.ai/config.json"`; `permissions` (broad→specific): `external_directory *`=ask, `shell *`=ask, allow `git status/diff/log *`, `bash tests/test-ssh-guard.sh *`, `bash tests/test-install-and-integrity.sh *`, `shellcheck *`; ask `bash install.sh *` and `git push *`. `policies` hard-deny: `shell:ssh *`, `shell:scp *`, `shell:sftp *`, `shell:rsync *`, `read:*/.ssh/*`, `shell:git push --force *`.
- [ ] **Step 3:** Write `templates/opencode.ssh-workspace.jsonc` — same hard-deny policies (forcing all remote access through `ssh-guard`); permissions: `external_directory *`=ask, `shell *`=ask, allow `shell:ssh-guard *` (base), ask on the broad shell; `compaction` `{ "auto": true, "keep": { "tokens": 15000 }, "buffer": "15%" }`.
- [ ] **Step 4:** Add README note: users may mirror the raw-ssh policy block into `~/.config/opencode/opencode.jsonc` (global outranks project).
- [ ] **Step 5:** Verify JSONC syntax (same validator as Task 5). Commit.

### Task 3: Slim SKILL.md + references; audit new-ssh.md (S3)

**Files:**
- Rewrite: `skills/ssh-session/SKILL.md`
- Create: `skills/ssh-session/references/router-playbook.md`, `references/server-playbook.md`, `references/handoff-and-journal.md`
- Modify: `commands/new-ssh.md`

**Interfaces:**
- Consumes: Task 1 rename.
- Produces: `SKILL.md` ≤ 3 KB with valid `name: ssh-session` frontmatter + specific description; three reference files loaded on demand via relative path.

- [ ] **Step 1:** Rewrite `SKILL.md` to a ≤3 KB core that keeps the universal invariants verbatim: mandatory `ssh-guard` routing, pre-flight profile/HANDOFF read, read-only-first diagnostics, plan/go escalation, privileged copy-paste wall, session-end journal+HANDOFF+local-commit, and the "ask before push" rule. Point to `references/*` for device-specific detail.
- [ ] **Step 2:** Move router + server playbooks and the handoff/journal ritual into the three `references/*.md` files (no content loss; keep every command example and deny-list detail).
- [ ] **Step 3:** Audit `commands/new-ssh.md` — confirm **no** `!cmd` blocks, no `$ARGUMENTS`/`subtask` (audit found none; `$1` is prose only). Update to scaffold `templates/AGENTS.ssh-workspace.md` and `templates/opencode.ssh-workspace.jsonc` alongside the existing profile/HANDOFF copies, referencing `templates/*` by path instead of inlining long text.
- [ ] **Step 4:** Verify `wc -c skills/ssh-session/SKILL.md` ≤ 3072; re-run `bash tests/test-ssh-guard.sh`. Commit.

### Task 4: Lean AGENTS.md + workspace AGENTS template + archive (S4/S7)

**Files:**
- Rewrite: `AGENTS.md`
- Create: `templates/AGENTS.ssh-workspace.md`
- Modify (banner only): `docs/superpowers/specs/2026-11-27-ssh-scaffold-design.md`, `docs/superpowers/plans/2026-11-27-ssh-scaffold.md`

**Interfaces:**
- Consumes: Task 1 paths.
- Produces: 7-section `AGENTS.md` ≤110 lines/2.5 KB; workspace template ≤60 lines; two archive banners.

- [ ] **Step 1:** Rewrite `AGENTS.md` to seven sections: what this repo is / layout / install / verified commands (`bash tests/test-ssh-guard.sh`, `bash tests/test-ssh-guard.sh --filter <pat>`, `bash tests/test-install-and-integrity.sh`, `shellcheck ...`, `HOME=$(mktemp -d) bash install.sh`), Prohibitions + alternatives (never connect to real hosts in dev — use the mocked tests), ≥4 Stop-and-Ask triggers (altering `bin/ssh-guard` block/allow lists, changing install.sh target paths, relaxing `opencode.jsonc` policies, a test failing twice), and "docs/superpowers/ is a read-only historical archive".
- [ ] **Step 2:** Write `templates/AGENTS.ssh-workspace.md` (≤60 lines): ssh-guard enforcement, read-only/dry-run inspection before mutation, zero-secret persistence, stop-and-ask for firewall/routing/sshd_config/reboot/destructive ops, profile-vs-live drift.
- [ ] **Step 3:** Prepend a 2-line `> Status: Historical Design Archive` banner to both `2026-11-27-*.md` files (as D1: also replace the two real IPs within them — see Task 6).
- [ ] **Step 4:** Verify `wc -l -c AGENTS.md` ≤ 110/2560 and `templates/AGENTS.ssh-workspace.md` ≤ 60 lines. Commit.

### Task 5: test --filter, install/integrity test, CI (S6)

**Files:**
- Modify: `tests/test-ssh-guard.sh`
- Create: `tests/test-install-and-integrity.sh`
- Create: `.github/workflows/ci.yml`

**Interfaces:**
- Consumes: Task 1 (`--filter`, `set -euo pipefail`), Task 2 (both JSONC files), Task 4 (`AGENTS.md` limits).

- [ ] **Step 1:** In `tests/test-ssh-guard.sh`, change `set -u` → `set -euo pipefail` (guard each intentional non-zero exit via `run_guard` already capturing `$?`), and add `--filter <substring>` so a single test (the `check_*` label contains the substring) runs alone. Preserve every existing assertion.
- [ ] **Step 2:** Write `tests/test-install-and-integrity.sh`: install into a `mktemp -d` fake `$HOME`; assert legacy singular-dir cleanup + idempotency (run twice); validate both `opencode.jsonc` and `templates/opencode.ssh-workspace.jsonc` JSONC syntax (strip `//` and `/* */` then parse with `python3 -m json.tool` or `node`); assert `AGENTS.md` ≤ 150 lines + required paths exist; run the secret/private-IP hygiene grep excluding RFC 5737 ranges (expect zero real hits).
- [ ] **Step 3:** Write `.github/workflows/ci.yml` running: `bash tests/test-ssh-guard.sh`, `bash tests/test-install-and-integrity.sh`, `shellcheck bin/ssh-guard install.sh tests/*.sh`.
- [ ] **Step 4:** Run both test suites locally; run `bash -n` on all `.sh`. Skip shellcheck locally (not installed — D2) and note it. Commit.

### Task 6: Zero-leak sweep + web/SSOT (S5/S8)

**Files:**
- Modify: `templates/profile.router.md`, `templates/profile.server.md`, `templates/HANDOFF.md`, `templates/journal-entry.md`
- Modify: `.gitignore`
- Create: `CLAUDE.md`, `.github/CODEOWNERS`
- Modify (IP scrub only): `README.md`, `AGENTS.md`, `commands/new-ssh.md`, `docs/superpowers/*`

**Interfaces:**
- Consumes: all prior tasks' content.

- [ ] **Step 1:** In `templates/*.md`, replace `192.168.x.x` with an RFC 5737 IP (e.g. `192.0.2.10`) and add explicit "never store passwords/keys in profile/HANDOFF/journal" lines where missing.
- [ ] **Step 2:** Sweep the whole repo: remove the two real IPs from `README.md`, `AGENTS.md`, `commands/new-ssh.md`, and both `docs/superpowers/*` files, replacing with `<ROUTER_IP>`/`<CONTROL_PLANE_IP>`.
- [ ] **Step 3:** Harden `.gitignore`: `CLAUDE.local.md`, `AGENTS.override.md`, `opencode.local.jsonc`, `.env`, `.env.*`, `!.env.example`, `*.key`, `*.pem`, `*.log`, `.superpowers/`.
- [ ] **Step 4:** Create root `CLAUDE.md` containing only `@AGENTS.md` (plain file, not symlink); `.github/CODEOWNERS` assigning `@f43d` to rule/config/guardrail paths.
- [ ] **Step 5:** Re-run the hygiene grep (exclude RFC 5737 + docs references already scrubbed); expect zero real IPs/creds. Re-run both test suites. Commit.

---

## Definition of Done (verify after all tasks, no tail/head masking exit codes)

- `bash tests/test-ssh-guard.sh`
- `bash tests/test-ssh-guard.sh --filter <real_test_name>`
- `bash tests/test-install-and-integrity.sh`
- `shellcheck bin/ssh-guard install.sh tests/*.sh` (CI; locally skipped — D2)
- `wc -l -c AGENTS.md templates/AGENTS.ssh-workspace.md` and `wc -c skills/ssh-session/SKILL.md`
- Secret/private-IP scan → 0 real findings
- Fresh-context recall of Commands/Prohibitions/Stop-and-Ask from new `AGENTS.md` + workspace template
- `git status` + `git diff --stat` for human review (no commit/push to main)
