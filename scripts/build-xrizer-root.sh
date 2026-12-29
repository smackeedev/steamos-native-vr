#!/usr/bin/env bash
# Mount the workspace into the prepared root, then drop privileges before
# executing Cargo. Do not run project build scripts as root.
set -euo pipefail
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
(( EUID == 0 )) || die "invoke through install.sh --build-xrizer"
(( $# == 7 )) || die "invalid build arguments"
work=$1
uid=$2
gid=$3
build_id=$4
jobs=$5
prefix=$6
stage_name=$7
[[ "$uid" =~ ^[1-9][0-9]*$ && "$gid" =~ ^[1-9][0-9]*$ ]] || die "invalid build identity"
[[ "$uid" == "${SUDO_UID:-}" && "$gid" == "${SUDO_GID:-}" ]] || die "build user must be the invoking sudo user"
[[ "$build_id" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ && "$jobs" =~ ^[1-9][0-9]*$ ]] || die "invalid build ID or job count"
[[ "$prefix" == /home/steamos-native-vr/runtime/upstream-xrizer ]] || die "unexpected runtime prefix"
[[ "$stage_name" =~ ^stage\.pending\.[a-zA-Z0-9]+$ ]] || die "invalid staging directory"
[[ "$work" == /* && -d "$work" && ! -L "$work" && "$(stat -c %u -- "$work")" == "$uid" ]] ||
    die "workspace must be an absolute directory owned by the invoking user"
source /etc/os-release
[[ "${ID:-}" == steamos && "${BUILD_ID:-}" == "$build_id" ]] || die "host build changed; prepare again"
# Reuse the audited root directory checks and ABI verification.
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$script_dir/prepare-build-root.sh"
project=/home/steamos-native-vr
parent=$(build_root_parent upstream-xrizer)
build="$parent/$build_id"
rootfs="$build/rootfs"
for dir in / /home "$project" "$project/build-roots" "$parent" "$build" "$rootfs"; do
    check_dir "$dir"
done
[[ -f "$build/ready" && ! -L "$build/ready" && "$(cat "$build/ready")" == "$build_id" ]] ||
    die "build root is not ready"
exec 9>"$parent/.prepare.lock"
flock -n 9 || die "build root is busy"
ensure_dir "$rootfs/work"
root_mounted=0
work_mounted=0
cleanup() {
    local status=$?
    trap - EXIT
    if (( work_mounted )); then umount -- "$rootfs/work" || status=1; fi
    if (( root_mounted )); then umount -- "$rootfs" || status=1; fi
    exit "$status"
}
trap cleanup EXIT
mount --bind "$rootfs" "$rootfs"
root_mounted=1
verify_abi "$rootfs"
# Add only the required toolchain to the isolated guest. Do not refresh
# package databases or install anything through the host package manager.
arch-chroot "$rootfs" pacman -S --needed --noconfirm rust clang
verify_abi "$rootfs"
arch-chroot "$rootfs" pacman -Q >"$build/packages.txt"
arch-chroot "$rootfs" pacman -Qqe >"$build/explicit-packages.txt"
mount --bind "$work" "$rootfs/work"
work_mounted=1

guest_build="/work/by-os/$build_id/xrizer"
guest_source=/work/sources/xrizer
guest_target="$guest_build/target"
guest_stage="$guest_build/$stage_name"
guest=(arch-chroot -u "$uid:$gid" "$rootfs" /usr/bin/env -i
       "HOME=$guest_build/home" PATH=/usr/bin:/bin LANG=C.UTF-8
       "CARGO_HOME=$guest_build/cargo" "CARGO_TARGET_DIR=$guest_target"
       "CARGO_BUILD_JOBS=$jobs" "XRIZER_INSTALL_PREFIX=$prefix/xrizer")

"${guest[@]}" /usr/bin/rustc --version
"${guest[@]}" /usr/bin/cargo --version
"${guest[@]}" /usr/bin/clang --version
"${guest[@]}" /usr/bin/glslc --version

# The upstream xbuild alias runs the xbuild package and then launches a
# nested cargo build. Lock both invocations, and enable the static-openxr
# feature used by upstream CI (the default Monado feature stays enabled).
"${guest[@]}" /usr/bin/bash -c '
    cd -- "$1"
    exec /usr/bin/cargo run --locked --package xbuild --quiet -- \
        --release --locked --features static-openxr --jobs "$2"
' -- "$guest_source" "$jobs"

# xbuild generates a vrclient symlink to an absolute path in the guest.
# Copy the actual file into the staged runtime instead, just as upstream CI
# dereferences symlinks for its downloadable artifact.
"${guest[@]}" /usr/bin/install -d "$guest_stage/bin/linux64"
"${guest[@]}" /usr/bin/install -m 0755 \
    "$guest_target/release/bin/linux64/vrclient.so" "$guest_stage/bin/linux64/vrclient.so"
"${guest[@]}" /usr/bin/install -m 0644 \
    "$guest_target/release/bin/version.txt" "$guest_stage/bin/version.txt"
"${guest[@]}" /usr/bin/install -m 0644 \
    "$guest_target/release/openvrpaths.vrpath" "$guest_stage/openvrpaths.vrpath"
"${guest[@]}" /usr/bin/readelf -h "$guest_stage/bin/linux64/vrclient.so"
"${guest[@]}" /usr/bin/grep -Fq "$prefix/xrizer" "$guest_stage/openvrpaths.vrpath" ||
    die "staged xrizer runtime path is incorrect"
printf 'xrizer compilation and staging completed. No runtime or host files deployed.\n'
