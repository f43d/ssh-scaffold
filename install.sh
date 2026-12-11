#!/usr/bin/env bash
set -euo pipefail

# install.sh — copy the scaffold's three deliverables into their OpenCode V2
# global homes. Idempotent: re-running overwrites the same bytes (no error).
#
#   bin/ssh-guard                  -> $HOME/.local/bin/ssh-guard
#   skills/ssh-session/SKILL.md    -> $HOME/.config/opencode/skills/ssh-session/SKILL.md
#   skills/ssh-session/references/ -> $HOME/.config/opencode/skills/ssh-session/references/
#   commands/new-ssh.md            -> $HOME/.config/opencode/commands/new-ssh.md
#   skills/ssh-session/SKILL.md    -> $HOME/.agents/skills/ssh-session/SKILL.md        (--cross-tool only)
#   skills/ssh-session/references/ -> $HOME/.agents/skills/ssh-session/references/     (--cross-tool only)
#
# Before writing, remove the legacy singular OpenCode paths
# ($HOME/.config/opencode/command/new-ssh.md, $HOME/.config/opencode/skill/ssh-session/)
# so V2 never sees a singular/plural ID collision. The skill and command docs are
# warn-if-absent-and-continue, so the script stays re-runnable mid-build.

CROSS_TOOL=0
for arg in "$@"; do
    case "$arg" in
        --cross-tool) CROSS_TOOL=1 ;;
        *) echo "usage: install.sh [--cross-tool]" >&2; exit 2 ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# copy_references <dest-dir> — install every .md in the skill's references/
# directory into <dest-dir> (idempotent; warn + skip if the source is absent).
copy_references() {
    local dest="$1"
    if [ -d "$SCRIPT_DIR/skills/ssh-session/references" ]; then
        mkdir -p "$dest"
        local ref
        for ref in "$SCRIPT_DIR"/skills/ssh-session/references/*.md; do
            [ -e "$ref" ] || continue
            install -m 0644 "$ref" "$dest/"
            echo "installed $(basename "$ref") -> $dest/$(basename "$ref")"
        done
    else
        echo "warn: skills/ssh-session/references/ not present yet (skipping)" >&2
    fi
}

# --- legacy singular cleanup (V1 OpenCode paths — avoid V2 ID collision) ---
if [ -f "$HOME/.config/opencode/command/new-ssh.md" ]; then
    echo "warn: removing legacy singular command $HOME/.config/opencode/command/new-ssh.md" >&2
    rm -f -- "$HOME/.config/opencode/command/new-ssh.md"
fi
if [ -d "$HOME/.config/opencode/skill/ssh-session" ]; then
    echo "warn: removing legacy singular skill dir $HOME/.config/opencode/skill/ssh-session" >&2
    rm -rf -- "$HOME/.config/opencode/skill/ssh-session"
fi

# --- ssh-guard (always present) ---
mkdir -p "$HOME/.local/bin"
install -m 0755 "$SCRIPT_DIR/bin/ssh-guard" "$HOME/.local/bin/ssh-guard"
echo "installed bin/ssh-guard -> $HOME/.local/bin/ssh-guard"

# --- ssh-session skill (warn if absent) ---
if [ -f "$SCRIPT_DIR/skills/ssh-session/SKILL.md" ]; then
    mkdir -p "$HOME/.config/opencode/skills/ssh-session"
    install -m 0644 "$SCRIPT_DIR/skills/ssh-session/SKILL.md" \
        "$HOME/.config/opencode/skills/ssh-session/SKILL.md"
    echo "installed skills/ssh-session/SKILL.md -> $HOME/.config/opencode/skills/ssh-session/SKILL.md"
    copy_references "$HOME/.config/opencode/skills/ssh-session/references"
else
    echo "warn: skills/ssh-session/SKILL.md not present yet (skipping — re-run after it lands)" >&2
fi

# --- /new-ssh command (warn if absent) ---
if [ -f "$SCRIPT_DIR/commands/new-ssh.md" ]; then
    mkdir -p "$HOME/.config/opencode/commands"
    install -m 0644 "$SCRIPT_DIR/commands/new-ssh.md" \
        "$HOME/.config/opencode/commands/new-ssh.md"
    echo "installed commands/new-ssh.md -> $HOME/.config/opencode/commands/new-ssh.md"
else
    echo "warn: commands/new-ssh.md not present yet (skipping — re-run after it lands)" >&2
fi

# --- cross-tool skill copy (--cross-tool only) ---
if [ "$CROSS_TOOL" -eq 1 ]; then
    if [ -f "$SCRIPT_DIR/skills/ssh-session/SKILL.md" ]; then
        mkdir -p "$HOME/.agents/skills/ssh-session"
        install -m 0644 "$SCRIPT_DIR/skills/ssh-session/SKILL.md" \
            "$HOME/.agents/skills/ssh-session/SKILL.md"
        echo "installed skills/ssh-session/SKILL.md -> $HOME/.agents/skills/ssh-session/SKILL.md"
        copy_references "$HOME/.agents/skills/ssh-session/references"
    else
        echo "warn: skills/ssh-session/SKILL.md not present yet (skipping cross-tool copy)" >&2
    fi
fi
