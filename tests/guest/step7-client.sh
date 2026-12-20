# Step 7, client VM (started with --lan 2, after the server): reach the appliance
# over the virtual LAN by its mDNS name, and confirm that other ports are dropped.
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

lan_if=$(ip -o link | awk -F': ' '/52:54:00:77:00:02/ {print $2}')
[ -n "$lan_if" ] || { bad "no LAN NIC (start the VM with --lan 2)"; exit 1; }
ip addr add 192.168.77.2/24 dev "$lan_if" 2>/dev/null
sleep 3

ping -c 2 -W 2 192.168.77.1 >/dev/null && ok "ping 192.168.77.1" || bad "ping fails"

target_host="${TARGET_HOST:-ollama-usb.local}"
addr=$(resolvectl query -4 "$target_host" 2>&1)
echo "$addr" | grep -q 192.168.77.1 && ok "mDNS: $target_host -> 192.168.77.1" || bad "mDNS lookup: $addr"

v=$(curl -s --max-time 5 "http://$target_host:11434/api/version") && ok "API by name: $v" || bad "API not reachable by name"
m=$(curl -s --max-time 5 http://192.168.77.1:11434/api/tags | jq -r '[.models[].name] | join(",")') && ok "models: ${m:-none}" || bad "api/tags failed"

# A dropped port times out (curl exit 28); a port without firewall would be refused (exit 7).
for port in 22 80 11436; do
  curl -s --max-time 3 -o /dev/null "http://192.168.77.1:$port/"; rc=$?
  [ "$rc" = 28 ] && ok "port $port dropped by firewall" || bad "port $port: curl exit $rc (expected 28 = dropped)"
done

exit $fail
