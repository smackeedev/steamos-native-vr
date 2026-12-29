#!/usr/bin/env bash
# Privileged stage: create a new build root, never install host packages.
# Invoked by install.sh in a private mount namespace.
set -euo pipefail
umask 022

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

check_dir() {
    local dir=$1 owner mode
    [[ -d "$dir" && ! -L "$dir" ]] || die "not a real directory: $dir"
    read -r owner mode < <(stat -c '%u %a' -- "$dir")
    [[ "$owner" == 0 ]] || die "directory is not root-owned: $dir"
    (( (8#$mode & 0022) == 0 )) || die "directory is writable by non-root users: $dir"
}

ensure_dir() {
    local dir=$1
    if [[ ! -e "$dir" && ! -L "$dir" ]]; then
        mkdir -m 0755 -- "$dir"
    fi
    check_dir "$dir"
}

# Parse only the supported SteamOS repo layout. We deliberately do not copy
# host DBPath, custom hook directories, arbitrary servers or signature overrides.
detect_repositories() {
    local config=$1 release=$2 repo
    local -a expected=("jupiter-$release" "holo-$release" "core-$release" "extra-$release" "multilib-$release")
    mapfile -t repos < <(awk '/^\[[a-zA-Z0-9._-]+\][[:space:]]*$/ {gsub(/[][]/, ""); sub(/[[:space:]]+$/, ""); if ($0 != "options") print}' "$config")
    [[ "${repos[*]}" == "${expected[*]}" ]] ||
        die "unsupported repository configuration; expected: ${expected[*]}; found: ${repos[*]}"
}

# Pacstrap needs an external writable keyring even when host /usr is read-only.
# The installed root gets its own separate keyring and configuration.
write_config() {
    local output=$1 keyring=${2:-} repo
    {
        printf '[options]\nArchitecture = auto\nSigLevel = Required DatabaseOptional\n'
        printf 'LocalFileSigLevel = Required\nParallelDownloads = 5\n'
        if [[ -n "$keyring" ]]; then printf 'GPGDir = %s\n' "$keyring"; fi
        for repo in "${repos[@]}"; do
            printf '\n[%s]\n' "$repo"
            printf 'Server = https://steamdeck-packages.steamos.cloud/archlinux-mirror/$repo/os/$arch\n'
        done
    } >"$output"
}

# Check ABI-critical packages after bootstrap. A mismatch is a blocker rather
# than an excuse to update the actual host or mix in rolling Arch packages.
verify_abi() {
    local rootfs=$1 pkg host guest
    for pkg in glibc gcc-libs; do
        host=$(pacman -Q "$pkg")
        guest=$(arch-chroot "$rootfs" pacman -Q "$pkg")
        printf 'Host: %s | Build root: %s\n' "$host" "$guest"
        [[ "$host" == "$guest" ]] ||
            die "$pkg differs from the host; stop and review Valve repository versions"
    done
}

# Only these fixed locations may be selected by the privileged stage.
# Never read a user-writable profile configuration for a root-owned path.
build_root_parent() {
    case "$1" in
        upstream-xrizer) printf '%s\n' /home/steamos-native-vr/build-roots ;;
        driverkit-edup) printf '%s\n' /home/steamos-native-vr/build-roots/driverkit-edup ;;
        *) die "unsupported build-root profile: $1" ;;
    esac
}

dependency_packages() {
    local profile=$1 release=$2
    case "$profile" in
        upstream-xrizer)
            printf '%s\n' ceres-solver eigen glslang hidapi libdrm libglvnd libjpeg-turbo \
                libx11 libxcb libxrandr mesa opencv qt6-base sdl2-compat shaderc \
                vulkan-headers vulkan-icd-loader wayland wayland-protocols \
                "jupiter-$release/pipewire-jack"
            ;;
        driverkit-edup)
            # DriverKit v0.6 Arch dependencies for native Monado, not its
            # optional Rust GUI, hand tracking or recoloring features.
            printf '%s\n' python pkgconf eigen vulkan-headers vulkan-icd-loader \
                glslang shaderc libusb systemd-libs libjpeg-turbo ceres-solver \
                suitesparse google-glog gflags jsoncpp libx11 libxcb libxrandr \
                wayland wayland-protocols libdrm zlib patchelf libcap libglvnd mesa
            ;;
        *) die "unsupported dependency profile: $profile" ;;
    esac
}

main() {
    local profile=${1:-upstream-xrizer}
    (( $# <= 1 )) || die "expected at most one profile"
    ((EUID == 0)) || die "invoke through ./install.sh --prepare"
    [[ "$(uname -m)" == x86_64 ]] || die "only x86_64 SteamOS is supported"
    # shellcheck source=/dev/null
    source /etc/os-release
    [[ "${ID:-}" == steamos ]] || die "this stage requires SteamOS"
    [[ "${VERSION_ID:-}" =~ ^([0-9]+\.[0-9]+)(\.[0-9]+)*$ ]] || die "unrecognized SteamOS version"
    local release=${BASH_REMATCH[1]}
    [[ "${BUILD_ID:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || die "invalid or missing SteamOS build ID"
    local tool
    for tool in pacstrap arch-chroot pacman pacman-key mount umount flock; do
        command -v "$tool" >/dev/null || die "missing host tool: $tool (do not install it to the host automatically)"
    done

    # Separate roots by SteamOS build ID and profile so an OS change cannot
    # silently reuse an older guest ABI. The marker is written only at the end.
    local -a repos
    detect_repositories /etc/pacman.conf "$release"
    local project=/home/steamos-native-vr
    local parent
    parent=$(build_root_parent "$profile")
    local build="$parent/$BUILD_ID"
    local rootfs="$build/rootfs"
    local bootstrap="$build/bootstrap"
    local keyring="$bootstrap/gnupg"
    local config="$bootstrap/pacman.conf"
    local marker="$build/ready"

    check_dir /
    check_dir /home
    ensure_dir "$project"
    ensure_dir "$project/build-roots"
    ensure_dir "$parent"
    exec 9>"$parent/.prepare.lock"
    flock -n 9 || die "another build-root preparation is running"

    # A failed preparation is retained for diagnosis; never auto-delete it.
    if [[ -e "$build" || -L "$build" ]]; then
        check_dir "$build"
        check_dir "$rootfs"
        [[ -f "$marker" && ! -L "$marker" ]] ||
            die "incomplete build root at $build; inspect or move it aside before retrying"
        [[ "$(cat "$marker")" == "$BUILD_ID" ]] || die "build root marker mismatch"
        mount --bind "$rootfs" "$rootfs"
        trap 'umount -- "$rootfs"' EXIT
        verify_abi "$rootfs"
        umount -- "$rootfs"
        trap - EXIT
        printf 'Build root already verified: %s\n' "$rootfs"
        return
    fi

    # SteamOS may have only a few hundred MiB available on /var. Keep
    # the multi-gigabyte build root and package cache on the home volume.
    local available_kib
    available_kib=$(df -Pk -- "$parent" | awk 'NR == 2 {print $4}')
    [[ "$available_kib" =~ ^[0-9]+$ ]] || die "unable to determine available build volume space"
    ((available_kib >= 10 * 1024 * 1024)) ||
        die "at least 10 GiB of free build-volume space is required at $parent"

    ensure_dir "$build"
    ensure_dir "$rootfs"
    ensure_dir "$bootstrap"
    mkdir -m 0700 -- "$keyring"
    write_config "$config" "$keyring"

    printf 'SteamOS build: %s (%s)\nBuild root: %s\nRepositories: %s\n' \
        "$BUILD_ID" "$VERSION_ID" "$rootfs" "${repos[*]}"
    # Populate keys in an isolated location, keeping all signature checks.
    pacman-key --gpgdir "$keyring" --init
    pacman-key --gpgdir "$keyring" --populate archlinux holo

    # Packages explicitly installed first in the working reference.
    pacstrap -G -C "$config" "$rootfs" base base-devel holo-keyring git cmake ninja

    # Use the same Valve repos inside the new build root (not generic Arch).
    write_config "$rootfs/etc/pacman.conf"
    mount --bind "$rootfs" "$rootfs"
    trap 'umount -- "$rootfs"' EXIT
    arch-chroot "$rootfs" pacman-key --init
    arch-chroot "$rootfs" pacman-key --populate archlinux holo

    local -a packages
    mapfile -t packages < <(dependency_packages "$profile" "$release")
    # Full upgrade only in the isolated guest, not on the SteamOS host.
    arch-chroot "$rootfs" pacman -Syu --needed --noconfirm "${packages[@]}"
    verify_abi "$rootfs"
    arch-chroot "$rootfs" pacman -Q >"$build/packages.txt"
    arch-chroot "$rootfs" pacman -Qqe >"$build/explicit-packages.txt"
    cat /etc/os-release >"$build/host-os-release"
    umount -- "$rootfs"
    trap - EXIT
    printf '%s\n' "$BUILD_ID" >"$marker"
    printf 'Build root ready: %s\nPackage versions recorded in %s/packages.txt\n' "$rootfs" "$build"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
