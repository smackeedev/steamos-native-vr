#!/usr/bin/env bash
# Unprivileged driver for profile-specific Monado compilation and staging.
set -euo pipefail
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
(( EUID != 0 )) || die "run as your normal user"
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/profile-selection.sh"
profile_select "$root" "${2:-upstream-xrizer}" || die "unknown build profile"
# The fetch helper exposes verification without initiating network operations.
source "$root/scripts/fetch-sources.sh"
source /etc/os-release
[[ "${ID:-}" == steamos ]] || die "this build stage requires SteamOS"
[[ "${BUILD_ID:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || die "invalid SteamOS build ID"
jobs=${1:-$BUILD_JOBS}
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || die "invalid build jobs"
work="$root/build/$WORKSPACE_SUBDIR"
ready="$BUILD_ROOT_PARENT/$BUILD_ID/ready"
[[ -r "$ready" && "$(cat "$ready")" == "$BUILD_ID" ]] ||
    die "build root not ready for this SteamOS build; run --prepare first"
case "$PROFILE_IMPLEMENTATION" in
    upstream-xrizer) checkout="$work/sources/monado" ;;
    driverkit-edup) checkout="$work/sources/driverkit" ;;
    *) die "unsupported build profile" ;;
esac
[[ -d "$checkout" && ! -L "$checkout" ]] || die "run --fetch first"
verify_checkout "$checkout" "$MONADO_URL" "$MONADO_REV"
if [[ "$PROFILE_IMPLEMENTATION" == driverkit-edup ]]; then
    [[ -d "$checkout/monado" && ! -L "$checkout/monado" && -f "$checkout/monado/CMakeLists.txt" ]] ||
        die "bundled DriverKit Monado source not found"
fi
# Serialize compilation and deployment in this profile workspace. Keep a
# completed stage intact and publish a new one only after the build succeeds.
work=$(realpath -e -- "$work")
exec 9>"$work/.compile.lock"
flock -n 9 || die "another compilation is running"
builddir="$work/by-os/$BUILD_ID/monado"
mkdir -p -- "$builddir/compile" "$builddir/home"
[[ ! -e "$builddir/stage" && ! -L "$builddir/stage" ]] ||
    die "a staged installation already exists: $builddir/stage; preserve or move it aside before rebuilding"
stage=$(mktemp -d "$builddir/stage.pending.XXXXXXXX")
stage_name=$(basename -- "$stage")
printf 'Profile: %s\nMonado source: %s\nBuild directory: %s\nFinal runtime prefix (not deployed yet): %s\n' \
    "$PROFILE_ID" "$MONADO_REV" "$builddir" "$INSTALL_PREFIX"
# Mount operations need root; the helper drops back to this user for CMake.
if sudo /usr/bin/unshare --mount --propagation private /usr/bin/bash \
    "$root/scripts/build-monado-root.sh" "$work" "$(id -u)" "$(id -g)" \
    "$BUILD_ID" "$jobs" "$INSTALL_PREFIX" "$stage_name" 2>&1 | tee "$builddir/build.log"; then
    mv -T -- "$stage" "$builddir/stage"
    printf 'Monado staged at: %s/stage%s\nRuntime not deployed. Log: %s/build.log\n' \
        "$builddir" "$INSTALL_PREFIX" "$builddir"
else
    printf 'Build failed. Preserved pending stage: %s\nLog: %s/build.log\n' "$stage" "$builddir" >&2
    exit 1
fi
