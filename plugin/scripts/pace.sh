#!/bin/bash
# Prints the Eevn pace line as Claude Code hook JSON. Silent (exit 0) when the
# CLI is not installed, so the hook never blocks a session.
BIN="${TAKTI_BIN:-${HILJAA_BIN:-$HOME/.local/bin/eevn}}"
[ -x "$BIN" ] || BIN="$HOME/.local/bin/takti"
[ -x "$BIN" ] || BIN="$HOME/.local/bin/hiljaa"
[ -x "$BIN" ] || exit 0
OUT=$("$BIN" hook "${1:-start}" 2>/dev/null) || exit 0
printf '%s\n' "$OUT"
