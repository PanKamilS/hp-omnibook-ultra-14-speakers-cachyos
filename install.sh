#!/usr/bin/env bash
# One-command install: checks the machine, builds and installs the patched
# modules, installs the UCM file. Reboot afterwards, then run ./verify.sh.
#
#   ./install.sh            # check, build, install (asks for sudo)
#   ./install.sh --check    # run the checks only, change nothing
#   FORCE=1 ./install.sh    # skip the board check (other 8EB4-like boards: untested)
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
KVER=${KVER:-$(uname -r)}
err=0
ok()  { echo "  ok    $*"; }
bad() { echo "  FAIL  $*"; err=1; }

echo "Checks"
board=$(cat /sys/class/dmi/id/board_name 2>/dev/null || true)
vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || true)
if [[ $vendor == HP && $board == 8EB4 ]]; then ok "board HP 8EB4"
elif [[ ${FORCE:-0} == 1 ]]; then echo "  warn  board is '$vendor $board', not HP 8EB4 (FORCE=1)"
else bad "board is '$vendor $board', not HP 8EB4. The patches are keyed on that board and do nothing elsewhere."
fi

[[ $KVER == *cachyos* ]] && ok "kernel $KVER" \
  || bad "kernel $KVER is not a CachyOS kernel; rebuild.sh fetches sources from CachyOS/linux"

[[ -d /lib/modules/$KVER/build ]] && ok "kernel headers present" \
  || bad "no /lib/modules/$KVER/build: install the headers package matching the kernel (linux-cachyos-headers)"

need=(make patch curl)
if grep -qs '^CONFIG_CC_IS_CLANG=y' "/lib/modules/$KVER/build/.config"; then need+=(clang ld.lld llvm-nm); fi
for t in "${need[@]}"; do
  command -v "$t" >/dev/null && ok "$t" || bad "$t not found"
done

lock=$(cat /sys/kernel/security/lockdown 2>/dev/null || echo '[none]')
if [[ $lock != *'[none]'* ]]; then
  bad "kernel lockdown is active ($lock): unsigned modules cannot load"
elif grep -qs '^CONFIG_MODULE_SIG_FORCE=y' "/lib/modules/$KVER/build/.config"; then
  bad "CONFIG_MODULE_SIG_FORCE=y: unsigned modules cannot load"
else
  ok "unsigned modules can load (kernel will be marked tainted)"
fi

[[ $err -eq 0 ]] || { echo; echo "Fix the failed checks and run again. Nothing was changed."; exit 1; }
[[ ${1:-} == --check ]] && { echo; echo "All checks passed. Nothing was changed."; exit 0; }

echo
KVER=$KVER "$HERE/rebuild.sh"
echo
"$HERE/install-ucm.sh"
echo
echo "Installed. Reboot, then run: $HERE/verify.sh"
