#!/usr/bin/env bash
# Runs INSIDE the builder container started by build.sh. All paths are container paths:
#   /src  repo (read-only)   /out  ISO output   /var/cache/pacman/pkg  shared package cache
set -euo pipefail
: "${ARCH_SNAPSHOT:?}" "${OLLAMA_VERSION:?}" "${PROFILE:?}" "${HOST_UID:?}" "${HOST_GID:?}"

# Every package (builder tools and ISO contents) comes from the pinned archive snapshot;
# the profile's pacman.conf includes this mirrorlist.
echo "Server = https://archive.archlinux.org/repos/${ARCH_SNAPSHOT}/\$repo/os/\$arch" \
  > /etc/pacman.d/mirrorlist
pacman -Syu --noconfirm --needed archiso grub

rm -rf /tmp/profile /tmp/work
cp -a "/src/$PROFILE" /tmp/profile

# Symlinks whose targets only exist in the booted system (see airootfs.symlinks).
if [ -f /tmp/profile/airootfs.symlinks ]; then
  while read -r link target; do
    case "$link" in ''|'#'*) continue ;; esac
    mkdir -p "$(dirname "/tmp/profile/airootfs/$link")"
    ln -sfn "$target" "/tmp/profile/airootfs/$link"
  done < /tmp/profile/airootfs.symlinks
fi

# Ollama payload staged by tools/fetch-ollama.sh (kept out of the repo: ~1 GB)
stage="/src/cache/ollama/$OLLAMA_VERSION/stage"
[ -x "$stage/usr/local/bin/ollama" ] || { echo "builder: missing Ollama stage $stage" >&2; exit 1; }
cp -a "$stage/." /tmp/profile/airootfs/

mkarchiso -v -r -w /tmp/work -o /out /tmp/profile
chown "$HOST_UID:$HOST_GID" /out/*.iso
