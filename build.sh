#!/usr/bin/env bash
# Build the stateless Ollama ISO inside a pinned Arch Linux container.
#
# Usage: ./build.sh [--dev] [PROFILE_DIR]      (default: profile, relative to the repo)
#   --dev   adds SSH (key-only root login) from profile-dev/; needs dev/authorized_keys
#           (your public key) or DEV_AUTHORIZED_KEYS=/path/to/keys. The SSH host key is
#           generated once into dev/ so the fingerprint stays the same across builds.
#   OLLAMA_HOSTNAME=ollama-stack-1 ./build.sh   overrides the mDNS hostname (default from stateless.env)
# Output: out/stateless-ollama[-dev]-<date>-x86_64.iso
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")" && pwd)
set -a
# shellcheck source=versions.env
. "$ROOT/versions.env"
set +a

DEV=0
if [ "${1:-}" = "--dev" ]; then DEV=1; shift; fi
PROFILE=${1:-profile}
[ -f "$ROOT/$PROFILE/profiledef.sh" ] || { echo "build.sh: no profiledef.sh in $PROFILE" >&2; exit 1; }

dev_mounts=()
if [ "$DEV" = 1 ]; then
  keys=${DEV_AUTHORIZED_KEYS:-$ROOT/dev/authorized_keys}
  [ -s "$keys" ] || {
    echo "build.sh: --dev needs your SSH public key in dev/authorized_keys" >&2
    echo "          e.g.  mkdir -p dev && cp <your key>.pub dev/authorized_keys" >&2
    exit 1
  }
  mkdir -p "$ROOT/dev"
  [ -f "$ROOT/dev/ssh_host_ed25519_key" ] ||
    ssh-keygen -q -t ed25519 -N '' -C ollama-usb-dev -f "$ROOT/dev/ssh_host_ed25519_key"
  dev_mounts=(
    -v "$(realpath -- "$keys"):/devsecrets/authorized_keys:ro"
    -v "$ROOT/dev/ssh_host_ed25519_key:/devsecrets/ssh_host_ed25519_key:ro"
    -v "$ROOT/dev/ssh_host_ed25519_key.pub:/devsecrets/ssh_host_ed25519_key.pub:ro"
  )
fi

mkdir -p "$ROOT/out" "$ROOT/cache/pacman-pkg"
"$ROOT/tools/fetch-ollama.sh"

# --privileged: pacstrap needs mount/chroot inside the container.
docker run --rm --privileged \
  -v "$ROOT:/src:ro" \
  -v "$ROOT/out:/out" \
  -v "$ROOT/cache/pacman-pkg:/var/cache/pacman/pkg" \
  "${dev_mounts[@]}" \
  -e ARCH_SNAPSHOT -e OLLAMA_VERSION -e PROFILE="$PROFILE" -e DEV="$DEV" \
  -e OLLAMA_HOSTNAME="${OLLAMA_HOSTNAME:-}" \
  -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
  "$ARCH_IMAGE" bash /src/tools/builder.sh

# Size gate: the ISO must fit the 4 GB stick (≈3.7 GiB usable) with a safety margin
LIMIT=$((3584 * 1024 * 1024))   # 3.5 GiB
iso=$(ls -t "$ROOT/out"/*.iso | head -1)
cat "${iso%.iso}.sizes.txt"
size=$(stat -c %s "$iso")
if [ "$size" -gt "$LIMIT" ]; then
  echo "build.sh: ERROR: $(basename "$iso") is $((size / 1048576)) MiB, over the 3.5 GiB limit for a 4 GB stick" >&2
  exit 1
fi
echo "OK: $(basename "$iso") is $((size / 1048576)) MiB (limit 3584 MiB)"
