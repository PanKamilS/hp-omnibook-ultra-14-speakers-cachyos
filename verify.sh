#!/usr/bin/env bash
# Read-only checks after reboot. Exit status 0 when every check passes.
fail=0
ok()  { echo "  ok    $*"; }
bad() { echo "  FAIL  $*"; fail=1; }
klog() { journalctl -k -b --no-pager 2>/dev/null || dmesg; }

echo "SoundWire peripherals"
n=0
for d in /sys/bus/soundwire/devices/sdw:*; do
  s=$(cat "$d/status" 2>/dev/null)
  [[ $s == Attached ]] && n=$((n+1)) || bad "$(basename "$d") is $s"
done
[[ $n -eq 5 ]] && ok "5 Attached" || bad "$n of 5 Attached"

echo "Modules"
for m in soundwire_intel snd_soc_sdca snd_soc_tas2783_sdw; do
  p=$(modinfo -n "$m" 2>/dev/null)
  [[ $p == */updates/* ]] && ok "$m from updates/" || bad "$m resolves to $p"
done

echo "Kernel log"
L=$(klog)
c=$(grep -c 'ACTMCTL quirk' <<<"$L");            [[ $c -eq 2 ]] && ok "ACTMCTL quirk on 2 links" || bad "ACTMCTL quirk lines: $c"
c=$(grep -c 'Found Smart Amp function' <<<"$L"); [[ $c -eq 4 ]] && ok "4 SmartAmp functions"     || bad "SmartAmp functions: $c"
c=$(grep -c 'PARITY' <<<"$L");                   [[ $c -eq 0 ]] && ok "no PARITY errors"         || bad "PARITY lines: $c"
c=$(grep -v 'ASoC error (-16)' <<<"$L" | grep -ciE 'tas2783.*(fail|error)|FW download failed')
[[ $c -eq 0 ]] && ok "no tas2783 failures" || bad "tas2783 failure lines: $c"
c=$(grep -c 'HP 8EB4: link' <<<"$L")
[[ $c -eq 4 ]] && ok "stereo map set on 4 amps" || echo "  note  stereo map lines: $c (logged at first playback)"

c=$(grep -c 'tas2783.*ASoC error (-16)' <<<"$L")
[[ $c -eq 0 ]] || echo "  note  tas2783 register reads refused while asleep (-16): $c (kernel 7.4)"

echo "ALSA / PipeWire"
u=/usr/share/alsa/ucm2/sof-soundwire/tas2783.conf
[[ -e $u ]] && ok "UCM file present" || bad "no $u: run ./install-ucm.sh"
aplay -l 2>/dev/null | grep -q 'Speaker' && ok "Speaker PCM present" || bad "no Speaker PCM"
wpctl status 2>/dev/null | grep -q 'Speaker' && ok "PipeWire Speaker sink present" || bad "no PipeWire Speaker sink"

exit $fail
