#!/usr/bin/env bash
# Boot an ISO in QEMU, attached as a USB stick (xHCI + usb-storage) like on the target.
#
# Usage: tools/test-qemu.sh [--uefi|--bios|--direct] [--headless] [--append "ARGS"] ISO
#   --uefi      (default) OVMF firmware -> ISO boot loader
#   --bios      SeaBIOS -> syslinux
#   --direct    kernel, initramfs and cmdline of the first syslinux entry, booted directly with
#               console=ttyS0 added; used for scripted checks via tools/qemu-ctl.py run
#   --headless  no window; monitor + serial on unix sockets in cache/qemu/ (see qemu-ctl.py)
#   --append    extra kernel arguments (--direct only)
#   --name N    VM name (default: vm); runtime files in cache/qemu/N/, select it in
#               qemu-ctl.py with QEMU_VM=N. Host port forwards only for the default VM.
#   --extra-disks  attach an empty NVMe and a SATA disk (internal-disk isolation test)
#   --lan K     add a 2nd NIC on a shared virtual LAN segment (UDP multicast, no root needed)
#               with MAC 52:54:00:77:00:0K; VMs started with --lan see each other directly
# Host ports (default VM): 127.0.0.1:11435 -> guest 11434 (Ollama), 127.0.0.1:2222 -> guest 22
# Env: QEMU_MEM (default 12G), QEMU_CPUS (default 4)
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
MODE=uefi HEADLESS=0 EXTRA="" NAME=vm LAN="" DISKS=0
while [ $# -gt 1 ]; do
  case "$1" in
    --uefi) MODE=uefi ;;
    --bios) MODE=bios ;;
    --direct) MODE=direct ;;
    --headless) HEADLESS=1 ;;
    --append) EXTRA="$2"; shift ;;
    --name) NAME="$2"; shift ;;
    --lan) LAN="$2"; shift ;;
    --extra-disks) DISKS=1 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
ISO=$(realpath -- "${1:?usage: $0 [options] ISO}")
QDIR="$ROOT/cache/qemu/$NAME"
mkdir -p "$QDIR"
rm -f "$QDIR"/monitor.sock "$QDIR"/serial.sock "$QDIR"/serial.log

ensure_ovmf() {
  [ -f "$ROOT/cache/ovmf/OVMF_CODE.4m.fd" ] && return
  set -a; . "$ROOT/versions.env"; set +a
  mkdir -p "$ROOT/cache/ovmf"
  docker run --rm -v "$ROOT/cache/ovmf:/ovmf" -v "$ROOT/cache/pacman-pkg:/var/cache/pacman/pkg" "$ARCH_IMAGE" \
    sh -c "echo 'Server = https://archive.archlinux.org/repos/$ARCH_SNAPSHOT/\$repo/os/\$arch' > /etc/pacman.d/mirrorlist &&
           pacman -Sy --noconfirm edk2-ovmf >/dev/null &&
           cp /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2/x64/OVMF_VARS.4m.fd /ovmf/ &&
           chown $(id -u):$(id -g) /ovmf/*"
}

args=(
  -machine q35 -accel kvm -accel tcg -cpu max
  -m "${QEMU_MEM:-12G}" -smp "${QEMU_CPUS:-4}"
  -device qemu-xhci,id=xhci
  -drive "if=none,id=stick,format=raw,readonly=on,file=$ISO"
  -device "usb-storage,bus=xhci.0,drive=stick$([ "$MODE" = direct ] || echo ,bootindex=0)"
  -nic "user,model=virtio-net-pci$([ "$NAME" != vm ] || echo ,hostfwd=tcp:127.0.0.1:11435-:11434,hostfwd=tcp:127.0.0.1:2222-:22)"
  -chardev "socket,id=ser0,path=$QDIR/serial.sock,server=on,wait=off,logfile=$QDIR/serial.log"
  -serial chardev:ser0
)
if [ "$DISKS" = 1 ]; then
  truncate -s 1G "$QDIR/nvme.img" "$QDIR/sata.img"
  args+=(-drive "if=none,id=nvme0,format=raw,file=$QDIR/nvme.img" -device nvme,serial=internal-nvme,drive=nvme0
         -drive "if=none,id=sata0,format=raw,file=$QDIR/sata.img" -device ide-hd,bus=ide.0,drive=sata0)
fi
[ -z "$LAN" ] || args+=(-nic "socket,mcast=230.0.0.1:12377,model=virtio-net-pci,mac=52:54:00:77:00:0$LAN")

case "$MODE" in
  uefi)
    ensure_ovmf
    cp "$ROOT/cache/ovmf/OVMF_VARS.4m.fd" "$QDIR/OVMF_VARS.fd"
    args+=(-drive "if=pflash,format=raw,readonly=on,file=$ROOT/cache/ovmf/OVMF_CODE.4m.fd"
           -drive "if=pflash,format=raw,file=$QDIR/OVMF_VARS.fd")
    ;;
  direct)
    rm -rf "$QDIR/boot" && mkdir -p "$QDIR/boot"
    xorriso -osirrox on -indev "$ISO" -extract boot/syslinux/syslinux-linux.cfg "$QDIR/boot/entry.cfg" 2>/dev/null
    kernel=$(awk '$1=="LINUX"{print $2; exit}' "$QDIR/boot/entry.cfg")
    initrd=$(awk '$1=="INITRD"{print $2; exit}' "$QDIR/boot/entry.cfg")
    initrd=${initrd##*,}   # skip the CPU microcode image; irrelevant in a VM
    cmdline=$(awk '$1=="APPEND"{$1=""; print substr($0,2); exit}' "$QDIR/boot/entry.cfg")
    xorriso -osirrox on -indev "$ISO" -extract "${kernel#/}" "$QDIR/boot/vmlinuz" \
                                       -extract "${initrd#/}" "$QDIR/boot/initramfs.img" 2>/dev/null
    args+=(-kernel "$QDIR/boot/vmlinuz" -initrd "$QDIR/boot/initramfs.img"
           -append "$cmdline console=tty0 console=ttyS0,115200 $EXTRA")
    echo "cmdline: $cmdline console=tty0 console=ttyS0,115200 $EXTRA"
    ;;
esac

if [ "$HEADLESS" = 1 ]; then
  args+=(-display none -vga std -monitor "unix:$QDIR/monitor.sock,server=on,wait=off")
fi

exec qemu-system-x86_64 "${args[@]}"
