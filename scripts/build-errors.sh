#!/bin/zsh
# Debug build; prints unique compiler errors and the last status line.
cd "${0:A:h}/.."
out=$(swift build 2>&1)
print -r -- "$out" | grep -E "error:" | grep -v "Build failed" | sort -u | head -15
print -r -- "$out" | tail -1
