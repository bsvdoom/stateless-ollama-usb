# Appended to profile/profiledef.sh for dev builds (./build.sh --dev)
iso_name="${iso_name}-dev"
iso_application="${iso_application} (dev, SSH enabled)"
file_permissions+=(
  ["/root/.ssh"]="0:0:700"
  ["/root/.ssh/authorized_keys"]="0:0:600"
  ["/etc/ssh/ssh_host_ed25519_key"]="0:0:600"
)
