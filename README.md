# Stateless Ollama USB Appliance — projektváz

## Cél

Grafikus felület nélküli, USB-ről induló Linux-rendszer az alábbi célgépre:

- Intel Core i5-9600F
- NVIDIA GeForce RTX 5060
- 32 GB rendszermemória
- 8 GB-os USB boot-adathordozó
- Ollama Docker-konténerben, `gpt-oss:20b` modellel
- 64K alapértelmezett kontextus, Flash Attention, Q8_0 KV-cache, egy párhuzamos kérés
- A modell letöltése minden bootkor RAM-alapú tárhelyre, az Ollama indulását követően automatikusan
- Opcionális automatikus modell-bemelegítés (egy minimális generálási kéréssel)
- Nincs swap, nincs GUI, nincs automatikus belső meghajtó-csatolás
- Újraindításkor a modell, Docker-tároló és futásidejű állapot elvész

## Mi van ebben a csomagban?

- `rootfs/`: fájlrendszer-overlay. A könyvtárstruktúra a célrendszer abszolút útvonalait képezi le; például `rootfs/etc/docker/daemon.json` célútvonala `/etc/docker/daemon.json`.
- `Dockerfile`: konfigurációs overlay-image készítéséhez `FROM scratch` alapról. Ez **nem** bootolható Linux és nem helyettesíti a host rendszerindítását.
- `tools/make-overlay-tar.sh`: overlay-tar készítése.
- `tools/apply-overlay-to-staging-root.sh`: overlay másolása egy külön staging rootfs könyvtárba; a futó `/` célként tiltott.
- `tools/create-ollama-image-archive.sh`: Ollama Docker-image tömörített archívumának készítése.
- `tools/validate-package.sh`: alapvető szintaktikai és csomagellenőrzések.
- `docs/BOOT-CMDLINE.txt`: kernel command-line tervezet a belső lemezek auto-felderítésének tiltásához.
- `docs/ABSOLUTE_PATH_MANIFEST.md`: forrásfájl → célútvonal lista.

**Ez a ZIP projektváz és konfigurációs csomag, nem kész bootolható ISO/IMG.** Nem tartalmaz Linux kernelt/initramfs-t, disztribúció rootfs-t, NVIDIA kernelmodult/drivercsomagot, NVIDIA Container Toolkitet, Docker Engine-t vagy kész Ollama Docker-image-et. Ezeket a boot-image építési szakaszban kell beépíteni. A Docker-image archívum szándékosan nincs a ZIP-be csomagolva.

## Fő architektúra

1. Egy minimalista, grafikus felület nélküli, célgépre épített Linux-image indul USB-ről.
2. A boot-image `/etc/fstab` fájljában nincs belső blokk-eszközökre mutató csatolás. A kernel command line-ba `systemd.gpt_auto=0` kerül; a konkrét initramfs alapján külön ellenőrizendő az LUKS/LVM/RAID automatikus felderítésének letiltása is. A rendszerben nem lehet olyan automatikus diszkfelderítő szolgáltatás, amely belső meghajtókat csatol.
3. A boot során létrejön egyetlen RAM-alapú `tmpfs`: `/run/stateless`, `size=22G` maximális mérettel. Ez **plafon, nem előre lefoglalt memória**.
4. A Docker `data-root` és a containerd snapshot-tároló is ezen a tmpfs-en van. A containerd runtime-state `/run/containerd` alatt marad, amely normál rendszerben is RAM-alapú `/run`.
5. Az Ollama adatai `/run/stateless/ollama` alatt vannak. A `gpt-oss:20b` letöltése a Docker konténer indulása után automatikusan elindul, nem vár első felhasználói API-kérésre.
6. Sikeres letöltés után a szolgáltatás egy minimális generálással előre betölti a modellt a futtatási környezetbe. A keep-alive 120 perc.
7. A leállításkor a konténer szabályosan leáll; a RAM-tár tartalma a következő rebootkor mindenképpen eltűnik.

## Memóriaköltségvetés és korlátok

A 32 GB RAM-os célgépen a `22G` tmpfs-korlát azért van, hogy a modellfájl és a Docker/containerd adatok ne foglalhassák el korlátlanul a memóriát. A 14 GB-os modellfájl RAM-ban tárolódik; a memóriába mmap-olt fájllapok nem szükségszerűen jelentenek egy második, teljes fájlméretű példányt, de futás közben további RAM kell a CPU-n futó súlyoknak, KV-cache-nek, runtime puffereknek és a rendszernek. Emiatt a tényleges fogyasztást a célgépen mérni kell.

A 64K kontextus, `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0`, `OLLAMA_NUM_PARALLEL=1` beállítások kiindulópontok, nem memória-garanciák. A teljes modell nem garantált, hogy teljes egészében a 8 GB-os RTX 5060 VRAM-jába fér; az Ollama részleges GPU-offloadot használhat. Ellenőrzendő: `nvidia-smi`, `docker exec ollama ollama ps`, `free -h`, `df -h /run/stateless`.

A tmpfs tartalmának swapra írása ellen a terv rendszer-szinten tiltja a swap használatát (`swapoff -a`), és nem konfigurál swapot az image-ben. A végleges kernel/initramfs és bootloader konfigurációban ne legyen hibernációs/resume cél sem.

## 8 GB-os USB: fontos kapacitáskockázat

A modell nem kerül az USB-re; minden induláskor újra letöltődik. Viszont az USB-n el kell férnie a minimalista boot-image-nek és egy előre becsomagolt Ollama Docker-image-nek, különben a Docker nem tud hálózat nélkül indulni. A 8 GB-os eszköz kapacitása szűk lehet a Linux, NVIDIA driverkomponensek és Ollama image együttesének; a végső, tömörített image méretét meg kell mérni. A modellletöltéshez boot után működő hálózat/internet kell.

A konténer image-et a boot-image összeállításakor a következő helyre kell létrehozni, majd tömöríteni:

`/usr/share/stateless-ollama/ollama-image.tar.zst`

Ez a futtatási script által elvárt, **a célrendszer csak olvasható alapképén** lévő fájl. Nem kerül a RAM-diskre tárolás céljából; a `zstd -dc` pipe-on a Docker a RAM-os data-rootba tölti be.

Példa az image-builder környezetben (nem a végleges, hálózat nélküli bootkor fut):

```bash
docker pull ollama/ollama:latest
./tools/create-ollama-image-archive.sh ollama/ollama:latest
```

A `latest` mozgó tag. Éles image-nél válassz és rögzíts egy tesztelt verziót/digestet, és az image archive, Compose fájl és README hivatkozásai legyenek összhangban.

## Fájlok telepítése és build

A `rootfs/` **a leendő, saját boot-image root fájlrendszerének overlay-e**, nem arra való, hogy egy futó, általános célú Linux rendszer `/` könyvtárába gondolkodás nélkül rá legyen másolva. Így elkerülhető, hogy egy meglévő gép Docker-, containerd- vagy mountkonfigurációját véletlenül felülírja.

Overlay-tar létrehozása:

```bash
./tools/make-overlay-tar.sh
```

Vagy másold az overlay-t egy külön, építésre használt rootfs staging könyvtárba (nem a futó gép `/` könyvtárába):

```bash
./tools/apply-overlay-to-staging-root.sh /path/to/staging-rootfs
```

Konfigurációs Docker artifact image létrehozása:

```bash
docker build -t stateless-ollama-overlay:dev .
```

A `FROM scratch` image csak az overlay fájljait csomagolja rétegekbe. Nem futtat systemd-t és nem bootoltat gépet. A host rendszert kezelő systemd-konfigurációk továbbra is a host OS overlay részei, nem az Ollama szolgáltatáskonténer belsejébe valók.

## Boot-image megvalósítási terv

1. **Alap:** minimalista, támogatott Linux-disztribúció és initramfs kiválasztása; kernel, firmware, network stack, systemd, Docker/Compose, containerd, `zstd`, `curl`, `findmnt`, NVIDIA driver és NVIDIA Container Toolkit beépítése.
2. **Disk izoláció:** image `/etc/fstab` fájlja ne tartalmazzon belső blokk-eszközökre mutató bejegyzést; ne legyen `udisks2`, automount vagy belső lemezeket csatoló saját szolgáltatás. A `docs/BOOT-CMDLINE.txt` alapján add meg a `systemd.gpt_auto=0` kernelparamétert; teszteld a célgépen, hogy egy belső SATA/NVMe lemez partíciói nem kerülnek csatolásra.
3. **Stateless storage:** a `run-stateless.mount` és a Docker/containerd drop-in konfigurációk telepítése; a swap off szolgáltatás engedélyezése; a naplózás RAM-ba vagy volatile journalba irányítása.
4. **GPU:** kompatibilis, aktuális NVIDIA driver és toolkit telepítése; a Docker runtime konfigurálása a `nvidia-ctk runtime configure --runtime=docker` ajánlott eljárásával a végleges image build során.
5. **Image preload:** a rögzített Ollama image exportálása zstd-vel tömörített archívumba a fenti abszolút célútvonalon.
6. **Boot-automation:** a mellékelt systemd mount, Docker/containerd drop-in, stack és model-pull szolgáltatások beépítése/engedélyezése.
7. **Teszt:** első boot hálózattal; automatikus 14 GB körüli modellletöltés; `ollama ps` és `nvidia-smi` ellenőrzése; 64K promptterhelés; reboot; annak ellenőrzése, hogy a modell újra letöltődik-e és nincs belső meghajtó csatolva.
8. **Kapacitásmérés:** a kész boot-image legyen 8 GB-nál kisebb megfelelő biztonsági tartalékkal; külön mérd a tmpfs csúcshasználatát és a RAM-csúcsot modellbetöltéskor.

## Gyors ellenőrzés boot után

```bash
findmnt -rn -o SOURCE,TARGET,FSTYPE
swapon --show
findmnt -no FSTYPE,OPTIONS /run/stateless
free -h
df -h /run/stateless
nvidia-smi
docker exec ollama ollama ps
curl -fsS http://127.0.0.1:11434/api/tags
```

Elvárt: `swapon --show` üres; `/run/stateless` típusa `tmpfs`; a belső blokkeszközök egyikének sincs csatolási pontja; az Ollama API válaszol. A boot USB és a root image csatolása a konkrét image-megoldástól függ; a belső meghajtókra vonatkozó tilalmat ettől függetlenül ellenőrizni kell.

## Hivatalos hivatkozások

- Ollama `gpt-oss`:20b modell (14 GB, 128K modellkontextus): https://ollama.com/library/gpt-oss:20b
- Ollama NVIDIA GPU támogatás: https://github.com/ollama/ollama/blob/main/docs/gpu.mdx
- Ollama Docker image: https://ollama.com/blog/ollama-is-now-available-as-an-official-docker-image
- Ollama környezeti változók: https://github.com/ollama/ollama/blob/main/envconfig/config.go
- NVIDIA Container Toolkit, Docker konfiguráció: https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html
- Docker daemon `data-root` és containerd image store: https://docs.docker.com/engine/daemon/
- Docker Compose service referencia: https://docs.docker.com/reference/compose-file/services/
- Linux kernel tmpfs: https://www.kernel.org/doc/html/latest/filesystems/tmpfs.html
- systemd kernel command line: https://www.freedesktop.org/software/systemd/man/latest/kernel-command-line.html
- systemd GPT auto-generator: https://www.freedesktop.org/software/systemd/man/latest/systemd-gpt-auto-generator.html
- systemd unit dokumentáció: https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html

---

Projektállapot: **konfigurációs scaffold**. Buildelni és tesztelni kell a célgépen; ez a ZIP nem állítja, hogy egy kész bootolható eszköz lenne.
