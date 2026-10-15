#!/usr/bin/env bash
# shellcheck disable=SC2034

iso_name="stateless-ollama"
iso_label="SOLLAMA_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="stateless-ollama-usb"
iso_application="Stateless Ollama USB appliance"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux'
           'uefi.systemd-boot')
pacman_conf="pacman.conf"
airootfs_image_type="erofs"
airootfs_image_tool_options=('-zlzma,109' -E 'ztailpacking')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/usr/local/sbin/ollama-pull-model"]="0:0:755"
  ["/usr/local/sbin/stateless-preflight"]="0:0:755"
  ["/usr/local/sbin/ollama-console"]="0:0:755"
  # Ollama payload (mkarchiso copies airootfs with modes reset to 644)
  ["/usr/local/bin/ollama"]="0:0:755"
  ["/usr/local/lib/ollama/"]="0:0:755"
)
