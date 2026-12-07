#!/usr/bin/env bash
# Remove everything rebuild.sh and install-ucm.sh installed. Reboot afterwards.
#   ./uninstall.sh            # running kernel
#   KVER=... ./uninstall.sh   # another kernel
set -euo pipefail
KVER=${KVER:-$(uname -r)}
UPD=/lib/modules/$KVER/updates
UCM=/usr/share/alsa/ucm2/sof-soundwire/tas2783.conf

for m in soundwire-intel snd-soc-sdca snd-soc-tas2783-sdw soundwire-generic-allocation; do
  [[ -e $UPD/$m.ko ]] && sudo rm -v "$UPD/$m.ko"
done
sudo rmdir "$UPD" 2>/dev/null || true
sudo depmod -a "$KVER"

# only remove the UCM file if it is ours (not owned by a package)
if [[ -e $UCM ]] && ! pacman -Qo "$UCM" >/dev/null 2>&1; then
  sudo rm -v "$UCM"
fi
echo "Removed. Reboot to return to the stock modules."
