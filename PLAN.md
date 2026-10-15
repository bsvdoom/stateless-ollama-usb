# Stateless Ollama USB — build plan

Goal: a single `make`-style build on this host produces a hybrid `.iso` that is
`dd`-ed onto a **4 GB** USB stick and boots the target machine (i5-9600F,
RTX 5060 8 GB, 32 GB RAM) into a headless Linux running Ollama natively.
On every boot `gpt-oss:20b` is downloaded into a RAM disk; reboot forgets it.

## Requirements (agreed)

| # | Requirement | How |
|---|---|---|
| R1 | No GUI | No display server; plain Linux console only |
| R2 | API reachable from LAN | `OLLAMA_HOST=0.0.0.0:11434`, hostname `ollama-usb`, mDNS → `ollama-usb.local` |
| R3 | Ollama log visible on the screen | tty1 runs `journalctl -f` for `ollama` + `ollama-model-pull` instead of a login prompt; pull progress printed as readable lines |
| R4 | OS is **not** copied to RAM; only the model lives on the RAM disk | `copytoram=n` (archiso would otherwise copy to RAM automatically from USB); root is the read-only erofs image on the stick (stick stays plugged in). Model → `/run/stateless` tmpfs |
| R5 | SSH during development | `./build.sh --dev` adds sshd (key-only); release build has no sshd |
| R6 | Fits the 4 GB stick | Build fails if ISO > 3.5 GiB; expected ~1.6–2.2 GB |
| R7 | Stateless, internal disks untouched | read-only root, no swap, volatile journal, `nvme`/`ahci` drivers blacklisted, `systemd.gpt_auto=0 noresume` |

Note on R4: an archiso live root is a read-only erofs image plus a small
overlay "upper" layer that the boot loader keeps in RAM (default 256 MB). That
is the only other RAM use; it holds tiny runtime files, never the model.

## Stack

| Layer | Choice |
|---|---|
| ISO tooling | Arch Linux `archiso` (`mkarchiso`), run in a privileged `archlinux` Docker container on the build host |
| Boot | Hybrid ISO, UEFI (systemd-boot) + legacy BIOS (syslinux). Secure Boot must be **off** (unsigned NVIDIA module) |
| Kernel / GPU | `linux-lts` 6.18 + `nvidia-open-lts` 615.78 + `nvidia-utils` (prebuilt, no DKMS) |
| Ollama | Official `ollama-linux-amd64.tar.zst` v0.40.4, sha256-pinned, unused GPU backends pruned, native systemd service under user `ollama` |
| Network | systemd-networkd (DHCP on any wired NIC) + systemd-resolved with mDNS |
| Firewall | nftables: allow 11434/tcp, 22/tcp (dev only), ICMP, mDNS; drop the rest |
| Firmware | `linux-firmware-intel`, `linux-firmware-realtek` only (NVIDIA GSP firmware comes with `nvidia-utils`) |
| Pinning | `pacman.conf` → Arch Linux Archive snapshot date; versions in `versions.env` |

Docker is used **only on the build host** to run the builder container. The
target system has no Docker.

## Boot sequence on the target

1. Boot loader → kernel cmdline:
   `copytoram=n systemd.gpt_auto=0 noresume modprobe.blacklist=nvme,ahci,nouveau initcall_blacklist=ahci_pci_driver_init nvidia-drm.modeset=1 quiet loglevel=3 systemd.show_status=error consoleblank=300`
   (`consoleblank=300`: display turns off after 5 min without a keypress; any key wakes it)
2. Root = read-only erofs image (lzma) from the stick.
3. `stateless-disable-swap.service`, `run-stateless.mount` (tmpfs, `size=18G`).
4. `systemd-networkd-wait-online` → network up, mDNS announces `ollama-usb.local`.
5. `ollama.service` (`OLLAMA_MODELS=/run/stateless/ollama/models`, env from `/etc/ollama/stateless.env`).
6. `ollama-model-pull.service`: waits for the API, pulls via `/api/pull` (streamed), prints
   `pull gpt-oss:20b: 42% 5.9/14.0 GB` every few seconds, then a 1-token warm-up.
7. `ollama-console.service` owns **tty1** and shows the live journal of 5+6
   (download progress, model load, every API request `[GIN] ...`).
8. **tty2** (Alt+F2): root autologin shell for local diagnostics.

## Repo layout (target)

```
PLAN.md
build.sh                     # [--dev] → out/stateless-ollama-<date>[-dev].iso + size gate
versions.env                 # ARCH_IMAGE, ARCH_SNAPSHOT, OLLAMA_VERSION/SHA256/PRUNE
profile/                     # archiso profile (trimmed from "baseline")
  profiledef.sh  packages.x86_64  pacman.conf
  airootfs.symlinks          # symlinks (unit enables, masks, localtime…) created by builder.sh
  efiboot/  syslinux/        # both carry the hardened cmdline
  airootfs/                  # replaces rootfs/
    etc/hostname  etc/motd  etc/vconsole.conf  etc/sysusers.d/ollama.conf
    etc/ollama/stateless.env
    etc/nftables.conf                                   (step 7)
    etc/systemd/network/20-ethernet.network             (DHCP + mDNS, from baseline)
    etc/systemd/resolved.conf.d/mdns.conf               (mDNS on, LLMNR off)
    etc/systemd/journald.conf.d/volatile.conf           (step 9)
    etc/systemd/logind.conf.d/consoles.conf             (no auto-VTs)
    etc/systemd/system/{ollama,ollama-model-pull,ollama-console,stateless-disable-swap}.service
    etc/systemd/system/run-stateless.mount
    etc/systemd/system/getty@tty2.service.d/, serial-getty@ttyS0.service.d/  (autologin)
    usr/local/sbin/{ollama-pull-model,ollama-console,stateless-preflight}
dev/                         # gitignored; used only with --dev
  authorized_keys            # your public key(s)
  ssh_host_ed25519_key[.pub] # generated once → stable fingerprint across reboots
tools/builder.sh             # runs inside the build container (mkarchiso)
tools/fetch-ollama.sh        # download → verify sha256 → prune → stage (cache/, not in git)
tools/test-qemu.sh           # boot ISO in QEMU as USB stick (UEFI / BIOS / direct+serial)
tools/qemu-ctl.py            # screenshot, keys, run commands / tests/guest/*.sh in the VM
tests/guest/                 # per-step check scripts run inside the booted ISO
```

Removed: `Dockerfile`, `.dockerignore`, `rootfs/etc/docker`,
`rootfs/etc/containerd`, docker/containerd drop-ins, `ollama-stack.service`,
`compose.yaml`, `stateless-ollama-stack`, `tools/create-ollama-image-archive.sh`,
`tools/make-overlay-tar.sh`, `tools/apply-overlay-to-staging-root.sh`.

## Status (2026-10-15)

All 12 steps are done. The owner confirmed step 11 on the target machine with an ISO
from the step-8 state: boots, uses the GPU, works well.

Final rebuild/test (QEMU, release + dev ISO), all checks pass: tests/guest step 3–9,
LAN test with a second VM, dev SSH (key only), UEFI + BIOS boot, tty1 header,
default `num_predict` 24000, display off after 5 min and back on with a key.
Found and fixed in that run:
- `ahci` is built into the LTS kernel, so `modprobe.blacklist` had no effect and an
  internal SATA disk was visible → `initcall_blacklist=ahci_pci_driver_init`
  (NVMe was blocked all along). Needs a check on the target: `lsblk` shows only the stick.
- the header's own `/api/ps` polls flooded the tty1 log → filtered (LAN requests still shown)
- preflight treated the live root's loop mount as foreign; tests used `lsmod` for a built-in driver

Not measured on the target yet: RAM peak at 64K and a full 64K prompt.

## Steps

Each step ends with a check; the next step starts only when it passes.

1. **Repo init** — `git init`, `.gitignore` (`out/ work/ cache/ dev/`), remove the Docker-only files.
   *Check:* `git status` shows only intended files.
2. **Builder** — `build.sh` runs `docker run --rm --privileged archlinux:base` with the
   repo mounted, installs `archiso`, runs `mkarchiso`. First build the stock `baseline` profile.
   *Check:* a stock ISO appears in `out/` and boots in QEMU.
3. **Profile** — copy `baseline` into `profile/`, set packages, pinned `pacman.conf`,
   bootmodes, erofs+lzma root image, hardened cmdline in both boot loaders, hostname.
   *Check:* ISO boots in QEMU, `uname -r` is LTS, no swap, `systemd.gpt_auto=0` in `/proc/cmdline`.
4. **Ollama payload** — `tools/fetch-ollama.sh` (cache in `cache/`, sha256 verify, keep only the
   CUDA backend needed for Blackwell, install to `/usr/local/{bin,lib/ollama}`), add `ollama` user.
   *Check:* `ollama --version` inside the booted ISO.
5. **Services** — native `ollama.service`, `run-stateless.mount` (18G), rewritten
   `ollama-model-pull` (env-driven, API-streamed progress lines, fixes the hard-coded warm-up),
   `stateless.env` cleaned (drop `OLLAMA_IMAGE`, add `OLLAMA_HOST`).
   *Check (QEMU, CPU only, override model to a tiny one e.g. `qwen3:0.6b`):* model pulls into
   `/run/stateless`, warm-up succeeds, `curl` from the host via port-forward works.
6. **Console log on tty1** — `ollama-console.service`, mask `getty@tty1`, autologin on tty2,
   quiet kernel/systemd output on tty1 (display off after 5 min: added later).
   *Check:* QEMU screen shows progress lines and `[GIN]` request lines; Alt+F2 gives a shell.
7. **LAN + firewall** — networkd DHCP, resolved mDNS, nftables rules.
   *Check:* from host, `curl http://<vm-ip>:11434/api/tags` works (QEMU bridged/tap or port-forward); other ports closed.
8. **Dev SSH** — `--dev` adds `openssh`, copies `dev/authorized_keys` and the stable host key,
   `PasswordAuthentication no`, opens 22 in nftables. Release build omits all of it.
   *Check:* `ssh root@…` works on dev ISO; release ISO has no `sshd` binary and port 22 closed.
9. **Hardening + preflight** — `nvme`/`ahci` blacklist, volatile journal, no udisks;
   `stateless-preflight` reports tmpfs, swap, visible block devices, `nvidia-smi`, API status.
   *Check:* QEMU with an extra virtual NVMe + SATA disk → neither appears in `lsblk`.
10. **Size gate** — `build.sh` prints the biggest packages / the ollama payload and fails above 3.5 GiB.
    *Check:* release and dev ISOs both under the limit.
11. **Real hardware** — `dd` dev ISO onto the 4 GB stick, Secure Boot off, boot target machine.
    *Check:* `nvidia-smi` sees the RTX 5060; tty1 shows the 14 GB download; `ollama ps` shows
    GPU/CPU split; request from another LAN machine; 64K-context prompt runs; `free -h` peak recorded;
    reboot → model gone, internal disks never visible.
12. **Docs** — rewrite `README.md` (Hungarian): build, flash, dev vs release, troubleshooting.

## Open risks

- **No auth on the API** — anyone on the LAN can use it. Acceptable for a trusted LAN;
  a reverse proxy with a token can be added later.
- **Internet needed on every boot** for the 14 GB pull (plus download time).
- **RAM budget**: 14 GB model in tmpfs + CPU-offloaded layers (mapped from the same tmpfs pages)
  + 64K KV cache. At 64K the GPU uses ~7 of 8 GB VRAM (owner); RAM peak still to measure.
- **GPU path can only be verified on real hardware** (QEMU tests run on CPU).
- **Rare runaway generations** of `gpt-oss:20b` (cause unknown, see
  `docs/gpt-oss-20-remote-token-limits.md`); limited by the default `num_predict` 24000
  on the appliance and by the client-side caps.
