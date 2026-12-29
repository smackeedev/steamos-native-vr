#!/usr/bin/env bash
# Deployment is explicit and separate from compilation.
set -euo pipefail
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
(( EUID != 0 )) || die "run as your normal user"
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/profile-selection.sh"
profile_select "$root" "${1:-upstream-xrizer}" || die "unknown deployment profile"
source "$root/scripts/fetch-sources.sh"
source /etc/os-release
[[ "${ID:-}" == steamos ]] || die "deployment requires SteamOS"
[[ "${BUILD_ID:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || die "invalid SteamOS build ID"
work="$root/build/$WORKSPACE_SUBDIR"
[[ -d "$work" ]] || die "fetch and build the selected profile first"
work=$(realpath -e -- "$work")
exec 9>"$work/.compile.lock"
flock -n 9 || die "another build or deployment is running"
case "$PROFILE_IMPLEMENTATION" in
    upstream-xrizer)
        verify_checkout "$work/sources/monado" "$MONADO_URL" "$MONADO_REV"
        verify_checkout "$work/sources/xrizer" "$XRIZER_URL" "$XRIZER_REV"
        xrizer="$work/by-os/$BUILD_ID/xrizer/stage"
        [[ -f "$xrizer/bin/linux64/vrclient.so" ]] || die "run --build-xrizer first"
        bridge_rev=$XRIZER_REV
        ;;
    driverkit-edup)
        verify_checkout "$work/sources/driverkit" "$MONADO_URL" "$MONADO_REV"
        bridge_rev=none
        ;;
    *) die "unsupported deployment profile" ;;
esac
monado="$work/by-os/$BUILD_ID/monado/stage$INSTALL_PREFIX"
[[ -x "$monado/bin/monado-service" ]] || die "run --build-monado first"
printf 'Deploying %s runtime at %s\n' "$PROFILE_ID" "$INSTALL_PREFIX"
printf 'The existing /var/lib/monado-native installation and SteamOS system configuration will not be modified.\n'
sudo /usr/bin/bash "$root/scripts/deploy-runtime-root.sh" \
    "$work" "$BUILD_ID" "$(id -u)" "$(id -g)" "$MONADO_REV" "$bridge_rev" "$PROFILE_ID"
