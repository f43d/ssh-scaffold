#!/usr/bin/env bash
# tests/test-ssh-guard.sh — plain-bash harness for bin/ssh-guard (no bats needed).
#
# `ssh` is stubbed via PATH (a script that echoes its args and exits 0) so no
# real SSH happens. Asserts exit codes (3=deny, 0=pass, 4=usage), stdout/stderr,
# and that every pass/refuse call appends one audit-log line shaped
# `<UTC ts> | PASS|DENY | <host> | <cmd>`.
#
# Usage:
#   bash tests/test-ssh-guard.sh                 # run everything
#   bash tests/test-ssh-guard.sh --filter <pat>  # run only cases whose NAME
#                                                # contains <pat> (case-sensitive)

set -euo pipefail
unset SSH_GUARD_LOG SSH_GUARD_DENY 2>/dev/null || true

# --- parse args: --filter <substring> ---
FILTER=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --filter)
            [ "$#" -ge 2 ] || { echo "usage: $0 [--filter <substring>]" >&2; exit 2; }
            FILTER="$2"; shift 2 ;;
        *)
            echo "usage: $0 [--filter <substring>]" >&2; exit 2 ;;
    esac
done

SCRIPT="${BASH_SOURCE[0]:-$0}"
ROOT="$(cd "$(dirname "$SCRIPT")/.." && pwd)"
GUARD="$ROOT/bin/ssh-guard"

if [ -d /tmp/opencode ]; then BASE=/tmp/opencode; else BASE=${TMPDIR:-/tmp}; fi
TMP="$(mktemp -d "$BASE/ssh-guard-test.XXXXXX")"
trap 'rm -r -- "$TMP"' EXIT

BINDIR="$TMP/bin"; mkdir -p "$BINDIR"
cat > "$BINDIR/ssh" <<'STUB'
#!/bin/sh
for a in "$@"; do printf 'ARG:%s\n' "$a"; done
exit 0
STUB
chmod +x "$BINDIR/ssh"

HOST=testhost
PASS=0; FAIL=0; C=0
MATCHED=0
OUT="$TMP/out"; ERR="$TMP/err"; LOGFILE=""

newlog() { C=$((C+1)); LOGFILE="$TMP/n$C.log"; : > "$LOGFILE"; }

# should_run <name> — honour --filter: return 0 if this named case runs,
# 1 if it is skipped (and count it toward MATCHED when it runs).
should_run() {
    if [ -n "$FILTER" ]; then
        case "$1" in
            *"$FILTER"*) MATCHED=$((MATCHED+1)); return 0 ;;
            *) return 1 ;;
        esac
    fi
    return 0
}

run_guard() { # <logfile> <args...> — runs guard; sets global RC, writes $OUT/$ERR
    local logfile="$1"; shift
    RC=0
    if [ -n "${DENY_FILE:-}" ]; then
        PATH="$BINDIR:$PATH" SSH_GUARD_LOG="$logfile" SSH_GUARD_DENY="$DENY_FILE" \
            "$GUARD" "$@" >"$OUT" 2>"$ERR" || RC=$?
    else
        PATH="$BINDIR:$PATH" SSH_GUARD_LOG="$logfile" \
            "$GUARD" "$@" >"$OUT" 2>"$ERR" || RC=$?
    fi
    return 0
}

count() { PASS=$((PASS+1)); printf '  ok     %s\n' "$1"; }
fails() { FAIL=$((FAIL+1)); printf '  FAIL   %s\n' "$1"; }

assert_rc()         { if [ "$RC" -eq "$1" ]; then count "$2"; else fails "$2 (got exit $RC, want $1)"; fi; }
assert_empty()      { if [ ! -s "$1" ]; then count "$2"; else fails "$2 (expected empty, got: $(cat "$1"))"; fi; }
assert_contains()   { if grep -qF -- "$2" "$1"; then count "$3"; else fails "$3 (missing '$2' in $1, got: $(cat "$1"))"; fi; }
assert_line_count() { local n; n=$(wc -l < "$1" | tr -d ' '); if [ "$n" -eq "$2" ]; then count "$3"; else fails "$3 (want $2 lines, got $n: $(cat "$1"))"; fi; }

check_deny() { # <cmd>
    local cmd="$1"
    should_run "refuse: $cmd" || return 0
    newlog
    run_guard "$LOGFILE" "$HOST" -- "$cmd"
    assert_rc 3 "refuse: $cmd"
    assert_empty "$OUT" "  ssh not reached ($cmd)"
    assert_contains "$ERR" "DENIED" "  refusal reason on stderr ($cmd)"
    assert_line_count "$LOGFILE" 1 "  one DENY log line ($cmd)"
    assert_contains "$LOGFILE" " | DENY | $HOST | $cmd" "  log 'DENY | $HOST | $cmd'"
}

check_pass() { # <cmd>
    local cmd="$1"
    should_run "pass: $cmd" || return 0
    newlog
    run_guard "$LOGFILE" "$HOST" -- "$cmd"
    assert_rc 0 "pass: $cmd"
    assert_contains "$OUT" "ARG:$HOST" "  ssh called with host ($cmd)"
    assert_contains "$OUT" "ARG:$cmd" "  ssh called with command ($cmd)"
    assert_empty "$ERR" "  no stderr on pass ($cmd)"
    assert_line_count "$LOGFILE" 1 "  one PASS log line ($cmd)"
    assert_contains "$LOGFILE" " | PASS | $HOST | $cmd" "  log 'PASS | $HOST | $cmd'"
}

echo "== refusal cases (exit 3) =="
check_deny "reboot"
check_deny "logread | grep x; uci commit; echo done"
check_deny "echo ok && /etc/init.d/firewall reload"
check_deny "cat /etc/config/firewall | sysupgrade -n"
check_deny "opkg install busybox"
check_deny "/etc/init.d/dropbear restart"
check_deny "REBOOT"                 # case-insensitive
check_deny "factory reset"          # extra builtin alternative
check_deny "UCI COMMIT"             # case-insensitive \b token
check_deny "dd if=/dev/zero of=/dev/mtd0 bs=4k"   # raw-disk WRITE via dd
check_deny "mkfs.ext4 /dev/sda1"                     # filesystem format
check_deny "echo wipe; dd if=/x of=/dev/sda bs=1M"  # dd write hidden mid-chain

echo "== pass cases (exit 0) =="
check_pass "logread"
check_pass "uci show banip"
check_pass "/etc/init.d/banip status"
check_pass "cat /etc/config/firewall"
check_pass "dd if=/dev/sda1 bs=1 skip=1080 count=2"  # dd READ is a safe diagnostic

echo "== documented false positives (deny by design, pinned) =="
check_deny "cat /etc/sysupgrade.conf"   # path contains deny token 'sysupgrade'
check_deny "cat /proc/mtd"              # path contains deny token 'mtd'

echo "== usage (exit 4) =="
if should_run "usage: no args"; then
    newlog; run_guard "$LOGFILE"
    assert_rc 4 "usage: no args"
    assert_line_count "$LOGFILE" 0 "no log line on usage (no args)"
fi
if should_run "usage: no --"; then
    newlog; run_guard "$LOGFILE" "$HOST"
    assert_rc 4 "usage: no --"
    assert_line_count "$LOGFILE" 0 "no log line on usage (no --)"
fi
if should_run "usage: empty command"; then
    newlog; run_guard "$LOGFILE" "$HOST" --
    assert_rc 4 "usage: empty command"
    assert_line_count "$LOGFILE" 0 "no log line on usage (empty cmd)"
fi

echo "== log: default path (SSH_GUARD_LOG unset) =="
if should_run "default log: pass call"; then
    D="$(mktemp -d "$BASE/ssh-guard-cwd.XXXXXX")"
    RC=0
    ( cd "$D" && PATH="$BINDIR:$PATH" "$GUARD" "$HOST" -- logread >/dev/null 2>"$TMP/deferr" ) || RC=$?
    assert_rc 0 "default log: pass call"
    assert_contains "$D/session.log" " | PASS | $HOST | logread" "default log path ./session.log"
    rm -r -- "$D"
fi

echo "== log: append across calls (pass then deny) =="
if should_run "append: first call passes"; then
    newlog
    run_guard "$LOGFILE" "$HOST" -- "logread"; assert_rc 0 "append: first call passes"
    run_guard "$LOGFILE" "$HOST" -- "reboot";   assert_rc 3 "append: second call denied"
    assert_line_count "$LOGFILE" 2 "append: two lines total"
    assert_contains "$LOGFILE" " | PASS | $HOST | logread" "append: first line PASS"
    assert_contains "$LOGFILE" " | DENY | $HOST | reboot"   "append: second line DENY"
fi

echo "== log: timestamp format (UTC ISO-8601) =="
if should_run "timestamp: pass"; then
    newlog
    run_guard "$LOGFILE" "$HOST" -- "logread"
    assert_rc 0 "timestamp: pass"
    if grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z \| ' "$LOGFILE"; then
        count "timestamp is UTC ISO-8601 (YYYY-MM-DDTHH:MM:SSZ)"
    else
        fails "timestamp format unexpected: $(cat "$LOGFILE")"
    fi
fi

echo "== custom deny-list via SSH_GUARD_DENY (comments + trim + override) =="
DENY_FILE="$TMP/deny.txt"
printf '%s\n' '# comments allowed' '' '^echo secret$' '  opkg upgrade  ' > "$DENY_FILE"
if should_run "custom deny: 'echo secret' matches ^echo secret$"; then
    newlog; run_guard "$LOGFILE" "$HOST" -- "echo secret"
    assert_rc 3 "custom deny: 'echo secret' matches ^echo secret$"
    assert_line_count "$LOGFILE" 1 "custom deny: one DENY line"
fi
if should_run "custom deny: 'opkg upgrade' (line trimmed, overrides builtin)"; then
    newlog; run_guard "$LOGFILE" "$HOST" -- "opkg upgrade"
    assert_rc 3 "custom deny: 'opkg upgrade' (line trimmed, overrides builtin)"
fi
if should_run "custom deny: 'echo hello' allowed"; then
    newlog; run_guard "$LOGFILE" "$HOST" -- "echo hello"
    assert_rc 0 "custom deny: 'echo hello' allowed"
    assert_contains "$OUT" "ARG:echo hello" "custom deny: allowed command reached ssh"
fi
unset DENY_FILE

if [ -n "$FILTER" ] && [ "$MATCHED" -eq 0 ]; then
    echo "no tests matched filter '$FILTER'" >&2
    exit 1
fi

echo
printf 'passed: %d, failed: %d\n' "$PASS" "$FAIL"
if [ "$FAIL" -eq 0 ]; then
    echo "ALL TESTS PASSED"
    exit 0
else
    echo "SOME TESTS FAILED"
    exit 1
fi
