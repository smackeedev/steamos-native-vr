#!/usr/bin/env bash
# Mount the workspace into the prepared root, then drop privileges before
# executing CMake. Do not run project build scripts as root.
set -euo pipefail
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
(( EUID == 0 )) || die "invoke through install.sh --build-monado"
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
# Select only supported profile/prefix pairs; do not source profile .conf as root.
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$script_dir/monado-build-config.sh"
monado_build_select "$prefix" || die "unexpected runtime prefix"
[[ "$stage_name" =~ ^stage\.pending\.[a-zA-Z0-9]+$ ]] || die "invalid staging directory"
[[ "$work" == /* && -d "$work" && ! -L "$work" && "$(stat -c %u -- "$work")" == "$uid" ]] ||
    die "workspace must be an absolute directory owned by the invoking user"
source /etc/os-release
[[ "${ID:-}" == steamos && "${BUILD_ID:-}" == "$build_id" ]] || die "host build changed; prepare again"
# Reuse the audited root directory checks and ABI verification.
source "$script_dir/prepare-build-root.sh"
project=/home/steamos-native-vr
parent=$(build_root_parent "$build_profile")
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
mount --bind "$work" "$rootfs/work"
work_mounted=1

guest_build="/work/by-os/$build_id/monado"
guest_compile="$guest_build/compile"
guest_stage="$guest_build/$stage_name"
guest=(arch-chroot -u "$uid:$gid" "$rootfs" /usr/bin/env -i
       "HOME=$guest_build/home" PATH=/usr/bin:/bin LANG=C.UTF-8)

if [[ "$build_profile" == driverkit-edup ]]; then
    # Match DriverKit's release build identification; run Git as build user.
    short_rev=$("${guest[@]}" /usr/bin/git -C /work/sources/driverkit rev-parse --short=9 HEAD)
    [[ "$short_rev" =~ ^[0-9a-f]{9,40}$ ]] || die "invalid DriverKit revision"
    profile_options+=("-DGIT_DESC:STRING=DriverKit-$short_rev")
fi

"${guest[@]}" /usr/bin/cmake -S "$guest_source" -B "$guest_compile" -G Ninja \
    -DBUILD_TESTING=OFF \
    -DCMAKE_BUILD_TYPE=Release \
    "-DCMAKE_INSTALL_PREFIX=$prefix" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    "-DCMAKE_INSTALL_RPATH=$prefix/lib" \
    "-DCMAKE_EXE_LINKER_FLAGS=$exe_linker_flags" \
    -DXRT_BUILD_DRIVER_PSVR2=ON \
    -DXRT_BUILD_DRIVER_STEAMVR_LIGHTHOUSE=OFF \
    -DXRT_BUILD_DRIVER_WMR=OFF \
    -DXRT_HAVE_VULKAN=ON \
    -DXRT_HAVE_WAYLAND_DIRECT=ON \
    -DXRT_FEATURE_OPENXR=ON \
    -DXRT_FEATURE_SERVICE=ON \
    -DXRT_FEATURE_SERVICE_SYSTEMD:BOOL=OFF \
    -DXRT_INSTALL_SYSTEMD_UNIT_FILES=OFF \
    -DXRT_FEATURE_STEAMVR_PLUGIN:BOOL=OFF \
    -DXRT_OPENXR_INSTALL_ACTIVE_RUNTIME:BOOL=OFF \
    -DXRT_OPENXR_INSTALL_MANIFEST_RELATIVE_RUNTIME_PATH=ON \
    "${profile_options[@]}"

# Verify key feature flags rather than assuming a successful CMake exit
# means a PSVR2-ready runtime was configured.
for option in XRT_BUILD_DRIVER_PSVR2 XRT_HAVE_VULKAN XRT_HAVE_WAYLAND_DIRECT \
    XRT_FEATURE_OPENXR XRT_FEATURE_SERVICE "${required_on[@]}"; do
    "${guest[@]}" /usr/bin/grep -Fxq "$option:BOOL=ON" "$guest_compile/CMakeCache.txt" ||
        die "required CMake feature is not enabled: $option"
done
for option in XRT_FEATURE_SERVICE_SYSTEMD XRT_FEATURE_STEAMVR_PLUGIN XRT_OPENXR_INSTALL_ACTIVE_RUNTIME \
    "${required_off[@]}"; do
    "${guest[@]}" /usr/bin/grep -Fxq "$option:BOOL=OFF" "$guest_compile/CMakeCache.txt" ||
        die "unexpected CMake feature enabled: $option"
done

"${guest[@]}" /usr/bin/cmake --build "$guest_compile" --parallel "$jobs"
"${guest[@]}" "DESTDIR=$guest_stage" /usr/bin/cmake --install "$guest_compile"
"${guest[@]}" /usr/bin/test -x "$guest_stage$prefix/bin/monado-service" ||
    die "staging did not produce monado-service"
"${guest[@]}" /usr/bin/test -r "$guest_stage$prefix/share/openxr/1/openxr_monado.json" ||
    die "staging did not produce the OpenXR manifest"
if [[ "$build_profile" == driverkit-edup ]]; then
    "${guest[@]}" /usr/bin/test -r "$guest_compile/proton-vr-setup/bin/linux64/vrclient.so" ||
        die "DriverKit build did not produce the Proton VR shim"
fi
printf 'Monado compilation and staging completed. No runtime or host files deployed.\n'
