#!/usr/bin/env bash
# Phase 1: resolve the installation plan without modifying the host.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
profile=base
dry_run=0
jobs=''
usage() {
    cat <<'USAGE'
Usage: ./install.sh [--profile base|experimental] --dry-run [--jobs N]

Print the proposed isolated build and installation profile.
Actual builds are not implemented yet. No sudo, downloads, or writes to SteamOS.
USAGE
}
die() { printf 'Error: %s\n' "$*" >&2; exit 2; }
while (($#)); do
    case "$1" in
        --profile) (($# >= 2)) || die "--profile requires a value"; profile=$2; shift 2 ;;
        --jobs) (($# >= 2)) || die "--jobs requires a value"; jobs=$2; shift 2 ;;
        --dry-run) dry_run=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done
case "$profile" in base|experimental) ;; *) die "unknown profile: $profile" ;; esac
if [[ -n "$jobs" && ! "$jobs" =~ ^[1-9][0-9]*$ ]]; then
    die "--jobs must be a positive integer"
fi
((dry_run)) || die "only --dry-run is supported at this stage"
# shellcheck source=/dev/null
source "$root/profiles/$profile.conf"
if [[ "$profile" == experimental ]]; then
    printf 'Profile: experimental (PLANNED, not yet buildable)\nMonado: %s\nBridge: %s\nPassthrough: %s\nAudio: %s\nTarget: %s\n' \
        "$MONADO_VARIANT" "$VR_BRIDGE" "$PASSTHROUGH" "$AUDIO" "$INSTALL_PREFIX"
    exit 0
fi
printf 'Profile: base (reference configuration; installer not yet implemented)\n'
printf 'Monado: %s @ %s\nBridge: %s @ %s\nPassthrough: %s\nAudio: %s\nTarget: %s\n' \
    "$MONADO_VARIANT" "$MONADO_REV" "$VR_BRIDGE" "$XRIZER_REV" "$PASSTHROUGH" "$AUDIO" "$INSTALL_PREFIX"
printf 'Build jobs: %s\nDisplay mode index: %s (89.91 Hz on reference hardware)\nRender scale: %s%%\nCompute: %s\n' \
    "${jobs:-$BUILD_JOBS}" "$DISPLAY_MODE" "$RENDER_SCALE" "$COMPUTE"
cat <<'PLAN'
Planned stages:
  1. Detect SteamOS build and matching Valve package repository versions.
  2. Bootstrap an isolated SteamOS-compatible build root.
  3. Build pinned Monado and xrizer sources.
  4. Stage native runtime and required supplemental libraries.
  5. Verify host linkage, ownership and runtime manifest; deploy separately.
  6. Apply CAP_SYS_NICE to the verified root-owned service and test OpenXR.
No changes made.
PLAN
