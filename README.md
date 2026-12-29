# HP OmniBook Ultra 14 (8EB4): internal speakers on CachyOS 7.3 and 7.4

**English** | [Polski](README.pl.md)

Out-of-tree rebuild of three sound modules, plus one UCM file, that makes the
four internal speakers of the HP OmniBook Ultra Laptop 14-kd0xxx work on a
CachyOS 7.3 or 7.4 kernel. One script installs everything and one removes it again.
Nothing is replaced: the patched modules go to
`/lib/modules/<kernel>/updates/`.

Short version: `./install.sh`, reboot, `./verify.sh`. Details under
[Install](#install).

The fixes are not original work. This repository packages patches written by
others (see [Credits](#credits)) for this kernel and records what was needed
on 7.3.7.

## Tested configuration

| | |
|---|---|
| Machine | HP OmniBook Ultra Laptop 14-kd0xxx, board `8EB4`, BIOS F.06 (2026-06-25) with 7.3.7, F.07 (2026-09-29) with 7.4.0; Intel Panther Lake |
| Audio hardware | 4x TI TAS2783 on SoundWire links 1 and 2, Realtek RT712 on link 3 |
| Kernel | `7.3.7-2-cachyos` (full test), `7.4.0-6-cachyos` (`verify.sh` passes, speakers play); clang, ThinLTO |
| Userspace | alsa-ucm-conf 1.2.16.1, PipeWire 1.6.12, WirePlumber 0.5.19, linux-firmware 20261019, sof-firmware 2026.09.2 |
| Secure Boot | enabled; kernel lockdown `none`, `CONFIG_MODULE_SIG_FORCE` not set |

Result: all five SoundWire peripherals attach, no parity errors, a `Speaker`
PCM and PipeWire sink exist, left and right are on the correct sides, and each
of the four speakers was confirmed audible on its own. The left/right and
per-speaker listening tests were done on 7.3.7 and not repeated on 7.4.

Not tested: headphone jack and HDMI output after the change, suspend/resume,
other BIOS versions, the 6.18 LTS kernel.

BIOS F.07 still sets the wrong `ACTMCTL` values (defect 2), so the patches are
needed there too.

## Symptoms on a stock kernel

- PipeWire offers only "Dummy Output"; `aplay -l` has no `Speaker` device.
- `cat /sys/bus/soundwire/devices/sdw:*/status` shows two amplifiers `UNATTACHED`.
- Kernel log:

  ```
  sof-audio-pci-intel-ptl 0000:00:1f.3: No SoundWire machine driver found for the ACPI-reported configuration
  slave-tas2783 sdw:0:2:0102:0000:01:9: SDW_SCP_BUS_CLOCK_BASE write failed:-61
  soundwire sdw-master-0-2: trf on Slave 2 failed:-5 write addr 8001 count 0
  slave-tas2783 sdw:0:2:0102:0000:01:c: FW download failed: -5
  ```

- Only the RT712 SDCA functions (UAJ, SmartMic, HID) are listed, no SmartAmp.

## What is wrong and what fixes it

| # | Defect | Fix | Module |
|---|---|---|---|
| 1 | The BIOS declares the SDCA Function Topology control of the TAS2783 without a DisCo constant, so `snd-soc-sdca` rejects the function and no speaker DAI is created. | Fall back to SmartAmp for TI `0x0102:0x0000`. | `snd-soc-sdca` |
| 2 | The BIOS overwrites the SoundWire `ACTMCTL` timing properties at `_INI` (`doais = 3`, `doaise2 = 0`). With those values amplifiers drop off the bus shortly after attaching. | DMI quirk forcing `DOAIS = 1`, `DOAISE2 = 1` on links 1 and 2 of board 8EB4. | `soundwire-intel` |
| 3 | Kernel 7.3 splits the stereo stream across the amplifiers by name-prefix parity. On this board an amplifier given only channel 1 stays silent, so only the left side plays. | Per-amplifier channel map keyed on DMI and link/unique ID. Can be switched off at runtime with the `hp8eb4_chmap` module parameter. | `snd-soc-tas2783-sdw` |
| 4 | alsa-ucm-conf 1.2.16.1 has no `sof-soundwire/tas2783.conf`, so the HiFi profile has no Speaker device and PipeWire marks it unavailable. | Add that one file. | userspace |

Defect 3 does not appear on 7.2.x kernels that lack the generic channel split.

Two things that other reports needed were **not** needed here:

- Firmware alias symlinks. The 7.3.7 driver requests `8EB4-1-0xA.bin` and so
  on, which linux-firmware ships under exactly those names.
- A UCM workaround for a missing `spk:` tag. The card components string on
  7.3.7 contains `spk:tas2783`.

## Install

### 1. Check that this applies to you

```sh
cat /sys/class/dmi/id/board_name     # must print 8EB4
uname -r                             # must end in -cachyos
```

The patches are keyed on board 8EB4 and do nothing on other machines.
`rebuild.sh` fetches sources from the `CachyOS/linux` tag that matches the
kernel, so on another distribution the source location and compiler flags in
that script have to be changed first.

### 2. Install the build tools

```sh
sudo pacman -S --needed base-devel clang llvm lld curl git linux-cachyos-headers
```

Use the headers package that matches your kernel flavour (for example
`linux-cachyos-bore-headers`).

### 3. Get the repository and run the installer

```sh
git clone https://github.com/PanKamilS/hp-omnibook-ultra-14-speakers-cachyos
cd hp-omnibook-ultra-14-speakers-cachyos
./install.sh
```

`install.sh` first checks the board, kernel, headers, tools and whether
unsigned modules can load, and stops without changing anything if a check
fails (`./install.sh --check` runs only the checks). It then:

- builds three modules and copies them to `/lib/modules/$(uname -r)/updates/`
  (asks for the sudo password), then runs `depmod`;
- copies `tas2783.conf` to `/usr/share/alsa/ucm2/sof-soundwire/` and restarts
  PipeWire.

No packaged file is modified. No bootloader, kernel parameter or Secure Boot
key is touched. The kernel is marked tainted when the unsigned modules load.

### 4. Reboot and verify

```sh
sudo reboot
./verify.sh
```

Every line of `verify.sh` should read `ok`. The speakers then appear as the
"Speaker" output in the desktop sound settings.

### 5. Test left and right at low volume

```sh
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.25
speaker-test -c 2 -t wav -s 1    # "Front Left" from the left side
speaker-test -c 2 -t wav -s 2    # "Front Right" from the right side
```

Expected kernel log after the reboot:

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

The `HP 8EB4:` lines are logged at the first playback.

## After a kernel update

The modules are built for one exact kernel release and must be rebuilt for
each new one. Before rebooting into the new kernel:

```sh
KVER=<new release, e.g. 7.3.8-1-cachyos> ./rebuild.sh
```

Or reboot first (no speakers), run `./rebuild.sh`, and reboot again. The
script stops if a patch no longer applies cleanly; it never applies with fuzz.

The source tag can carry a lower number than the package: `7.4.0-6` is built
from `cachyos-7.4.0-5`. `rebuild.sh` reads the number from the CachyOS
PKGBUILD, or falls back to the nearest lower tag, and prints the tag it uses.

Run the script as your own user, not with `sudo`; it calls `sudo` itself for
the install step. If you ran `./uninstall.sh` in between, use `./install.sh`
instead, because the UCM file is gone as well.

## After an alsa-ucm-conf update

Once a packaged alsa-ucm-conf ships `sof-soundwire/tas2783.conf`, pacman
refuses the update with "exists in filesystem". Remove the file and repeat the
update:

```sh
sudo rm /usr/share/alsa/ucm2/sof-soundwire/tas2783.conf
```

## Uninstall

```sh
./uninstall.sh
sudo reboot
```

This removes the modules from `updates/`, runs `depmod`, and removes the UCM
file if no package owns it.

## Troubleshooting

| Symptom | Cause and action |
|---|---|
| Speakers gone after a kernel update | The modules were built for the previous kernel. Run `./rebuild.sh` and reboot. |
| `verify.sh`: module "resolves to .../kernel/..." | The override is not installed for this kernel. Run `./rebuild.sh`. |
| `rebuild.sh`: "No tag ..." or "Tag ... does not exist" | No matching `CachyOS/linux` tag was found. Find the tag for your kernel and pass it as `TAG=cachyos-x.y.z-n ./rebuild.sh`. |
| `rebuild.sh`: "Patch ... does not apply" | The kernel source changed. The patch has to be adapted, or is no longer needed because the fix landed upstream. Remove the patch file to skip that module. |
| Modules do not load, log says "Lockdown" or "Key was rejected" | Lockdown is active or signatures are enforced. This repository does not sign modules. |
| No ACTMCTL quirk lines, amplifiers `UNATTACHED` | `soundwire-intel` was loaded from somewhere else (check `modinfo -n soundwire_intel`), or the board name is not `8EB4`. |
| `Speaker` in `aplay -l` but no Speaker output in PipeWire | The UCM file is missing. Run `./install-ucm.sh`. |
| Only the left side plays | The channel map is off or `snd-soc-tas2783-sdw` is the stock module. Check `cat /sys/module/snd_soc_tas2783_sdw/parameters/hp8eb4_chmap` prints `Y`. |
| `error playback without fw download` in a loop, or a divide error in `sdw_compute_params` | Not seen on the tested machine. Two fixes are posted in thesofproject/linux#5732; they are not included here. |

## Not audio: panic at power-off

On the same laptop, kernel 7.4.0-6 can panic at the very end of a power-off:
the screen goes black, Caps Lock blinks and the machine stays on. This is not
caused by the speaker modules. Power-off was clean in all four tries with the
`issei_heci` driver unloaded or blacklisted, and panicked in both tries with it
loaded. The root cause is not confirmed; see
[CachyOS/linux-cachyos#1296](https://github.com/CachyOS/linux-cachyos/issues/1296).

Workaround (not applied by `install.sh`), then reboot:

```sh
echo "blacklist issei_heci" | sudo tee /etc/modprobe.d/issei-shutdown-panic.conf
```

Remove that file once a fixed kernel is out.

## Speaker layout

Each side has two drivers on separate amplifiers. Measured by enabling one
mixer switch at a time:

| Mixer switch | Amplifier | Side | Sound |
|---|---|---|---|
| `Left Spk Switch` | `tas2783-1`, link 1 uid `0xa` | right | brighter |
| `Right Spk Switch` | `tas2783-2`, link 1 uid `0xd` | left | brighter |
| `Left Spk2 Switch` | `tas2783-3`, link 2 uid `0x9` | right | deeper |
| `Right Spk2 Switch` | `tas2783-4`, link 2 uid `0xc` | left | deeper |

The `Left`/`Right` in the switch names is the opposite of the physical side.
Playback is correct; only the names are misleading.

## Repository contents

```
patches/sdca/      SmartAmp function type fallback          -> snd-soc-sdca
patches/sdw/       ACTMCTL DOAIS/DOAISE2 DMI quirk          -> soundwire-intel
patches/tas2783/   per-amplifier stereo channel map         -> snd-soc-tas2783-sdw
ucm/               sof-soundwire/tas2783.conf
install.sh         checks, then rebuild.sh and install-ucm.sh
rebuild.sh         fetch sources, patch, build, install to updates/
install-ucm.sh     install the UCM file
verify.sh          read-only checks
uninstall.sh       remove everything
```

`rebuild.sh` builds a module only when its directory under `patches/` contains
a patch. A fourth slot, `patches/sdw-alloc/`
(`soundwire-generic-allocation`), is defined for the divide-by-zero fix
discussed in thesofproject/linux#5732 and is empty because that fault did not
occur here.

The CachyOS sources for `drivers/soundwire`, `sound/soc/sdca` and
`sound/soc/codecs/tas2783-sdw.c` at tag `cachyos-7.3.7-2` are identical to
kernel.org `v7.3.7`. All three patches apply with line offsets only.

## Status upstream

None of this is in mainline as of kernel 7.3. The maintainers' position in
the SOF pull requests is that the timing values belong in the BIOS `_DSD`, and
a BIOS fix for 8EB4 has reportedly been passed to HP without a release date.
Two newer pull requests (thesofproject/linux#6056 and #6057) take a different
approach to defects 1 and 2 and were tested on BIOS F.07. They are
alternatives to the patches here and should not be combined with the ACTMCTL
quirk.

## Credits

- Kasey Prichard: root-cause analysis and the SDCA and ACTMCTL patches
  ([hp-omnibook-tas2783-sdw](https://github.com/kasemeyer/hp-omnibook-tas2783-sdw),
  [thesofproject/linux#5904](https://github.com/thesofproject/linux/pull/5904)).
  The UCM file also comes from that repository, backported from alsa-ucm-conf.
- Guido Jouret: stereo channel map patch
  ([omacom/omarchy-pkgs#1214](https://github.com/omacom/omarchy-pkgs/pull/1214)).
- Discussion and further reports:
  [thesofproject/linux#5732](https://github.com/thesofproject/linux/issues/5732),
  [omacom/omarchy-pkgs#2100](https://github.com/omacom/omarchy-pkgs/issues/2100),
  [alsa-project/alsa-ucm-conf#886](https://github.com/alsa-project/alsa-ucm-conf/pull/886).

## License

The scripts and the README files are under the MIT license (`LICENSE`). The files
under `patches/` are Linux kernel patches by their respective authors,
GPL-2.0. `ucm/sof-soundwire/tas2783.conf` derives from alsa-ucm-conf,
BSD-3-Clause.
