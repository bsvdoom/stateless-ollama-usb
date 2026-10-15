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

# Dev build: merge profile-dev/ and the SSH secrets mounted by build.sh at /devsecrets
if [ "${DEV:-0}" = 1 ]; then
  cp -a /src/profile-dev/airootfs/. /tmp/profile/airootfs/
  cat /src/profile-dev/packages.x86_64 >> /tmp/profile/packages.x86_64
  cat /src/profile-dev/airootfs.symlinks >> /tmp/profile/airootfs.symlinks
  cat /src/profile-dev/profiledef.append.sh >> /tmp/profile/profiledef.sh
  install -D -m 600 /devsecrets/authorized_keys /tmp/profile/airootfs/root/.ssh/authorized_keys
  install -D -m 600 /devsecrets/ssh_host_ed25519_key /tmp/profile/airootfs/etc/ssh/ssh_host_ed25519_key
  install -D -m 644 /devsecrets/ssh_host_ed25519_key.pub /tmp/profile/airootfs/etc/ssh/ssh_host_ed25519_key.pub
fi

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
