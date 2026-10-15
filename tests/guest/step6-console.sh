# Step 6 checks: tty1 shows the Ollama log, tty2 has a root shell, no getty on tty1.
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

systemctl is-active -q ollama-console.service && ok "ollama-console.service active" || bad "ollama-console: $(systemctl is-active ollama-console.service)"
[ "$(systemctl is-enabled getty@tty1.service 2>/dev/null)" = masked ] && ok "getty@tty1 masked" || bad "getty@tty1 not masked"
systemctl is-active -q getty@tty2.service && ok "getty@tty2 active" || bad "getty@tty2 not active"
# output goes to tty1 (it is not the controlling terminal, so check the fd, not ps -t)
out=$(readlink "/proc/$(pgrep -f -o /usr/local/sbin/ollama-console)/fd/1" 2>/dev/null)
[ "$out" = /dev/tty1 ] && ok "ollama-console writes to tty1" || bad "ollama-console output goes to '${out:-nothing}'"
ps -t tty1 -o comm= | grep -Eq 'agetty|login' && bad "login prompt on tty1" || ok "no login prompt on tty1"
ps -t tty2 -o comm= | grep -q bash && ok "root shell on tty2" || bad "no shell on tty2"

exit $fail
