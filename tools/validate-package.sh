#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
fail=0

for f in \
  "$ROOT/rootfs/usr/local/sbin/ollama-pull-model" \
  "$ROOT/rootfs/usr/local/sbin/stateless-preflight"; do
  if sh -n "$f"; then echo "[OK] shell syntax: ${f#"$ROOT/"}"; else fail=1; fi
done

[ "$fail" -eq 0 ] || exit 1
echo 'Validation checks completed.'
