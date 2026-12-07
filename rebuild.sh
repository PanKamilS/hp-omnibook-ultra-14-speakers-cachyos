#!/usr/bin/env bash
# Build and install the patched sound modules for a CachyOS kernel.
#
#   ./rebuild.sh                              # for the running kernel
#   KVER=7.3.8-1-cachyos ./rebuild.sh         # for a newly installed kernel, before rebooting into it
#   ./rebuild.sh --build-only                 # build only, no sudo
#
# Steps:
#   1. fetch the sources of exactly this kernel from the CachyOS/linux tag
#      (cachyos-<version>-<n>), only the files of the modules being rebuilt,
#   2. apply patches/<module>/*.patch with --fuzz=0 (stops on any conflict),
#   3. build out of tree (make -C /lib/modules/$KVER/build M=...), with LLVM=1
#      when the kernel was built with clang,
#   4. install ONLY into /lib/modules/$KVER/updates/ (sudo), run depmod and
#      check that modinfo resolves each module to updates/.
# A module is built only if patches/<module>/ contains patches.
# The stock modules under kernel/ are never touched.
set -euo pipefail

HERE=$(dirname "$(readlink -f "$0")")
KVER=${KVER:-$(uname -r)}
KDIR=/lib/modules/$KVER/build
WORK=$HERE/build/$KVER
BUILD_ONLY=0
[[ ${1:-} == --build-only ]] && BUILD_ONLY=1

[[ -d $KDIR ]] || { echo "No kernel headers at $KDIR (install linux-cachyos-headers)"; exit 1; }

# 7.3.7-2-cachyos -> version 7.3.7, tag cachyos-7.3.7-2
VER=${KVER%%-*}
REL=$(echo "$KVER" | sed -E 's/^[0-9.]+-([0-9]+)-.*/\1/')
TAG=${TAG:-cachyos-$VER-$REL}
RAW=https://raw.githubusercontent.com/CachyOS/linux/$TAG

MK=()
if grep -q '^CONFIG_CC_IS_CLANG=y' "$KDIR/.config"; then MK+=(LLVM=1); fi

# name | kernel subdirectory | module | objects | source files
MODULES=(
  "sdw|drivers/soundwire|soundwire-intel|intel.o intel_ace2x.o intel_ace2x_debugfs.o intel_auxdevice.o intel_init.o dmi-quirks.o intel_bus_common.o|intel.c intel_ace2x.c intel_ace2x_debugfs.c intel_auxdevice.c intel_init.c dmi-quirks.c intel_bus_common.c intel.h intel_auxdevice.h bus.h cadence_master.h"
  "sdca|sound/soc/sdca|snd-soc-sdca|sdca_functions.o sdca_device.o sdca_function_device.o sdca_regmap.o sdca_asoc.o sdca_ump.o sdca_hid.o sdca_interrupts.o sdca_jack.o sdca_fdl.o|sdca_functions.c sdca_device.c sdca_function_device.c sdca_function_device.h sdca_regmap.c sdca_asoc.c sdca_ump.c sdca_hid.c sdca_interrupts.c sdca_jack.c sdca_fdl.c"
  "tas2783|sound/soc/codecs|snd-soc-tas2783-sdw|tas2783-sdw.o|tas2783-sdw.c tas2783.h"
  "sdw-alloc|drivers/soundwire|soundwire-generic-allocation|generic_bandwidth_allocation.o|generic_bandwidth_allocation.c bus.h"
)
# The snd-soc-sdca object list above assumes these options are built in.
for o in SND_SOC_SDCA_HID SND_SOC_SDCA_IRQ SND_SOC_SDCA_FDL; do
  grep -q "^CONFIG_$o=y" "$KDIR/.config" || { echo "CONFIG_$o is not =y in $KVER: adjust the snd-soc-sdca object list in this script"; exit 1; }
done

fetch() { # url file
  local i
  for i in 1 2 3 4 5; do curl -sfL -o "$2" "$1" && return 0; sleep 2; done
  echo "Download failed: $1"; return 1
}

echo "== Kernel $KVER, sources from tag $TAG ${MK[*]}"
mkdir -p "$WORK"; fetch "$RAW/Makefile" "$WORK/Makefile.top" || true
grep -q "^SUBLEVEL = ${VER##*.}$" "$WORK/Makefile.top" 2>/dev/null \
  || { echo "Tag $TAG does not exist or does not match $VER (set TAG=... by hand)"; exit 1; }

BUILT=()
for m in "${MODULES[@]}"; do
  IFS='|' read -r name sub mod objs files <<<"$m"
  shopt -s nullglob; patches=("$HERE/patches/$name"/*.patch); shopt -u nullglob
  [[ ${#patches[@]} -gt 0 ]] || continue
  d=$WORK/$name
  rm -rf "$d"; mkdir -p "$d"
  echo "== $mod: fetching sources"
  for f in $files; do fetch "$RAW/$sub/$f" "$d/$f"; done
  # -pN so that a/<sub>/<file> becomes <file>
  strip=$(( $(tr -cd / <<<"$sub" | wc -c) + 2 ))
  for p in "${patches[@]}"; do
    echo "   patch $(basename "$p")"
    (cd "$d" && patch -p"$strip" --fuzz=0 --no-backup-if-mismatch -s < "$p") \
      || { echo "Patch $(basename "$p") does not apply to $VER. Stopping."; exit 1; }
  done
  printf '%s-y := %s\nobj-m += %s.o\n' "$mod" "$objs" "$mod" > "$d/Kbuild"
  echo "== $mod: building"
  command make -j"$(nproc)" -C "$KDIR" M="$d" "${MK[@]}" modules >"$d/build.log" 2>&1 \
    || { tail -30 "$d/build.log"; echo "Build of $mod failed"; exit 1; }
  grep -iE 'warning|error' "$d/build.log" || true
  [[ $(modinfo -F vermagic "$d/$mod.ko" | awk '{print $1}') == "$KVER" ]] || { echo "vermagic mismatch"; exit 1; }
  BUILT+=("$d/$mod.ko")
done

[[ ${#BUILT[@]} -gt 0 ]] || { echo "No patches, nothing to build"; exit 1; }
printf 'Built:\n'; printf '  %s\n' "${BUILT[@]}"
[[ $BUILD_ONLY -eq 1 ]] && exit 0

DST=/lib/modules/$KVER/updates
echo
echo "== Installing (sudo): copies the .ko files above to $DST/ and runs depmod -a $KVER."
sudo install -d -m755 "$DST"
for ko in "${BUILT[@]}"; do sudo install -m644 "$ko" "$DST/"; done
# remove an override installed earlier whose patches are gone, so it cannot go stale
for m in "${MODULES[@]}"; do
  IFS='|' read -r name sub mod objs files <<<"$m"
  if ! compgen -G "$HERE/patches/$name/*.patch" >/dev/null && [[ -e $DST/$mod.ko ]]; then
    echo "   removing stale $DST/$mod.ko"; sudo rm -f "$DST/$mod.ko"
  fi
done
sudo depmod -a "$KVER"
for ko in "${BUILT[@]}"; do
  n=$(basename "$ko" .ko | tr - _)
  p=$(modinfo -k "$KVER" -n "$n")
  echo "   $n -> $p"
  [[ $p == "$DST/"* ]] || { echo "ERROR: $n does not resolve to updates/"; exit 1; }
done
echo "Done. Reboot into $KVER."
