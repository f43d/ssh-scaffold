#!/usr/bin/env bash
# tests/test-install-and-integrity.sh — plain-bash integrity suite (no network).
#
# Installs into a sandboxed fake $HOME, then asserts the install:
#   - lands the plural (OpenCode V2) deliverables and the skill's references/,
#   - removes the legacy singular V1 paths,
#   - is idempotent (byte-identical re-run),
#   - ships the skill cross-tool (--cross-tool).
# Then it validates the repo's JSONC files, docs, required paths, and a
# private-IP / credential hygiene grep (RFC 5737 ranges are allowed by design).

set -euo pipefail

SCRIPT="${BASH_SOURCE[0]:-$0}"
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/install-integrity.XXXXXX")"
trap 'rm -rf -- "$TMP"' EXIT
H="$TMP/home"
mkdir -p "$H"

PASS=0; FAIL=0
count() { PASS=$((PASS+1)); printf '  ok     %s\n' "$1"; }
fails() { FAIL=$((FAIL+1)); printf '  FAIL   %s\n' "$1"; }

assert_present() { if [ -e "$1" ]; then count "present: $1"; else fails "missing: $1"; fi; }
assert_exec()    { if [ -x "$1" ]; then count "executable: $1"; else fails "not executable: $1"; fi; }
assert_absent()  { if [ ! -e "$1" ]; then count "absent (cleaned): $1"; else fails "should be absent: $1"; fi; }
assert_eq()      { if [ "$2" = "$1" ]; then count "$3"; else fails "$3 (got '$2', want '$1')"; fi; }

# run_install — runs install.sh inside the sandboxed $HOME; exit code in $RC.
run_install() {
    RC=0
    HOME="$H" bash "$ROOT/install.sh" "$@" >"$TMP/install.log" 2>&1 || RC=$?
}

# --- 1. first install: plural deliverables + references/ ---
echo "== install (first run): plural deliverables =="
run_install
assert_eq 0 "$RC" "install.sh exits 0 (first run)"
assert_present "$H/.local/bin/ssh-guard"
assert_exec "$H/.local/bin/ssh-guard"
assert_present "$H/.config/opencode/commands/new-ssh.md"
assert_present "$H/.config/opencode/skills/ssh-session/SKILL.md"
# Part 2 proof: references/ ships alongside SKILL.md.
assert_present "$H/.config/opencode/skills/ssh-session/references/router-playbook.md"
assert_present "$H/.config/opencode/skills/ssh-session/references/server-playbook.md"
assert_present "$H/.config/opencode/skills/ssh-session/references/handoff-and-journal.md"

# --- 2. legacy singular cleanup + idempotency (second run) ---
echo "== legacy singular cleanup + idempotency =="
mkdir -p "$H/.config/opencode/command" "$H/.config/opencode/skill/ssh-session"
printf 'LEGACY COMMAND\n' > "$H/.config/opencode/command/new-ssh.md"
printf 'LEGACY SKILL\n'  > "$H/.config/opencode/skill/ssh-session/SKILL.md"
BEFORE="$(sha256sum "$H/.config/opencode/skills/ssh-session/SKILL.md")"
run_install
assert_eq 0 "$RC" "install.sh exits 0 (second run)"
assert_absent "$H/.config/opencode/command/new-ssh.md"
assert_absent "$H/.config/opencode/skill/ssh-session/SKILL.md"
assert_present "$H/.config/opencode/commands/new-ssh.md"
assert_present "$H/.config/opencode/skills/ssh-session/SKILL.md"
AFTER="$(sha256sum "$H/.config/opencode/skills/ssh-session/SKILL.md")"
assert_eq "$BEFORE" "$AFTER" "idempotent: SKILL.md byte-identical across runs"

# --- 3. --cross-tool ---
echo "== --cross-tool =="
run_install --cross-tool
assert_eq 0 "$RC" "install.sh --cross-tool exits 0"
assert_present "$H/.agents/skills/ssh-session/SKILL.md"
assert_present "$H/.agents/skills/ssh-session/references/router-playbook.md"

# --- 4. JSONC syntax (strip // and /* */, then parse) ---
echo "== JSONC validation =="
cat > "$TMP/strip_jsonc.py" <<'PY'
import sys
def strip(text):
    out=[]; i=0; n=len(text); s=False
    while i<n:
        c=text[i]
        if s:
            out.append(c)
            if c=='\\' and i+1<n:
                out.append(text[i+1]); i+=2; continue
            if c=='"': s=False
            i+=1; continue
        if c=='"': s=True; out.append(c); i+=1; continue
        if c=='/' and i+1<n and text[i+1]=='/':
            while i<n and text[i]!='\n': i+=1
            continue
        if c=='/' and i+1<n and text[i+1]=='*':
            i+=2
            while i+1<n and not (text[i]=='*' and text[i+1]=='/'): i+=1
            i+=2; continue
        out.append(c); i+=1
    return ''.join(out)
print(strip(sys.stdin.read()))
PY
for jc in "opencode.jsonc" "templates/opencode.ssh-workspace.jsonc"; do
    if python3 "$TMP/strip_jsonc.py" < "$ROOT/$jc" | python3 -m json.tool >/dev/null 2>&1; then
        count "JSONC valid: $jc"
    else
        fails "JSONC invalid: $jc"
    fi
done

# --- 4b. guardrail policy strings (pin the load-bearing trailing spaces) ---
echo "== guardrail deny/allow literals =="
DENY_LITERALS=(
    'shell:ssh *'
    'shell:scp *'
    'shell:sftp *'
    'shell:rsync *'
    'read:*/.ssh/*'
    'shell:git push --force *'
    'shell:git push -f *'
)
for jc in "opencode.jsonc" "templates/opencode.ssh-workspace.jsonc"; do
    for lit in "${DENY_LITERALS[@]}"; do
        if grep -qF -- "$lit" "$ROOT/$jc"; then
            count "deny literal present in $jc: $lit"
        else
            fails "deny literal missing in $jc: $lit"
        fi
    done
done
if grep -qF -- 'ssh-guard *' "$ROOT/templates/opencode.ssh-workspace.jsonc"; then
    count "allow literal present in templates/opencode.ssh-workspace.jsonc: ssh-guard *"
else
    fails "allow literal missing in templates/opencode.ssh-workspace.jsonc: ssh-guard *"
fi

# --- 5. docs + required paths ---
echo "== docs + required paths =="
LINES=$(wc -l < "$ROOT/AGENTS.md" | tr -d ' ')
if [ "$LINES" -le 110 ]; then
    count "AGENTS.md <= 110 lines ($LINES)"
else
    fails "AGENTS.md too long ($LINES > 110)"
fi
SKILL_BYTES=$(wc -c < "$ROOT/skills/ssh-session/SKILL.md" | tr -d ' ')
if [ "$SKILL_BYTES" -le 3072 ]; then
    count "SKILL.md <= 3072 bytes ($SKILL_BYTES)"
else
    fails "SKILL.md too large ($SKILL_BYTES > 3072)"
fi
for p in \
    bin/ssh-guard \
    skills/ssh-session/SKILL.md \
    skills/ssh-session/references/router-playbook.md \
    commands/new-ssh.md \
    templates/profile.router.md \
    templates/opencode.ssh-workspace.jsonc \
    templates/AGENTS.ssh-workspace.md \
    opencode.jsonc; do
    assert_present "$ROOT/$p"
done

# --- 6. hygiene: private IPs + credential material ---
# Positive-control fixtures below are synthesized ("192.168.%d.1") so the literal
# private-IP / credential string never appears in this file. That lets the grep
# scan the whole repo — tests/ included — without excluding it, so a real secret
# committed to a test would still be caught.
echo "== hygiene (private IPs + credentials) =="
IP_PAT='(^|[^0-9.])(10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3})([^0-9]|$)'
IP_HITS="$(grep -rnE "$IP_PAT" --exclude-dir=.git --exclude-dir=.superpowers --exclude=profile.md --exclude=HANDOFF.md --exclude=deny.list --exclude-dir=journal --exclude=session.log "$ROOT" || true)"
if [ -n "$IP_HITS" ]; then
    fails "private-IP leak: $(printf '%s' "$IP_HITS" | tr '\n' ' ')"
else
    count "no RFC1918 private IPs"
fi
CRED_PAT='(-----BEGIN [A-Z ]*PRIVATE KEY-----|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16})'
CRED_HITS="$(grep -rnE "$CRED_PAT" --exclude-dir=.git --exclude-dir=.superpowers --exclude=profile.md --exclude=HANDOFF.md --exclude=deny.list --exclude-dir=journal --exclude=session.log "$ROOT" || true)"
if [ -n "$CRED_HITS" ]; then
    fails "credential leak: $(printf '%s' "$CRED_HITS" | tr '\n' ' ')"
else
    count "no credential material"
fi

# --- 6b. hygiene pattern positive controls (a broken pattern can't silently pass) ---
printf '192.168.%d.1\n' 0 > "$TMP/pos_ip.txt"
if grep -qE "$IP_PAT" "$TMP/pos_ip.txt"; then
    count "IP pattern catches a real private IP (positive control)"
else
    fails "IP pattern missed a real private IP (broken pattern)"
fi
printf '192.0.2.10\n' > "$TMP/neg_ip.txt"
if grep -qE "$IP_PAT" "$TMP/neg_ip.txt"; then
    fails "IP pattern matched RFC 5737 192.0.2.10 (should not)"
else
    count "IP pattern ignores RFC 5737 192.0.2.10 (negative control)"
fi
printf 'ghp_%s\n' 'abcdefghijklmnopqrstuvwxyz0123456789' > "$TMP/pos_cred.txt"
if grep -qE "$CRED_PAT" "$TMP/pos_cred.txt"; then
    count "cred pattern catches ghp_ token (positive control)"
else
    fails "cred pattern missed ghp_ token (broken pattern)"
fi

echo
printf 'passed: %d, failed: %d\n' "$PASS" "$FAIL"
if [ "$FAIL" -eq 0 ]; then
    echo "ALL CHECKS PASSED"
    exit 0
else
    echo "SOME CHECKS FAILED"
    exit 1
fi
