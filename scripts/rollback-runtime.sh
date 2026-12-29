#!/usr/bin/env bash
# Exchange two existing upstream-xrizer runtimes; never downgrade SteamOS or rebuild.
set -euo pipefail
umask 077
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

exchange_dirs() {
    /usr/bin/mv -T --exchange --no-copy -- "$1" "$2"
}

# Run the validation after exchange: the runtime has an absolute RPATH and
# cannot be correctly checked while located at its backup path.
swap_and_validate() (
    local active=$1 backup=$2 uid=$3 gid=$4 old_inode new_inode complete=0
    old_inode=$(stat -c '%d:%i' -- "$active")
    new_inode=$(stat -c '%d:%i' -- "$backup")
    [[ "$old_inode" != "$new_inode" ]] || die "active and backup are the same directory"
    cleanup_swap() {
        local status=$? current
        trap - EXIT INT TERM
        if (( ! complete )); then
            current=$(stat -c '%d:%i' -- "$active" 2>/dev/null || true)
            if [[ "$current" == "$new_inode" ]]; then
                echo "Validation did not complete; restoring original runtime." >&2
                if ! exchange_dirs "$active" "$backup"; then
                    echo "ERROR: restoration failed; inspect both directories before launching." >&2
                    status=1
                fi
            elif [[ "$current" != "$old_inode" ]]; then
                echo "ERROR: unexpected active runtime state; inspect both directories." >&2
                status=1
            fi
        fi
        exit "$status"
    }
    trap cleanup_swap EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    exchange_dirs "$active" "$backup" || die "atomic exchange failed"
    [[ "$(stat -c '%d:%i' -- "$active")" == "$new_inode" ]] || die "exchange verification failed"
    validate_active "$active" "$uid" "$gid" || die "activated runtime failed linkage validation"
    complete=1
    trap - EXIT INT TERM
)

validate_active() {
    local prefix=$1 uid=$2 gid=$3
    verify_linkage "$prefix/bin/monado-service" "$prefix" "$uid" "$gid"
    verify_linkage "$prefix/lib/libopenxr_monado.so" "$prefix" "$uid" "$gid"
    verify_linkage "$prefix/xrizer/bin/linux64/vrclient.so" "$prefix" "$uid" "$gid"
}

validate_candidate() {
    local tree=$1 active=$2 build=$3 bad pkg actual recorded rpath manifest
    verify_tree "$tree"
    bad=$(find -P "$tree" \( ! -user root -o ! -group root -o \( ! -type l -a -perm /6022 \) \) -print -quit)
    [[ -z "$bad" ]] || die "unsafe runtime ownership or mode: $bad"
    [[ -f "$tree/deployment.txt" && ! -L "$tree/deployment.txt" ]] ||
        die "missing runtime deployment metadata: $tree"
    [[ "$(grep '^steamos_build=' "$tree/deployment.txt")" == "steamos_build=$build" ]] ||
        die "runtime was built for a different SteamOS build: $tree"
    [[ -f "$tree/build-packages.txt" && ! -L "$tree/build-packages.txt" ]] ||
        die "missing recorded build packages: $tree"
    for pkg in glibc gcc-libs; do
        actual=$(pacman -Q "$pkg")
        recorded=$(grep -E "^$pkg " "$tree/build-packages.txt")
        [[ "$actual" == "$recorded" ]] || die "host $pkg differs from runtime build: $tree"
    done
    [[ -f "$tree/bin/monado-service" && ! -L "$tree/bin/monado-service" && -x "$tree/bin/monado-service" ]] ||
        die "missing executable service: $tree"
    [[ "$(getcap -r "$tree")" == "$tree/bin/monado-service cap_sys_nice=ep" ]] ||
        die "unexpected or missing file capabilities: $tree"
    rpath=$(readelf -d "$tree/bin/monado-service" | grep -F '(RPATH)')
    [[ "$rpath" == *"[$active/lib]"* ]] || die "unexpected service RPATH: $tree"
    manifest="$tree/share/openxr/1/openxr_monado.json"
    [[ -f "$manifest" && ! -L "$manifest" && -f "$tree/lib/libopenxr_monado.so" &&
        -f "$tree/xrizer/bin/linux64/vrclient.so" && -f "$tree/xrizer/openvrpaths.vrpath" ]] ||
        die "incomplete runtime: $tree"
    [[ "$(sed -n 's/^[[:space:]]*"library_path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$manifest")" == ../../../lib/libopenxr_monado.so ]] ||
        die "unexpected runtime manifest: $tree"
    grep -Fq "$active/xrizer" "$tree/xrizer/openvrpaths.vrpath" || die "unexpected xrizer configuration: $tree"
}

vr_stopped() {
    ! pgrep -x monado-service >/dev/null &&
        ! pgrep -f '[E]liteDangerous64\.exe' >/dev/null &&
        ! pgrep -x vrserver >/dev/null
}

main() {
    local script_dir
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    if (( EUID != 0 )); then
        (( $# == 0 )) || die "unexpected rollback arguments"
        local rundir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
        [[ -d "$rundir" && -O "$rundir" && -w "$rundir" ]] || die "invalid user runtime directory"
        exec 9>"$rundir/steamos-native-vr.lock"
        flock -n 9 || die "VR launcher is running"
        vr_stopped || die "stop Elite, Monado and SteamVR before rolling back"
        # Keep the normal user's launcher lock held until sudo returns.
        sudo /usr/bin/bash "$script_dir/rollback-runtime.sh" --privileged "$(id -u)" "$(id -g)"
        return
    fi
    [[ $# == 3 && "$1" == --privileged && "$2" =~ ^[1-9][0-9]*$ && "$3" =~ ^[1-9][0-9]*$ &&
        "$2" == "${SUDO_UID:-}" && "$3" == "${SUDO_GID:-}" ]] || die "invoke as a normal user through install.sh --rollback"
    local uid=$2 gid=$3
    source "$script_dir/deploy-runtime-root.sh"
    source "$script_dir/prepare-build-root.sh"
    source /etc/os-release
    [[ "${ID:-}" == steamos && "${BUILD_ID:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || die "rollback requires a recognized SteamOS build"
    local runtime=/home/steamos-native-vr/runtime active=/home/steamos-native-vr/runtime/upstream-xrizer backup=/home/steamos-native-vr/runtime/upstream-xrizer.known-good
    local dir tool
    for tool in mv stat flock pgrep readelf getcap pacman setpriv ldd findmnt; do
        command -v "$tool" >/dev/null || die "missing host command: $tool"
    done
    for dir in / /home /home/steamos-native-vr "$runtime" "$active" "$backup"; do
        check_dir "$dir"
    done
    local mount_options
    mount_options=$(findmnt -n -o OPTIONS -T "$runtime")
    case ",$mount_options," in
        *,nosuid,*|*,noexec,*|*,ro,*) die "runtime filesystem cannot support executable file capabilities: $mount_options" ;;
    esac
    [[ "$(stat -c %d -- "$active")" == "$(stat -c %d -- "$backup")" ]] || die "runtime directories are not on the same filesystem"
    local mv_help
    mv_help=$(mv --help)
    [[ "$mv_help" == *--exchange* && "$mv_help" == *--no-copy* ]] ||
        die "host mv does not support safe atomic exchange"
    exec 8>"$runtime/.rollback.lock"
    flock -n 8 || die "another rollback is running"
    vr_stopped || die "stop Elite, Monado and SteamVR before rolling back"
    validate_candidate "$active" "$active" "$BUILD_ID"
    validate_candidate "$backup" "$active" "$BUILD_ID"
    vr_stopped || die "a VR process started while validating"
    printf 'Swapping %s and %s atomically.\n' "$active" "$backup"
    swap_and_validate "$active" "$backup" "$uid" "$gid"
    echo "Rollback verified. The previous active runtime is now the backup."
    echo "No files deleted; launch Elite to verify gameplay."
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
