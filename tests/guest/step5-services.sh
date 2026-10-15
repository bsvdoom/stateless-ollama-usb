# Step 5 checks: RAM disk, Ollama server, model pull + warm-up.
# Boot with  --append "ollama.model=qwen3:0.6b"  so the VM pulls a small model on CPU.
fail=0
ok()  { echo "[OK]   $*"; }
bad() { echo "[FAIL] $*"; fail=1; }

[ "$(findmnt -no FSTYPE /run/stateless)" = tmpfs ] && ok "/run/stateless: $(findmnt -no FSTYPE,OPTIONS /run/stateless)" || bad "/run/stateless not tmpfs"
systemctl is-active -q ollama.service && ok "ollama.service active" || bad "ollama.service: $(systemctl is-active ollama.service)"
ss -ltn | grep -q '0.0.0.0:11434\|\*:11434' && ok "listening on all interfaces :11434" || bad "not listening on 0.0.0.0:11434"

# wait for the pull service to finish (success -> inactive, failure -> restarting)
for _ in $(seq 1 180); do
  journalctl -b -u ollama-model-pull.service -o cat | grep -q '^ready: ' && break
  sleep 5
done
journalctl -b -u ollama-model-pull.service -o cat | grep -q '^ready: ' && ok "pull + warm-up finished" || bad "pull did not finish"
echo "---- ollama-model-pull log ----"
journalctl -b -u ollama-model-pull.service -o cat | tail -n 25
echo "-------------------------------"

models=$(du -sh /run/stateless/ollama/models 2>/dev/null | cut -f1)
ok "models on RAM disk: $models"
[ "$(findmnt -no TARGET --target /run/stateless/ollama/models)" = /run/stateless ] && ok "models dir is on the tmpfs" || bad "models dir not on tmpfs"
curl -fs http://127.0.0.1:11434/api/ps | jq -e '.models | length > 0' >/dev/null && ok "model loaded (api/ps)" || bad "no model loaded"

exit $fail
