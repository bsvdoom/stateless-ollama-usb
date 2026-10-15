# Step 7, server VM (started with --lan 1): firewall loaded, LAN address, mDNS on.
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

# Arch's nftables.service is a oneshot without RemainAfterExit: success = rules loaded
[ "$(systemctl show -P Result nftables.service)" = success ] && [ "$(systemctl show -P ExecMainStatus nftables.service)" = 0 ] \
  && ok "nftables.service loaded the rules" || bad "nftables.service: $(systemctl show -P Result nftables.service)"
nft list chain inet filter input | grep -q 'policy drop' && ok "input policy drop" || bad "input policy is not drop"
nft list set inet filter tcp_open | grep -q 11434 && ok "tcp_open = $(nft list set inet filter tcp_open | grep -o 'elements = {[^}]*}')" || bad "11434 not in tcp_open"

# Virtual LAN segment has no DHCP server: give the 2nd NIC a fixed address for the test
lan_if=$(ip -o link | awk -F': ' '/52:54:00:77:00:01/ {print $2}')
[ -n "$lan_if" ] || { bad "no LAN NIC (start the VM with --lan 1)"; exit 1; }
ip addr add 192.168.77.1/24 dev "$lan_if" 2>/dev/null
ip -br -4 addr show dev "$lan_if" | grep -q 192.168.77.1 && ok "LAN $lan_if: 192.168.77.1" || bad "LAN address missing"
resolvectl mdns "$lan_if" | grep -qi yes && ok "mDNS enabled on $lan_if" || bad "mDNS off on $lan_if: $(resolvectl mdns "$lan_if")"
ss -ltnH | awk '{print $4}' | sort -u | tr '\n' ' ' | sed 's/^/[INFO] listening: /'; echo

exit $fail
