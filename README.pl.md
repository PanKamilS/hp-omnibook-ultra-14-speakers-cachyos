# HP OmniBook Ultra 14 (8EB4): wbudowane głośniki na CachyOS 7.3 i 7.4

[English](README.md) | **Polski**

Przebudowa trzech modułów dźwięku poza drzewem jądra oraz jeden plik UCM,
dzięki którym działają cztery wbudowane głośniki laptopa HP OmniBook Ultra
Laptop 14-kd0xxx na jądrze CachyOS 7.3 lub 7.4. Jeden skrypt instaluje wszystko, drugi
wszystko usuwa. Nic nie jest podmieniane: załatane moduły trafiają do
`/lib/modules/<jądro>/updates/`.

W skrócie: `./install.sh`, restart, `./verify.sh`. Szczegóły w sekcji
[Instalacja](#instalacja).

Poprawki nie są pracą własną. To repozytorium pakuje łatki napisane przez
inne osoby (patrz [Autorzy](#autorzy)) dla tego jądra i opisuje, co było
potrzebne na 7.3.7.

## Testowana konfiguracja

| | |
|---|---|
| Komputer | HP OmniBook Ultra Laptop 14-kd0xxx, płyta `8EB4`, BIOS F.06 (2026-06-25) z 7.3.7, F.07 (2026-09-29) z 7.4.0; Intel Panther Lake |
| Układ dźwiękowy | 4x TI TAS2783 na liniach SoundWire 1 i 2, Realtek RT712 na linii 3 |
| Jądro | `7.3.7-2-cachyos` (pełny test), `7.4.0-6-cachyos` (`verify.sh` przechodzi, głośniki grają); clang, ThinLTO |
| Przestrzeń użytkownika | alsa-ucm-conf 1.2.16.1, PipeWire 1.6.12, WirePlumber 0.5.19, linux-firmware 20261019, sof-firmware 2026.09.2 |
| Secure Boot | włączony; lockdown jądra `none`, `CONFIG_MODULE_SIG_FORCE` nieustawione |

Wynik: wszystkie pięć urządzeń SoundWire jest podłączonych, nie ma błędów
parzystości, istnieje PCM `Speaker` i wyjście w PipeWire, lewa i prawa strona
są na właściwych miejscach, a każdy z czterech głośników został osobno
potwierdzony na słuch. Testy odsłuchowe stron i pojedynczych głośników
zrobiono na 7.3.7 i nie powtarzano ich na 7.4.

Nie testowano: gniazda słuchawkowego i wyjścia HDMI po zmianie,
usypiania i wybudzania, innych wersji BIOS-u, jądra LTS 6.18.

BIOS F.07 nadal ustawia błędne wartości `ACTMCTL` (usterka 2), więc łatki są
potrzebne także na nim.

## Objawy na fabrycznym jądrze

- PipeWire pokazuje tylko „Głuche wyjście” (Dummy Output); w `aplay -l` nie
  ma urządzenia `Speaker`.
- `cat /sys/bus/soundwire/devices/sdw:*/status` pokazuje dwa wzmacniacze jako
  `UNATTACHED`.
- Log jądra:

  ```
  sof-audio-pci-intel-ptl 0000:00:1f.3: No SoundWire machine driver found for the ACPI-reported configuration
  slave-tas2783 sdw:0:2:0102:0000:01:9: SDW_SCP_BUS_CLOCK_BASE write failed:-61
  soundwire sdw-master-0-2: trf on Slave 2 failed:-5 write addr 8001 count 0
  slave-tas2783 sdw:0:2:0102:0000:01:c: FW download failed: -5
  ```

- Na liście są tylko funkcje SDCA kodeka RT712 (UAJ, SmartMic, HID), bez
  SmartAmp.

## Co jest zepsute i co to naprawia

| # | Usterka | Poprawka | Moduł |
|---|---|---|---|
| 1 | BIOS deklaruje kontrolkę SDCA Function Topology układu TAS2783 bez stałej DisCo, więc `snd-soc-sdca` odrzuca funkcję i nie powstaje DAI głośników. | Przyjęcie typu SmartAmp dla TI `0x0102:0x0000`. | `snd-soc-sdca` |
| 2 | BIOS nadpisuje w `_INI` właściwości taktowania `ACTMCTL` magistrali SoundWire (`doais = 3`, `doaise2 = 0`). Przy tych wartościach wzmacniacze odpadają z magistrali krótko po podłączeniu. | Quirk DMI wymuszający `DOAIS = 1`, `DOAISE2 = 1` na liniach 1 i 2 płyty 8EB4. | `soundwire-intel` |
| 3 | Jądro 7.3 rozdziela strumień stereo między wzmacniacze według parzystości numeru w nazwie. Na tej płycie wzmacniacz, który dostaje tylko kanał 1, milczy, więc gra wyłącznie lewa strona. | Mapa kanałów osobno dla każdego wzmacniacza, według DMI oraz linii i unikalnego ID. Można ją wyłączyć w locie parametrem modułu `hp8eb4_chmap`. | `snd-soc-tas2783-sdw` |
| 4 | alsa-ucm-conf 1.2.16.1 nie zawiera `sof-soundwire/tas2783.conf`, więc profil HiFi nie ma urządzenia Speaker i PipeWire oznacza go jako niedostępny. | Dodanie tego jednego pliku. | przestrzeń użytkownika |

Usterka 3 nie występuje na jądrach 7.2.x, które nie mają ogólnego podziału
kanałów.

Dwie rzeczy potrzebne w innych opisach **nie** były tu potrzebne:

- Dowiązania nazw firmware'u. Sterownik w 7.3.7 żąda plików `8EB4-1-0xA.bin`
  itd., a linux-firmware dostarcza je pod dokładnie takimi nazwami.
- Obejście w UCM dla brakującego tagu `spk:`. Na 7.3.7 napis komponentów
  karty zawiera `spk:tas2783`.

## Instalacja

### 1. Sprawdź, czy to dotyczy twojego sprzętu

```sh
cat /sys/class/dmi/id/board_name     # musi wypisać 8EB4
uname -r                             # musi kończyć się na -cachyos
```

Łatki działają tylko na płycie 8EB4 i na innych komputerach nic nie robią.
`rebuild.sh` pobiera źródła z tagu `CachyOS/linux` odpowiadającego jądru,
więc na innej dystrybucji trzeba najpierw zmienić w tym skrypcie położenie
źródeł i flagi kompilatora.

### 2. Zainstaluj narzędzia do budowania

```sh
sudo pacman -S --needed base-devel clang llvm lld curl git linux-cachyos-headers
```

Użyj pakietu nagłówków pasującego do wariantu jądra (na przykład
`linux-cachyos-bore-headers`).

### 3. Pobierz repozytorium i uruchom instalator

```sh
git clone https://github.com/PanKamilS/hp-omnibook-ultra-14-speakers-cachyos
cd hp-omnibook-ultra-14-speakers-cachyos
./install.sh
```

`install.sh` najpierw sprawdza płytę, jądro, nagłówki, narzędzia oraz to, czy
niepodpisane moduły mogą się załadować. Jeśli któryś test się nie powiedzie,
kończy pracę bez żadnych zmian (`./install.sh --check` uruchamia same testy).
Następnie:

- buduje trzy moduły i kopiuje je do `/lib/modules/$(uname -r)/updates/`
  (pyta o hasło sudo), po czym uruchamia `depmod`;
- kopiuje `tas2783.conf` do `/usr/share/alsa/ucm2/sof-soundwire/` i
  restartuje PipeWire.

Żaden plik z pakietów nie jest modyfikowany. Bootloader, parametry jądra i
klucze Secure Boot pozostają nietknięte. Po załadowaniu niepodpisanych
modułów jądro jest oznaczone jako „tainted”.

Komunikaty skryptów są po angielsku.

### 4. Zrestartuj komputer i sprawdź wynik

```sh
sudo reboot
./verify.sh
```

Każda linia `verify.sh` powinna zaczynać się od `ok`. Głośniki pojawiają się
wtedy jako wyjście „Speaker” w ustawieniach dźwięku.

### 5. Przetestuj lewą i prawą stronę na niskiej głośności

```sh
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.25
speaker-test -c 2 -t wav -s 1    # „Front Left” z lewej strony
speaker-test -c 2 -t wav -s 2    # „Front Right” z prawej strony
```

Oczekiwany log jądra po restarcie:

```
soundwire sdw-master-0-1: ACTMCTL quirk: doais 0x3 -> 0x1, doaise2 0x0 -> 0x1
soundwire sdw-master-0-2: ACTMCTL quirk: doais 0x3 -> 0x1, doaise2 0x0 -> 0x1
acpi device:24: function type not a DisCo constant, using fallback for known peripheral
slave-tas2783 sdw:0:1:0102:0000:01:a: Found Smart Amp function at index 0
slave-tas2783 sdw:0:1:0102:0000:01:a: HP 8EB4: link 1 uid 0xa (tas2783-1) plays right, position 0 on link, ch_mask 0x3
slave-tas2783 sdw:0:1:0102:0000:01:d: HP 8EB4: link 1 uid 0xd (tas2783-2) plays left, position 1 on link, ch_mask 0x2
slave-tas2783 sdw:0:2:0102:0000:01:9: HP 8EB4: link 2 uid 0x9 (tas2783-3) plays right, position 0 on link, ch_mask 0x3
slave-tas2783 sdw:0:2:0102:0000:01:c: HP 8EB4: link 2 uid 0xc (tas2783-4) plays left, position 1 on link, ch_mask 0x2
```

Linie `HP 8EB4:` pojawiają się przy pierwszym odtwarzaniu.

## Po aktualizacji jądra

Moduły są budowane dla jednej, konkretnej wersji jądra i trzeba je
przebudować dla każdej nowej. Przed restartem do nowego jądra:

```sh
KVER=<nowa wersja, np. 7.3.8-1-cachyos> ./rebuild.sh
```

Albo najpierw restart (bez głośników), potem `./rebuild.sh` i drugi restart.
Skrypt zatrzymuje się, gdy łatka przestaje się czysto nakładać; nigdy nie
nakłada jej z dopasowaniem przybliżonym (fuzz).

Tag źródeł może mieć niższy numer niż pakiet: `7.4.0-6` jest zbudowane z
`cachyos-7.4.0-5`. `rebuild.sh` odczytuje ten numer z PKGBUILD CachyOS albo
bierze najbliższy niższy tag i wypisuje, którego używa.

Uruchamiaj skrypt jako zwykły użytkownik, bez `sudo`; sam wywoła `sudo` przy
instalacji. Jeśli w międzyczasie był użyty `./uninstall.sh`, uruchom
`./install.sh`, bo razem z modułami zniknął plik UCM.

## Po aktualizacji alsa-ucm-conf

Gdy pakiet alsa-ucm-conf zacznie dostarczać `sof-soundwire/tas2783.conf`,
pacman odmówi aktualizacji z komunikatem „exists in filesystem”. Usuń plik i
powtórz aktualizację:

```sh
sudo rm /usr/share/alsa/ucm2/sof-soundwire/tas2783.conf
```

## Odinstalowanie

```sh
./uninstall.sh
sudo reboot
```

Skrypt usuwa moduły z `updates/`, uruchamia `depmod` i usuwa plik UCM, o ile
nie należy on do żadnego pakietu.

## Rozwiązywanie problemów

| Objaw | Przyczyna i rozwiązanie |
|---|---|
| Głośniki zniknęły po aktualizacji jądra | Moduły były zbudowane dla poprzedniego jądra. Uruchom `./rebuild.sh` i zrestartuj komputer. |
| `verify.sh`: moduł „resolves to .../kernel/...” | Nakładka nie jest zainstalowana dla tego jądra. Uruchom `./rebuild.sh`. |
| `rebuild.sh`: „No tag ...” albo „Tag ... does not exist” | Nie znaleziono pasującego tagu `CachyOS/linux`. Znajdź tag swojego jądra i podaj go: `TAG=cachyos-x.y.z-n ./rebuild.sh`. |
| `rebuild.sh`: „Patch ... does not apply” | Źródła jądra się zmieniły. Łatkę trzeba dostosować albo nie jest już potrzebna, bo poprawka trafiła do jądra. Usuń plik łatki, żeby pominąć ten moduł. |
| Moduły się nie ładują, w logu „Lockdown” albo „Key was rejected” | Lockdown jest aktywny albo podpisy są wymuszane. To repozytorium nie podpisuje modułów. |
| Brak linii „ACTMCTL quirk”, wzmacniacze `UNATTACHED` | `soundwire-intel` załadował się z innego miejsca (sprawdź `modinfo -n soundwire_intel`) albo nazwa płyty to nie `8EB4`. |
| `Speaker` jest w `aplay -l`, ale w PipeWire nie ma wyjścia Speaker | Brakuje pliku UCM. Uruchom `./install-ucm.sh`. |
| Gra tylko lewa strona | Mapa kanałów jest wyłączona albo `snd-soc-tas2783-sdw` to moduł fabryczny. Sprawdź, czy `cat /sys/module/snd_soc_tas2783_sdw/parameters/hp8eb4_chmap` wypisuje `Y`. |
| `error playback without fw download` w pętli albo błąd dzielenia w `sdw_compute_params` | Nie wystąpiło na testowanym komputerze. Dwie poprawki są opublikowane w thesofproject/linux#5732; nie ma ich w tym repozytorium. |

## Poza dźwiękiem: panika przy wyłączaniu

Na tym samym laptopie jądro 7.4.0-6 potrafi spanikować na samym końcu
wyłączania: ekran gaśnie, Caps Lock miga, a komputer nie gaśnie. Nie powodują
tego moduły głośników. Wszystkie cztery próby z wyładowanym lub zablokowanym
sterownikiem `issei_heci` były czyste, a obie próby z załadowanym skończyły się
paniką. Przyczyna nie jest potwierdzona, zobacz
[CachyOS/linux-cachyos#1296](https://github.com/CachyOS/linux-cachyos/issues/1296).

Obejście (`install.sh` go nie stosuje), potem restart:

```sh
echo "blacklist issei_heci" | sudo tee /etc/modprobe.d/issei-shutdown-panic.conf
```

Usuń ten plik, gdy wyjdzie poprawione jądro.

## Układ głośników

Każda strona ma dwa głośniki na osobnych wzmacniaczach. Zmierzone przez
włączanie po jednym przełączniku miksera:

| Przełącznik miksera | Wzmacniacz | Strona | Brzmienie |
|---|---|---|---|
| `Left Spk Switch` | `tas2783-1`, linia 1 uid `0xa` | prawa | jaśniejsze |
| `Right Spk Switch` | `tas2783-2`, linia 1 uid `0xd` | lewa | jaśniejsze |
| `Left Spk2 Switch` | `tas2783-3`, linia 2 uid `0x9` | prawa | głębsze |
| `Right Spk2 Switch` | `tas2783-4`, linia 2 uid `0xc` | lewa | głębsze |

`Left`/`Right` w nazwach przełączników jest odwrotne do fizycznej strony.
Odtwarzanie jest poprawne; mylące są tylko nazwy.

## Zawartość repozytorium

```
patches/sdca/      przyjęcie typu funkcji SmartAmp          -> snd-soc-sdca
patches/sdw/       quirk DMI dla ACTMCTL DOAIS/DOAISE2      -> soundwire-intel
patches/tas2783/   mapa kanałów stereo dla wzmacniaczy      -> snd-soc-tas2783-sdw
ucm/               sof-soundwire/tas2783.conf
install.sh         testy wstępne, potem rebuild.sh i install-ucm.sh
rebuild.sh         pobranie źródeł, łatki, budowanie, instalacja do updates/
install-ucm.sh     instalacja pliku UCM
verify.sh          testy tylko do odczytu
uninstall.sh       usunięcie wszystkiego
```

`rebuild.sh` buduje moduł tylko wtedy, gdy jego katalog w `patches/` zawiera
łatkę. Czwarte miejsce, `patches/sdw-alloc/`
(`soundwire-generic-allocation`), jest przewidziane na poprawkę dzielenia
przez zero omawianą w thesofproject/linux#5732 i jest puste, bo ten błąd tu
nie wystąpił.

Źródła CachyOS dla `drivers/soundwire`, `sound/soc/sdca` i
`sound/soc/codecs/tas2783-sdw.c` w tagu `cachyos-7.3.7-2` są identyczne z
`v7.3.7` z kernel.org. Wszystkie trzy łatki nakładają się wyłącznie z
przesunięciem linii.

## Stan w upstreamie

Żadna z tych poprawek nie jest w głównej linii jądra w wersji 7.3. Według
opiekunów w pull requestach SOF wartości taktowania powinny znajdować się w
`_DSD` BIOS-u, a poprawka BIOS-u dla 8EB4 została podobno przekazana HP bez
podanej daty wydania. Dwa nowsze pull requesty (thesofproject/linux#6056 i
#6057) podchodzą do usterek 1 i 2 inaczej i były testowane na BIOS-ie F.07.
Są alternatywą dla łatek z tego repozytorium i nie należy ich łączyć z
quirkiem ACTMCTL.

## Autorzy

- Kasey Prichard: analiza przyczyn oraz łatki SDCA i ACTMCTL
  ([hp-omnibook-tas2783-sdw](https://github.com/kasemeyer/hp-omnibook-tas2783-sdw),
  [thesofproject/linux#5904](https://github.com/thesofproject/linux/pull/5904)).
  Plik UCM również pochodzi z tamtego repozytorium, przeniesiony z
  alsa-ucm-conf.
- Guido Jouret: łatka z mapą kanałów stereo
  ([omacom/omarchy-pkgs#1214](https://github.com/omacom/omarchy-pkgs/pull/1214)).
- Dyskusja i dalsze zgłoszenia:
  [thesofproject/linux#5732](https://github.com/thesofproject/linux/issues/5732),
  [omacom/omarchy-pkgs#2100](https://github.com/omacom/omarchy-pkgs/issues/2100),
  [alsa-project/alsa-ucm-conf#886](https://github.com/alsa-project/alsa-ucm-conf/pull/886).

## Licencja

Skrypty i pliki README są na licencji MIT (`LICENSE`). Pliki w `patches/` to
łatki jądra Linux autorstwa wymienionych osób, GPL-2.0.
`ucm/sof-soundwire/tas2783.conf` pochodzi z alsa-ucm-conf, BSD-3-Clause.
