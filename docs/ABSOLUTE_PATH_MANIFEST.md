# Absolute path manifest

The `rootfs/` prefix is the staging prefix. Drop it when resolving target absolute paths.

| Package path | Target absolute path | Purpose |
|---|---|---|
| `rootfs/etc/fstab` | `/etc/fstab` | Deliberately no block-device entries; for the custom boot image only |
| `rootfs/etc/docker/daemon.json` | `/etc/docker/daemon.json` | Docker data root/log settings on RAM-backed storage |
| `rootfs/etc/containerd/config.toml` | `/etc/containerd/config.toml` | containerd storage root on RAM-backed storage; merge with distro defaults |
| `rootfs/etc/ollama/stateless.env` | `/etc/ollama/stateless.env` | Project environment values |
| `rootfs/etc/systemd/system/run-stateless.mount` | `/etc/systemd/system/run-stateless.mount` | 22 GB maximum tmpfs mount at `/run/stateless` |
| `rootfs/etc/systemd/system/containerd.service.d/10-stateless.conf` | `/etc/systemd/system/containerd.service.d/10-stateless.conf` | containerd mount dependency |
| `rootfs/etc/systemd/system/docker.service.d/10-stateless.conf` | `/etc/systemd/system/docker.service.d/10-stateless.conf` | Docker mount/containerd dependencies |
| `rootfs/etc/systemd/system/stateless-disable-swap.service` | `/etc/systemd/system/stateless-disable-swap.service` | disable active swap during boot |
| `rootfs/etc/systemd/system/ollama-stack.service` | `/etc/systemd/system/ollama-stack.service` | load image archive and start Compose stack |
| `rootfs/etc/systemd/system/ollama-model-pull.service` | `/etc/systemd/system/ollama-model-pull.service` | pull and optionally warm model on boot |
| `rootfs/opt/ollama/compose.yaml` | `/opt/ollama/compose.yaml` | Ollama Docker Compose definition |
| `rootfs/usr/local/sbin/stateless-ollama-stack` | `/usr/local/sbin/stateless-ollama-stack` | stack start/stop helper |
| `rootfs/usr/local/sbin/ollama-pull-model` | `/usr/local/sbin/ollama-pull-model` | model pull and optional warm-up script |
| `rootfs/usr/local/sbin/stateless-preflight` | `/usr/local/sbin/stateless-preflight` | non-destructive boot-state checks |
| `rootfs/usr/share/stateless-ollama/README-image-artifact.txt` | `/usr/share/stateless-ollama/README-image-artifact.txt` | instructions for the build-time Ollama archive |
| build artifact (not included) | `/usr/share/stateless-ollama/ollama-image.tar.zst` | compressed Docker image archive, copied onto the immutable boot image |

**Do not overlay these files blindly onto an existing workstation/server.** They are host configuration for a dedicated custom boot image and change Docker/containerd storage behavior and `/etc/fstab`.
