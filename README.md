# Stateless Ollama USB

USB-ről induló, grafikus felület nélküli Linux, amely egy Ollama szervert futtat a
helyi hálózaton. A modellt (alapból `gpt-oss:20b`) **minden indításkor letölti egy
RAM-diszkre**; újraindítás után semmi nem marad meg. A gép belső lemezeit a rendszer
nem is látja.

Célgép: Intel Core i5-9600F, NVIDIA RTX 5060 (8 GB), 32 GB RAM, 4 GB-os vagy nagyobb
pendrive. Az ISO kb. 1,8 GB.

## Gyors kezdés

```bash
./build.sh                       # → out/stateless-ollama-<dátum>-x86_64.iso
lsblk                            # a pendrive eszközneve, pl. /dev/sdX — NAGYON figyelj rá!
sudo dd if=out/stateless-ollama-<dátum>-x86_64.iso of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress
```

A célgépen a BIOS/UEFI-ben a **Secure Boot legyen kikapcsolva** (az NVIDIA kernelmodul
nincs aláírva), majd indíts a pendrive-ról. UEFI és régi BIOS mód is működik.
Az induláshoz és a modell letöltéséhez **vezetékes hálózat és internet** kell
(DHCP). A pendrive-nak futás közben bent kell maradnia.

Az építéshez kell: Docker, `zstd`, `curl`, kb. 10 GB szabad hely. Az építés egy rögzített
Arch Linux konténerben fut; a gazdagép rendszerét nem módosítja.

## Mit látsz a képernyőn

- **tty1 (alapértelmezett):** felül két rögzített sor: az API címe(i)
  (`http://<IP>:11434`, `ollama-usb.local`) és a modell állapota (letöltés / betöltve,
  mekkora része van a GPU-n). Alatta az élő napló: letöltési folyamat
  (`pull gpt-oss:20b: 42% 5.9/13.7 GB 115 MB/s ETA 1m3s`), a modell betöltése és minden
  API-kérés (`[GIN] ... POST "/api/chat"`).
- **Alt+F2:** root shell helyi hibakereséshez. **Alt+F1:** vissza a naplóhoz.
- **5 perc billentyűleütés nélkül a kijelző kikapcsol**; bármely gomb felébreszti
  (a napló közben fut tovább).

## Elérés a hálózatról

```bash
curl http://ollama-usb.local:11434/api/version
curl http://ollama-usb.local:11434/api/chat -d '{"model":"gpt-oss:20b","messages":[{"role":"user","content":"Szia!"}]}'
```

- Az `ollama-usb.local` név mDNS-sel működik (Linux Avahi/resolved, macOS, Windows 10+);
  ha nem, használd a képernyő tetején látható IP-címet.
- OpenAI-kompatibilis végpont: `http://ollama-usb.local:11434/v1` (pl. LiteLLM-hez).
- **Az API-nak nincs jelszava**: a helyi hálózaton bárki használhatja. Csak megbízható
  hálózaton futtasd.
- A tűzfal kívülről csak a 11434-es TCP portot engedi (fejlesztői buildben a 22-t is).
- **Alapértelmezett kimeneti korlát:** ha egy kérés nem ad meg `num_predict`/`max_tokens`
  értéket, a válasz legfeljebb 24 000 token (elszabaduló generálás ellen). A kliens saját
  korlátja mindig felülírja.

## Beállítások

Minden beállítás egy helyen van: [`profile/airootfs/etc/ollama/stateless.env`](profile/airootfs/etc/ollama/stateless.env).
Módosítás után újra kell építeni az ISO-t.

| Változó | Alapérték | Jelentés |
|---|---|---|
| `OLLAMA_MODEL` | `gpt-oss:20b` | Indításkor letöltött modell |
| `OLLAMA_WARMUP` | `1` | Letöltés után azonnal betölti a modellt (egy 1 tokenes kéréssel) |
| `OLLAMA_NUM_PREDICT` | `24000` | Alapértelmezett kimeneti korlát; `-1` = nincs |
| `OLLAMA_CONTEXT_LENGTH` | `65536` | Kontextusablak (64K-nál kb. 7 GB VRAM-ot használ a 8-ból) |
| `OLLAMA_KV_CACHE_TYPE` | `q8_0` | KV-cache pontossága |
| `OLLAMA_FLASH_ATTENTION` | `1` | Flash Attention |
| `OLLAMA_NUM_PARALLEL` | `1` | Egyszerre feldolgozott kérések száma |
| `OLLAMA_KEEP_ALIVE` | `120m` | Ennyi tétlen idő után üríti a modellt a memóriából |

**Másik modell egy indításra:** a boot menüben (UEFI: `e`, BIOS: `Tab`) a kernel
parancssor végére írd: `ollama.model=qwen3:8b`.

A RAM-diszk (`/run/stateless`) felső korlátja 18 GB — ez plafon, nem lefoglalt memória.
Ennél nagyobb modellhez a [`run-stateless.mount`](profile/airootfs/etc/systemd/system/run-stateless.mount)
`size=` értékét is emelni kell.

## Fejlesztői build SSH-val

```bash
mkdir -p dev && cp ~/.ssh/id_ed25519.pub dev/authorized_keys
./build.sh --dev                 # → out/stateless-ollama-dev-<dátum>-x86_64.iso
ssh root@ollama-usb.local
```

- Csak kulccsal lehet belépni, jelszóval soha.
- A gép SSH-azonosítója az első `--dev` buildnél jön létre a `dev/` mappában, így az
  ujjlenyomat újraindítás és újraépítés után is ugyanaz marad.
- A `dev/` mappa nincs a gitben. A normál (`./build.sh`) buildben nincs SSH-szerver.

## Hibaelhárítás

A tty2-n (Alt+F2) vagy SSH-n:

```bash
stateless-preflight          # teljes állapotellenőrzés: RAM-diszk, swap, lemezek, GPU, API, tűzfal
journalctl -u ollama -f      # az Ollama teljes, szűretlen naplója
journalctl -u ollama-model-pull
ollama ps; nvidia-smi; nvtop; free -h; df -h /run/stateless
```

| Tünet | Ok / teendő |
|---|---|
| A letöltés hibát ír és 15 mp-enként újrapróbál | Nincs hálózat/internet, vagy rossz a modellnév |
| `NVIDIA GPU not available` | Secure Boot be van kapcsolva, vagy nem RTX 50xx-kompatibilis a kártya |
| A modell csak részben van a GPU-n | Normális: a 13 GB-os modell nem fér el 8 GB VRAM-ban, a maradék a CPU-n fut |
| Nem indul a pendrive-ról | Boot menüben válaszd a pendrive-ot; Secure Boot ki; próbáld UEFI/BIOS módban is |
| `ollama-usb.local` nem található | A kliens nem támogatja az mDNS-t: használd az IP-címet |

## Hogyan stateless

- A rendszer a pendrive-on lévő **csak olvasható** lemezképről fut; a változások egy
  kis RAM-rétegbe kerülnek (`copytoram=n`: a rendszer maga nem töltődik a RAM-ba).
- A modell és az Ollama minden adata a `/run/stateless` RAM-diszken van.
- Nincs swap, nincs hibernálás, a napló csak RAM-ban van.
- A belső lemezek meghajtói (`nvme`, `ahci`) le vannak tiltva, így a belső SSD/HDD
  nem is látszik; a GPT alapú automatikus csatolás is ki van kapcsolva. Az `ahci` a
  kernelbe van fordítva, ezért azt az `initcall_blacklist` tiltja (a `modprobe.blacklist`
  csak modulokra hat).

Kernel parancssor (mindkét boot menüben):

```
copytoram=n systemd.gpt_auto=0 noresume modprobe.blacklist=nvme,ahci,nouveau
initcall_blacklist=ahci_pci_driver_init
nvidia-drm.modeset=1 quiet loglevel=3 systemd.show_status=error consoleblank=300
```

## A projekt felépítése

```
build.sh                 ISO építése ([--dev]); méretkorlát: 3,5 GiB
versions.env             rögzített verziók: Arch konténer, Arch csomag-snapshot, Ollama + sha256
profile/                 archiso profil
  packages.x86_64        csomaglista (linux-lts, nvidia-open-lts, nvidia-utils, nftables, …)
  airootfs/              a futó rendszer fájljai (szolgáltatások, szkriptek, beállítások)
  airootfs.symlinks      a builder által létrehozott symlinkek (engedélyezett szolgáltatások stb.)
  efiboot/ syslinux/     UEFI és BIOS boot menü
profile-dev/             csak a --dev buildbe kerülő részek (SSH)
tools/builder.sh         a konténerben futó építés (mkarchiso)
tools/fetch-ollama.sh    Ollama letöltése, ellenőrzése, a felesleges GPU-backendek törlése
tools/test-qemu.sh       ISO indítása QEMU-ban pendrive-ként (UEFI / BIOS / közvetlen + soros konzol)
tools/qemu-ctl.py        képernyőkép, billentyűk, parancsok a VM-ben
tests/guest/             lépésenkénti ellenőrző szkriptek a futó rendszerhez
docs/                    háttéranyagok
PLAN.md                  a terv és a lépések
```

Az ISO mellé az `out/<iso>.sizes.txt` méretjelentés is elkészül (a legnagyobb csomagok).

### Tesztelés QEMU-ban

```bash
tools/test-qemu.sh out/stateless-ollama-<dátum>-x86_64.iso          # ablakban, UEFI
tools/test-qemu.sh --direct --headless --append "ollama.model=qwen3:0.6b" out/…iso
tools/qemu-ctl.py wait 'automatic login' 180
tools/qemu-ctl.py runfile tests/guest/step5-services.sh 600
tools/qemu-ctl.py quit
```

A VM API-ja a gazdagépről: `http://127.0.0.1:11435`. További kapcsolók: `--bios`,
`--extra-disks` (NVMe + SATA lemez az izoláció teszteléséhez), `--lan K` és `--name`
(több VM közös virtuális hálózaton). A GPU csak valódi gépen tesztelhető.

### Verziók frissítése

- **Ollama:** `versions.env` → `OLLAMA_VERSION` és `OLLAMA_SHA256` (a GitHub release
  `sha256sum.txt` fájljából), utána `./build.sh`.
- **Arch csomagok (kernel, NVIDIA driver):** `ARCH_SNAPSHOT` egy újabb dátumra
  (`YYYY/MM/DD`, Arch Linux Archive).
