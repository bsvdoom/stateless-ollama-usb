# Step 8, dev ISO: sshd running, key-only, port 22 open in the firewall.
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

systemctl is-active -q sshd.service && ok "sshd active" || bad "sshd: $(systemctl is-active sshd.service)"
cfg=$(sshd -T 2>/dev/null)
for kv in "passwordauthentication no" "kbdinteractiveauthentication no" "permitrootlogin prohibit-password" "authenticationmethods publickey"; do
  echo "$cfg" | grep -qix "$kv" && ok "sshd: $kv" || bad "sshd lacks: $kv ($(echo "$cfg" | grep -i "^${kv%% *} "))"
done
[ "$(stat -c %a /root/.ssh/authorized_keys)" = 600 ] && ok "authorized_keys mode 600 ($(wc -l < /root/.ssh/authorized_keys) key)" || bad "authorized_keys mode $(stat -c %a /root/.ssh/authorized_keys)"
[ "$(stat -c %a /etc/ssh/ssh_host_ed25519_key)" = 600 ] && ok "host key mode 600" || bad "host key mode"
ok "host key: $(ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub)"
nft list set inet filter tcp_open | grep -q '22, 11434\|11434, 22' && ok "firewall opens 22 and 11434" || bad "tcp_open: $(nft list set inet filter tcp_open | grep elements)"

exit $fail
