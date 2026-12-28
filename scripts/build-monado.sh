#!/usr/bin/env bash
# Unprivileged driver for the upstream-xrizer Monado build and staging step.
set -euo pipefail
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
(( EUID != 0 )) || die "run as your normal user"
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/profiles/upstream-xrizer.conf"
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
[[ -d "$work/sources/monado" ]] || die "run --fetch first"
verify_checkout "$work/sources/monado" "$MONADO_URL" "$MONADO_REV"
work=$(realpath -e -- "$work")
exec 9>"$work/.compile.lock"
flock -n 9 || die "another compilation is running"
builddir="$work/by-os/$BUILD_ID/monado"
mkdir -p -- "$builddir/compile" "$builddir/home"
[[ ! -e "$builddir/stage" && ! -L "$builddir/stage" ]] ||
    die "a staged installation already exists: $builddir/stage; preserve or move it aside before rebuilding"
stage=$(mktemp -d "$builddir/stage.pending.XXXXXXXX")
stage_name=$(basename -- "$stage")
printf 'Monado source: %s\nBuild directory: %s\nFinal runtime prefix (not deployed yet): %s\n' \
    "$MONADO_REV" "$builddir" "$INSTALL_PREFIX"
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
