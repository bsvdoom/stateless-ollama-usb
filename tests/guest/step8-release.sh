# Step 8, release ISO: no SSH at all, only 11434 open.
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

command -v sshd >/dev/null 2>&1 && bad "sshd binary present" || ok "no sshd binary"
pacman -Q openssh >/dev/null 2>&1 && bad "openssh installed" || ok "openssh not installed"
[ ! -e /root/.ssh/authorized_keys ] && ok "no authorized_keys" || bad "authorized_keys present"
ss -ltnH | grep -q ':22 ' && bad "something listens on 22" || ok "nothing listens on 22"
nft list set inet filter tcp_open | grep -q 'elements = { 11434 }' && ok "firewall opens only 11434" || bad "tcp_open: $(nft list set inet filter tcp_open | grep elements)"

exit $fail
