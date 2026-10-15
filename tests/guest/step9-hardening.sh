# Step 9 checks. Boot with tools/test-qemu.sh --direct --extra-disks
# (an empty NVMe and a SATA disk are attached; neither may become visible).
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

lsblk -dno NAME,TRAN | grep -Eq '^nvme|sata' && bad "internal disk visible: $(lsblk -dno NAME,TRAN | tr '\n' ' ')" || ok "no NVMe/SATA disk visible ($(lsblk -dno NAME,TRAN | tr '\n' ' '))"
ls /sys/class/nvme 2>/dev/null | grep -q . && bad "nvme controller bound" || ok "no nvme controller bound"
[ "$(journalctl --header 2>/dev/null | grep -c '/run/log/journal')" -gt 0 ] && ok "journal files under /run/log/journal" || bad "journal not volatile"
[ -z "$(ls -A /var/log/journal 2>/dev/null)" ] && ok "/var/log/journal empty" || bad "persistent journal present"
pacman -Q udisks2 >/dev/null 2>&1 && bad "udisks2 installed" || ok "no udisks2 (no automount)"
# systemd's own binfmt_misc automount is not a disk mount
am=$(systemctl list-units --all --type=automount --no-legend | grep -v binfmt_misc)
[ -n "$am" ] && bad "automount units: $am" || ok "no disk automount units"

echo "---- stateless-preflight ----"
stateless-preflight; rc=$?
echo "-----------------------------"
[ "$rc" = 0 ] && ok "stateless-preflight passed" || bad "stateless-preflight reported FAIL"

exit $fail
