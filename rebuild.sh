#!/usr/bin/env bash
# Build and install the patched sound modules for a CachyOS kernel.
#
#   ./rebuild.sh                              # for the running kernel
#   KVER=7.3.8-1-cachyos ./rebuild.sh         # for a newly installed kernel, before rebooting into it
#   ./rebuild.sh --build-only                 # build only, no sudo
#
# Steps:
#   1. find the CachyOS/linux tag this kernel was built from
#      (cachyos-<version>-<n>; TAG=... overrides) and fetch only the source
#      files of the modules being rebuilt,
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

# 7.3.7-2-cachyos -> version 7.3.7, package release 2
VER=${KVER%%-*}
REL=$(echo "$KVER" | sed -E 's/^[0-9.]+-([0-9]+)-.*/\1/')
[[ $REL =~ ^[0-9]+$ ]] || { echo "Cannot read version and release from '$KVER'"; exit 1; }
SRC=https://raw.githubusercontent.com/CachyOS/linux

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

# 0: tag exists, 1: it does not (HTTP 404); stops on anything else, so that a
# network error is never mistaken for a missing tag
tag_exists() { # tag
  local i code
  for i in 1 2 3 4 5; do
    code=$(curl -sL -o /dev/null -w '%{http_code}' "$SRC/$1/Makefile") || true
    case $code in 200) return 0 ;; 404) return 1 ;; esac
    sleep 2
  done
  echo "Cannot check tag $1 (HTTP $code): network problem?" >&2; exit 1
}

# The number in the tag is _tagrel of the CachyOS PKGBUILD, which can lag behind
# pkgrel: 7.4.0-6 is built from cachyos-7.4.0-5. Sets TAG.
find_tag() {
  local pkg=linux-${KVER#"$VER-$REL-"} pb trel n
  TAG=cachyos-$VER-$REL
  tag_exists "$TAG" && return 0
  echo "== No tag $TAG, looking for the one $pkg $VER-$REL was built from"
  pb=$(curl -sfL "https://raw.githubusercontent.com/CachyOS/linux-cachyos/master/$pkg/PKGBUILD" || true)
  # only trust the PKGBUILD when it still describes this very release
  if grep -q "^_major=${VER%.*}$" <<<"$pb" && grep -q "^_minor=${VER##*.}$" <<<"$pb" \
     && grep -q "^pkgrel=$REL$" <<<"$pb"; then
    trel=$(sed -n 's/^_tagrel=\([0-9]\{1,\}\)$/\1/p' <<<"$pb")
    if [[ -n $trel ]] && tag_exists "cachyos-$VER-$trel"; then
      TAG=cachyos-$VER-$trel; echo "   $TAG (_tagrel in the PKGBUILD)"; return 0
    fi
  fi
  for ((n = REL - 1; n >= 1; n--)); do
    if tag_exists "cachyos-$VER-$n"; then
      TAG=cachyos-$VER-$n; echo "   $TAG (nearest lower tag; not confirmed by the PKGBUILD)"; return 0
    fi
  done
  echo "No tag cachyos-$VER-1 to -$REL in CachyOS/linux (set TAG=... by hand)"; exit 1
}

mkdir -p "$WORK"
[[ -w $WORK ]] || { echo "$WORK is not writable (left by a run under sudo?). Remove it: sudo rm -r '$WORK'"; exit 1; }
[[ -n ${TAG:-} ]] || find_tag
RAW=$SRC/$TAG
echo "== Kernel $KVER, sources from tag $TAG ${MK[*]}"
fetch "$RAW/Makefile" "$WORK/Makefile.top" || true
top=$(awk '$1=="VERSION"{v=$3} $1=="PATCHLEVEL"{p=$3} $1=="SUBLEVEL"{s=$3} END{print v"."p"."s}' "$WORK/Makefile.top" 2>/dev/null || true)
[[ $top == "$VER" ]] \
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
