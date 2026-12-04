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

# --- 5. docs + required paths ---
echo "== docs + required paths =="
LINES=$(wc -l < "$ROOT/AGENTS.md" | tr -d ' ')
if [ "$LINES" -le 150 ]; then
    count "AGENTS.md <= 150 lines ($LINES)"
else
    fails "AGENTS.md too long ($LINES > 150)"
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
echo "== hygiene (private IPs + credentials) =="
IP_PAT='(^|[^0-9.])(10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3})([^0-9]|$)'
IP_HITS="$(grep -rnE "$IP_PAT" --exclude-dir=.git --exclude-dir=.superpowers "$ROOT" || true)"
if [ -n "$IP_HITS" ]; then
    fails "private-IP leak: $(printf '%s' "$IP_HITS" | tr '\n' ' ')"
else
    count "no RFC1918 private IPs"
fi
CRED_PAT='(-----BEGIN [A-Z ]*PRIVATE KEY-----|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16})'
CRED_HITS="$(grep -rnE "$CRED_PAT" --exclude-dir=.git --exclude-dir=.superpowers "$ROOT" || true)"
if [ -n "$CRED_HITS" ]; then
    fails "credential leak: $(printf '%s' "$CRED_HITS" | tr '\n' ' ')"
else
    count "no credential material"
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