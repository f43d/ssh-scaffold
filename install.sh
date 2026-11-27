#!/usr/bin/env bash
set -euo pipefail

# install.sh — copy the scaffold's three deliverables into their global homes.
# Idempotent: re-running overwrites the same bytes, so a second run is a no-op.
#
#   bin/ssh-guard              -> ~/.local/bin/ssh-guard                 (chmod +x)
#   skill/ssh-session/SKILL.md -> ~/.agents/skills/ssh-session/SKILL.md
#   command/new-ssh.md         -> ~/.config/opencode/command/new-ssh.md
#
# The skill and command are produced by later build tasks; if either is absent
# this script warns and continues (never fails), so it stays re-runnable both
# during the build and after those tasks land.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- ssh-guard (always present — Task 1) ---
mkdir -p "$HOME/.local/bin"
install -m 0755 "$SCRIPT_DIR/bin/ssh-guard" "$HOME/.local/bin/ssh-guard"
echo "installed bin/ssh-guard -> $HOME/.local/bin/ssh-guard"

# --- ssh-session skill (Task 3 — warn if absent) ---
if [ -f "$SCRIPT_DIR/skill/ssh-session/SKILL.md" ]; then
    mkdir -p "$HOME/.agents/skills/ssh-session"
    install -m 0644 "$SCRIPT_DIR/skill/ssh-session/SKILL.md" \
        "$HOME/.agents/skills/ssh-session/SKILL.md"
    echo "installed skill/ssh-session/SKILL.md -> $HOME/.agents/skills/ssh-session/SKILL.md"
else
    echo "warn: skill/ssh-session/SKILL.md not present yet (skipping — re-run after it lands)" >&2
fi

# --- /new-ssh command (Task 4 — warn if absent) ---
if [ -f "$SCRIPT_DIR/command/new-ssh.md" ]; then
    mkdir -p "$HOME/.config/opencode/command"
    install -m 0644 "$SCRIPT_DIR/command/new-ssh.md" \
        "$HOME/.config/opencode/command/new-ssh.md"
    echo "installed command/new-ssh.md -> $HOME/.config/opencode/command/new-ssh.md"
else
    echo "warn: command/new-ssh.md not present yet (skipping — re-run after it lands)" >&2
fi