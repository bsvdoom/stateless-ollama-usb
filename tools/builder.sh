#!/usr/bin/env bash
# Runs INSIDE the builder container started by build.sh. All paths are container paths:
#   /src  repo (read-only)   /out  ISO output   /var/cache/pacman/pkg  shared package cache
set -euo pipefail
: "${ARCH_SNAPSHOT:?}" "${PROFILE:?}" "${HOST_UID:?}" "${HOST_GID:?}"

# Every package (builder tools and ISO contents) comes from the pinned archive snapshot;
# the profile's pacman.conf includes this mirrorlist.
echo "Server = https://archive.archlinux.org/repos/${ARCH_SNAPSHOT}/\$repo/os/\$arch" \
  > /etc/pacman.d/mirrorlist
pacman -Syu --noconfirm --needed archiso grub

rm -rf /tmp/profile /tmp/work
cp -a "/src/$PROFILE" /tmp/profile

mkarchiso -v -r -w /tmp/work -o /out /tmp/profile
chown "$HOST_UID:$HOST_GID" /out/*.iso
