#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
fail=0

for f in \
  "$ROOT/profile/airootfs/usr/local/sbin/ollama-console" \
  "$ROOT/profile/airootfs/usr/local/sbin/ollama-pull-model" \
  "$ROOT/profile/airootfs/usr/local/sbin/stateless-preflight" \
  "$ROOT/build.sh" "$ROOT/tools/builder.sh" "$ROOT/tools/fetch-ollama.sh" "$ROOT/tools/test-qemu.sh"; do
  if bash -n "$f"; then echo "[OK] syntax: ${f#"$ROOT/"}"; else fail=1; fi
done

if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -S warning "$ROOT/profile/airootfs/usr/local/sbin/"* && echo '[OK] shellcheck' || fail=1
fi

[ "$fail" -eq 0 ] || exit 1
echo 'Validation checks completed.'
