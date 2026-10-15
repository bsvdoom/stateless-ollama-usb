# Step 4 checks: Ollama payload present and runnable.
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

v=$(ollama --version 2>&1) && ok "ollama: $v" || bad "ollama --version: $v"
id ollama >/dev/null 2>&1 && ok "user: $(id ollama)" || bad "no ollama user"
for d in /usr/local/lib/ollama/cuda_v13; do
  [ -d "$d" ] && ok "present: $d" || bad "missing: $d"
done
for d in /usr/local/lib/ollama/cuda_v12 /usr/local/lib/ollama/vulkan; do
  [ ! -e "$d" ] && ok "pruned: $d" || bad "not pruned: $d"
done
ok "payload size: $(du -sh /usr/local/lib/ollama | cut -f1)"

exit $fail
