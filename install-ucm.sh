#!/usr/bin/env bash
# Install the TAS2783 UCM device file that alsa-ucm-conf 1.2.16.1 does not ship.
# Adds one new file; no packaged file is modified. No reboot needed.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
DST=/usr/share/alsa/ucm2/sof-soundwire/tas2783.conf

if pacman -Qo "$DST" >/dev/null 2>&1; then
  echo "$DST is already provided by a package; nothing to do."
  exit 0
fi
sudo install -Dm644 "$HERE/ucm/sof-soundwire/tas2783.conf" "$DST"
systemctl --user restart wireplumber pipewire pipewire-pulse
echo "Installed $DST and restarted PipeWire. Check: wpctl status"
