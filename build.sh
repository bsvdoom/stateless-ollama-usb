#!/usr/bin/env bash
# Build the stateless Ollama ISO inside a pinned Arch Linux container.
#
# Usage: ./build.sh [PROFILE_DIR]      (default: profile, relative to the repo)
# Output: out/<iso_name>-<date>-x86_64.iso
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")" && pwd)
set -a
# shellcheck source=versions.env
. "$ROOT/versions.env"
set +a

PROFILE=${1:-profile}
[ -f "$ROOT/$PROFILE/profiledef.sh" ] || { echo "build.sh: no profiledef.sh in $PROFILE" >&2; exit 1; }

mkdir -p "$ROOT/out" "$ROOT/cache/pacman-pkg"
"$ROOT/tools/fetch-ollama.sh"

# --privileged: pacstrap needs mount/chroot inside the container.
docker run --rm --privileged \
  -v "$ROOT:/src:ro" \
  -v "$ROOT/out:/out" \
  -v "$ROOT/cache/pacman-pkg:/var/cache/pacman/pkg" \
  -e ARCH_SNAPSHOT -e OLLAMA_VERSION -e PROFILE="$PROFILE" \
  -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
  "$ARCH_IMAGE" bash /src/tools/builder.sh

ls -lh "$ROOT/out"/*.iso
