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

# Configure local hostname for mDNS (<hostname>.local).
# Precedence: OLLAMA_HOSTNAME env var > stateless.env > profile/airootfs/etc/hostname
host_cfg="${OLLAMA_HOSTNAME:-}"
if [ -z "$host_cfg" ] && [ -r /tmp/profile/airootfs/etc/ollama/stateless.env ]; then
  host_cfg=$(sed -n 's/^OLLAMA_HOSTNAME=//p' /tmp/profile/airootfs/etc/ollama/stateless.env | tail -1)
fi
host_cfg="${host_cfg%.local}"
if [ -n "$host_cfg" ]; then
  [[ "$host_cfg" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || {
    echo "builder: invalid OLLAMA_HOSTNAME '$host_cfg' (use a single DNS label, e.g. ollama-stack-1)" >&2
    exit 1
  }
  printf '%s\n' "$host_cfg" > /tmp/profile/airootfs/etc/hostname
fi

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

# No -r: the work dir is kept for the size report below (the container is discarded anyway)
mkarchiso -v -w /tmp/work -o /out /tmp/profile
iso=$(ls -t /out/*.iso | head -1)

# Size report next to the ISO: what takes the space if the 4 GB stick ever gets tight
root=/tmp/work/x86_64/airootfs
{
  echo "Size report for $(basename "$iso")"
  echo "ISO: $(du -h "$iso" | cut -f1)   installed root (uncompressed): $(du -sh "$root" | cut -f1)"
  echo "Ollama payload: $(du -sh "$root/usr/local/lib/ollama" | cut -f1)"
  echo
  echo "Largest packages (installed size):"
  pacman --root "$root" -Qi | awk -F': ' '
    /^Name/ {name=$2}
    /^Installed Size/ {split($2, s, " "); f = (s[2] == "GiB") ? 1024 : (s[2] == "KiB") ? 1/1024 : (s[2] == "B") ? 1/1048576 : 1
                       printf "%10.1f MiB  %s\n", s[1] * f, name}' | sort -rn | head -15
} > "${iso%.iso}.sizes.txt"
chown "$HOST_UID:$HOST_GID" /out/*.iso /out/*.sizes.txt
