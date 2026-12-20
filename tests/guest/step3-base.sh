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

case " $cmdline " in *" initcall_blacklist=ahci_pci_driver_init "*) ok "cmdline has initcall_blacklist=ahci_pci_driver_init" ;; *) bad "cmdline lacks ahci initcall_blacklist" ;; esac
# ahci is built into the kernel, so lsmod cannot prove it is off: check bound controllers
for d in nvme ahci nouveau; do
  n=$(ls /sys/bus/pci/drivers/$d 2>/dev/null | grep -c '^0000:')
  [ "$n" = 0 ] && ok "driver $d controls no device" || bad "driver $d controls $n device(s)"
done

expected_host=$(cat /etc/hostname 2>/dev/null || echo ollama-usb)
[ "$(uname -n)" = "$expected_host" ] && ok "hostname $expected_host" || bad "hostname $(uname -n) (expected $expected_host)"
ok "time: $(date)"
state=$(systemctl is-system-running)
[ "$state" = running ] && ok "systemd: running" || { bad "systemd: $state"; systemctl --failed --no-legend; }
ok "net: $(ip -br -4 a | grep -v '^lo' | tr -s ' ')"
getent hosts archlinux.org >/dev/null && ok "DNS works" || bad "DNS fails"

exit $fail
