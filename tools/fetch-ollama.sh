#!/usr/bin/env bash
# Download the pinned Ollama release, verify it, prune unused GPU backends and stage it
# for the ISO. Result: cache/ollama/<version>/stage/usr/local/{bin,lib}/ollama...
# build.sh calls this; it is a no-op when the stage already exists.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
set -a
# shellcheck source=../versions.env
. "$ROOT/versions.env"
set +a
: "${OLLAMA_VERSION:?}" "${OLLAMA_SHA256:?}"

DIR="$ROOT/cache/ollama/$OLLAMA_VERSION"
TARBALL="$DIR/ollama-linux-amd64.tar.zst"
STAGE="$DIR/stage"
URL="https://github.com/ollama/ollama/releases/download/v$OLLAMA_VERSION/ollama-linux-amd64.tar.zst"

if [ -x "$STAGE/usr/local/bin/ollama" ] && [ "$(cat "$DIR/stage.prune" 2>/dev/null)" = "$OLLAMA_PRUNE" ]; then
  echo "fetch-ollama: using staged $OLLAMA_VERSION ($(du -sh "$STAGE" | cut -f1))"
  exit 0
fi

mkdir -p "$DIR"
if ! echo "$OLLAMA_SHA256  $TARBALL" | sha256sum -c --status 2>/dev/null; then
  echo "fetch-ollama: downloading $URL"
  curl -fL --retry 3 -o "$TARBALL.part" "$URL"
  mv "$TARBALL.part" "$TARBALL"
fi
echo "$OLLAMA_SHA256  $TARBALL" | sha256sum -c - || { echo "fetch-ollama: sha256 mismatch" >&2; exit 1; }

rm -rf "$STAGE"
mkdir -p "$STAGE/usr/local"
tar --zstd -xf "$TARBALL" -C "$STAGE/usr/local"
for p in $OLLAMA_PRUNE; do
  rm -rf "${STAGE:?}/usr/local/$p"
done
echo "$OLLAMA_PRUNE" > "$DIR/stage.prune"
echo "fetch-ollama: staged $OLLAMA_VERSION ($(du -sh "$STAGE" | cut -f1)), pruned: $OLLAMA_PRUNE"
