# Step 3 checks: runs inside the booted ISO (tools/qemu-ctl.py runfile).
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

case "$(uname -r)" in *lts*) ok "kernel $(uname -r)" ;; *) bad "kernel is not LTS: $(uname -r)" ;; esac

cmdline=$(cat /proc/cmdline)
for arg in copytoram=n systemd.gpt_auto=0 noresume modprobe.blacklist=nvme,ahci,nouveau; do
  case " $cmdline " in *" $arg "*) ok "cmdline has $arg" ;; *) bad "cmdline lacks $arg" ;; esac
done

[ -z "$(swapon --noheadings --show)" ] && ok "no swap" || bad "swap active"
[ ! -d /run/archiso/copytoram ] && ok "not copied to RAM" || bad "copytoram happened"
ok "root: $(findmnt -no SOURCE,FSTYPE /)"
ok "boot medium: $(findmnt -no SOURCE,FSTYPE /run/archiso/bootmnt)"

for m in nvme ahci nouveau; do
  lsmod | grep -q "^$m " && bad "module $m loaded" || ok "module $m not loaded"
done

[ "$(uname -n)" = ollama-usb ] && ok "hostname ollama-usb" || bad "hostname $(uname -n)"
ok "time: $(date)"
state=$(systemctl is-system-running)
[ "$state" = running ] && ok "systemd: running" || { bad "systemd: $state"; systemctl --failed --no-legend; }
ok "net: $(ip -br -4 a | grep -v '^lo' | tr -s ' ')"
getent hosts archlinux.org >/dev/null && ok "DNS works" || bad "DNS fails"

exit $fail
