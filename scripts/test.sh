#!/bin/zsh
# Runs the test suite (optionally filtered) and prints the tail of the log.
cd "${0:A:h}/.."
set -- "$@"
if [ -n "$1" ]; then swift test --filter "$1" 2>&1 | tail -40; else swift test 2>&1 | tail -40; fi
