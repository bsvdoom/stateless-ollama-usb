# Stateless Ollama USB

A headless Linux system that boots from a USB drive and runs an Ollama server on
the local network. The model (default: `gpt-oss:20b`) is **downloaded to a RAM
disk on every boot**; nothing persists after a reboot. The system cannot see the
machine's internal drives.

Target machine: Intel Core i5-9600F, NVIDIA RTX 5060 (8 GB), 32 GB RAM, and a
USB drive of at least 4 GB. The ISO is about 1.8 GB.

## Hardware requirements

| Component | Minimum | Notes |
|---|---|---|
| CPU | 64-bit x86 (any modern x86_64 CPU) | The kernel is `linux-lts`; the OS itself runs headless, the CPU also serves the model layers that don't fit in VRAM |
| RAM | **32 GB recommended** | The model (~13 GB) lives on a tmpfs RAM disk (`/run/stateless`, capped at 18 GB) plus the 64K KV cache. With less RAM the download may fail or the system may run out of memory; there is **no swap** and no disk fallback |
| GPU | NVIDIA RTX 50xx (Blackwell), e.g. RTX 5060 8 GB | The Ollama package keeps only the CUDA v13 (Blackwell) backend. Other GPUs are not supported: without an NVIDIA 50xx card the model runs on CPU only (slow), and a non-Blackwell NVIDIA card may not initialize |
| USB drive | ≥ 4 GB, stays plugged in | The root filesystem is a read-only image on the stick; the system does not copy itself into RAM |
| Network | **Wired** Ethernet with DHCP and internet access | Required on every boot to download the model; Wi-Fi is not configured |
| Boot / BIOS | UEFI or legacy BIOS; **Secure Boot must be disabled** | The NVIDIA kernel module is unsigned |
| Internal disks | none required, and never visible | The `nvme` and `ahci` drivers are disabled in the kernel, so internal SSDs/HDDs are invisible to the system by design |

Notes:

- An x86_64 build host with Docker, `zstd`, `curl`, and ~10 GB of free disk space
  is needed to **build** the ISO (inside a pinned Arch Linux container).
- 8 GB of VRAM is not enough for the full 13 GB model: part of it always runs on
  CPU (shown in the `ollama ps` split on tty1). With 64K context the GPU uses
  about 7 GB of the 8 GB VRAM.

## Quick start

```bash
./build.sh                       # → out/stateless-ollama-<date>-x86_64.iso
lsblk                            # identify the USB device, e.g. /dev/sdX — CHECK CAREFULLY!
sudo dd if=out/stateless-ollama-<date>-x86_64.iso of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress
```

On the target machine, **disable Secure Boot** in BIOS/UEFI (the NVIDIA kernel
module is unsigned), then boot from the USB drive. Both UEFI and legacy BIOS
mode are supported. **Wired network and internet access** (DHCP) are required
for boot and model download. Keep the USB drive plugged in while the system runs.

Building requires Docker, `zstd`, `curl`, and about 10 GB of free space. The build
runs in a pinned Arch Linux container and does not modify the host system.

## What appears on screen

- **tty1 (default):** two pinned lines at the top show the API address(es)
  (`http://<IP>:11434`, `ollama-usb.local`) and model status (downloading / loaded,
  including the GPU split). Below them is the live log: download progress
  (`pull gpt-oss:20b: 42% 5.9/13.7 GB 115 MB/s ETA 1m3s`), model loading, and every
  API request (`[GIN] ... POST "/api/chat"`).
- **Alt+F2:** root shell for local diagnostics. **Alt+F1:** return to the log.
  (If booted with `console=ttyS0`, the serial console also provides a root shell.)
- **The display turns off after 5 minutes without a keypress**; any key wakes it
  (the log continues running).

## Access from the network

```bash
curl http://ollama-usb.local:11434/api/version
curl http://ollama-usb.local:11434/api/chat -d '{"model":"gpt-oss:20b","messages":[{"role":"user","content":"Hello!"}]}'
```

- The `ollama-usb.local` name uses mDNS (Linux Avahi/resolved, macOS, Windows 10+).
  If it does not resolve, use the IP address shown at the top of the screen.
- OpenAI-compatible endpoint: `http://ollama-usb.local:11434/v1` (for example, for LiteLLM).
- **The API has no password:** anyone on the local network can use it. Run it only
  on a trusted network.
- The firewall allows only TCP port 11434 from outside (port 22 is also allowed in
  developer builds).
- **Default output limit:** if a request does not specify `num_predict`/`max_tokens`,
  the response is limited to 24,000 tokens to prevent runaway generation. A limit
  set by the client always takes precedence.

## Configuration

All settings are in one place:
[`profile/airootfs/etc/ollama/stateless.env`](profile/airootfs/etc/ollama/stateless.env).
Rebuild the ISO after making changes.

| Variable | Default | Description |
|---|---|---|
| `OLLAMA_HOSTNAME` | `ollama-usb` | Local mDNS hostname without `.local` (e.g. `ollama-stack-1` → `ollama-stack-1.local`) |
| `OLLAMA_MODEL` | `gpt-oss:20b` | Model downloaded at boot |
| `OLLAMA_WARMUP` | `1` | Load the model immediately after download (with a 1-token request) |
| `OLLAMA_NUM_PREDICT` | `24000` | Default output limit; `-1` = unlimited |
| `OLLAMA_CONTEXT_LENGTH` | `65536` | Context window (at 64K, uses about 7 GB of the 8 GB VRAM) |
| `OLLAMA_KV_CACHE_TYPE` | `q8_0` | KV cache precision |
| `OLLAMA_FLASH_ATTENTION` | `1` | Flash Attention |
| `OLLAMA_NUM_PARALLEL` | `1` | Number of requests processed at once |
| `OLLAMA_KEEP_ALIVE` | `120m` | Idle time before unloading the model from memory |

**Override the hostname for a single build** (useful when running multiple USB nodes on the same LAN):

```bash
OLLAMA_HOSTNAME=ollama-stack-1 ./build.sh
```

**Use a different model for one boot:** in the boot menu (UEFI: `e`, BIOS: `Tab`),
append `ollama.model=qwen3:8b` to the kernel command line.

The RAM disk (`/run/stateless`) has an 18 GB upper limit. This is a cap, not
preallocated memory. For a larger model, also increase the `size=` value in
[`run-stateless.mount`](profile/airootfs/etc/systemd/system/run-stateless.mount).

The default console keyboard layout is Hungarian (`KEYMAP=hu`). To change it
(for example to `us`), edit
[`profile/airootfs/etc/vconsole.conf`](profile/airootfs/etc/vconsole.conf)
before rebuilding.

## Developer build with SSH

```bash
mkdir -p dev && cp ~/.ssh/id_ed25519.pub dev/authorized_keys
./build.sh --dev                 # → out/stateless-ollama-dev-<date>-x86_64.iso
ssh root@ollama-usb.local
```

- Login is key-only; password login is never allowed.
- The machine's SSH identity is created in the `dev/` directory on the first
  `--dev` build, so its fingerprint stays the same across reboots and rebuilds.
- The `dev/` directory is not tracked by Git. The regular (`./build.sh`) build
  does not include an SSH server.

## Troubleshooting

On tty2 (Alt+F2) or over SSH:

```bash
stateless-preflight          # full status check: RAM disk, swap, drives, GPU, API, firewall
journalctl -u ollama -f      # full, unfiltered Ollama log
journalctl -u ollama-model-pull
ollama ps; nvidia-smi; nvtop; free -h; df -h /run/stateless
```

| Symptom | Cause / action |
|---|---|
| Download reports an error and retries every 15 seconds | No network/internet, or invalid model name |
| `NVIDIA GPU not available` | Secure Boot is enabled, or the card is not RTX 50xx-compatible |
| The model is only partly on the GPU | Normal: the 13 GB model does not fit in 8 GB VRAM; the rest runs on the CPU |
| The USB drive does not boot | Select it in the boot menu; disable Secure Boot; try both UEFI and BIOS modes |
| `ollama-usb.local` cannot be found | The client does not support mDNS; use the IP address |

## How it stays stateless

- The system runs from a **read-only** image on the USB drive; changes go into a
  small RAM layer (`copytoram=n`: the system itself is not copied into RAM).
- The model and all Ollama data live on the `/run/stateless` RAM disk.
- There is no swap or hibernation, and logs are stored only in RAM.
- Internal drive drivers (`nvme`, `ahci`) are disabled, so internal SSDs/HDDs are
  not visible; GPT-based automatic mounting is disabled too. `ahci` is built into
  the kernel, so `initcall_blacklist` disables it (`modprobe.blacklist` only
  affects modules).

Kernel command line (in both boot menus):

```
copytoram=n systemd.gpt_auto=0 noresume modprobe.blacklist=nvme,ahci,nouveau
initcall_blacklist=ahci_pci_driver_init
nvidia-drm.modeset=1 quiet loglevel=3 systemd.show_status=error consoleblank=300
```

## Project layout

```
build.sh                 build the ISO ([--dev]); size limit: 3.5 GiB
versions.env             pinned versions: Arch container, Arch package snapshot, Ollama + sha256
profile/                 archiso profile
  packages.x86_64        package list (linux-lts, nvidia-open-lts, nvidia-utils, nftables, …)
  airootfs/              running system files (services, scripts, configuration)
  airootfs.symlinks      symlinks created by the builder (enabled services, etc.)
  efiboot/ syslinux/     UEFI and BIOS boot menus
profile-dev/             files included only in the --dev build (SSH)
tools/builder.sh         build inside the container (mkarchiso)
tools/fetch-ollama.sh    download and verify Ollama, remove unused GPU backends
tools/test-qemu.sh       boot the ISO in QEMU as a USB drive (UEFI / BIOS / direct + serial console)
tools/qemu-ctl.py        screenshots, key presses, and commands in the VM
tests/guest/             step-by-step checks for the running system
docs/                    background documentation
PLAN.md                  plan and implementation steps
```

A size report is also created alongside the ISO at `out/<iso>.sizes.txt` (listing
the largest packages).

### Testing in QEMU

```bash
tools/test-qemu.sh out/stateless-ollama-<date>-x86_64.iso          # windowed, UEFI
tools/test-qemu.sh --direct --headless --append "ollama.model=qwen3:0.6b" out/…iso
tools/qemu-ctl.py wait 'automatic login' 180
tools/qemu-ctl.py runfile tests/guest/step5-services.sh 600
tools/qemu-ctl.py quit
```

The VM API is available from the host at `http://127.0.0.1:11435`. Other options
include `--bios`, `--extra-disks` (NVMe + SATA disk for isolation testing), `--lan K`,
and `--name` (multiple VMs on a shared virtual network). The GPU can only be tested
on real hardware.

### Updating versions

- **Ollama:** update `OLLAMA_VERSION` and `OLLAMA_SHA256` in `versions.env` (from the
  GitHub release's `sha256sum.txt`), then run `./build.sh`.
- **Arch packages (kernel, NVIDIA driver):** set `ARCH_SNAPSHOT` to a newer date
  (`YYYY/MM/DD`, from the Arch Linux Archive).

## License

[MIT](LICENSE)
