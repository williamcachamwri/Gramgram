#!/usr/bin/env bash
set -euo pipefail

if pgrep -x "Gramgram" >/dev/null 2>&1; then
  pkill -TERM -x "Gramgram" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7; do
    if ! pgrep -x "Gramgram" >/dev/null 2>&1; then
      break
    fi
    sleep 0.1
  done
  if pgrep -x "Gramgram" >/dev/null 2>&1; then
    pkill -9 -x "Gramgram" 2>/dev/null || true
  fi
fi

echo "Stopped running Gramgram instances (if any)."
