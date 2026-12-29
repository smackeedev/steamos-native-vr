#!/usr/bin/env bash
# Copy explicitly authorized local build artifacts to a protected runtime.
# Never execute an artifact with root credentials or grant capabilities in
# a user-writable tree. Do not update host packages or alter global settings.
set -euo pipefail
umask 022
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

# Reject unusual file types and escaping/dangling symlinks.
verify_tree() {
    local tree=$1 link target resolved bad
    [[ -d "$tree" && ! -L "$tree" ]] || die "invalid artifact tree: $tree"
    bad=$(find -P "$tree" ! \( -type d -o -type f -o -type l \) -print -quit)
    [[ -z "$bad" ]] || die "unsupported artifact type: $bad"
    while IFS= read -r -d '' link; do
        target=$(readlink -- "$link")
        [[ "$target" != /* ]] || die "absolute symlink: $link"
        resolved=$(realpath -e -- "$link") || die "dangling symlink: $link"
        [[ "$resolved" == "$tree/"* ]] || die "symlink escapes runtime tree: $link"
    done < <(find -P "$tree" -type l -print0)
}

# Copy without inheriting ownership, modes, ACLs or capabilities. GNU cp
# with --no-preserve=mode creates regular files as 0644 even if the source
# was executable; restore only the intended execute bits, never set-ID bits.
copy_runtime_tree() {
    local source=$1 dest=$2 original relative installed resolved
    verify_tree "$source"
    cp -a --no-preserve=ownership,mode,xattr,context -- "$source/." "$dest/"
    verify_tree "$dest"
    while IFS= read -r -d '' original; do
        relative=${original#"$source/"}
        installed="$dest/$relative"
        [[ -f "$installed" && ! -L "$installed" ]] ||
            die "expected copied executable: $installed"
        resolved=$(realpath -e -- "$installed") || die "cannot resolve copied executable: $installed"
        [[ "$resolved" == "$installed" ]] || die "copied executable traverses a symlink: $installed"
        chmod 0755 -- "$installed"
    done < <(find -P "$source" -type f -perm /111 -print0)
}

protect_tree() {
    local tree=$1 bad
    chown -hR root:root -- "$tree"
    # Keep executable bits only for files that were executable already;
    # eliminate special bits, group/other writes, and restricted read modes.
    find -P "$tree" -type d -exec chmod 0755 -- {} +
    find -P "$tree" -type f -perm /111 -exec chmod 0755 -- {} +
    find -P "$tree" -type f ! -perm /111 -exec chmod 0644 -- {} +
    bad=$(find -P "$tree" \( ! -user root -o ! -group root -o \( ! -type l -a -perm /6022 \) \) -print -quit)
    [[ -z "$bad" ]] || die "unsafe artifact ownership or mode: $bad"
}

verify_linkage() {
    local artifact=$1 prefix=$2 uid=$3 gid=$4 output path resolved
    printf 'Checking host linkage: %s\n' "$artifact"
    # ldd may invoke the ELF interpreter, so run it with the invoking
    # user's credentials and no inherited environment or privileges.
    output=$(setpriv --reuid "$uid" --regid "$gid" --clear-groups --no-new-privs \
        /usr/bin/env -i PATH=/usr/bin:/bin LC_ALL=C /usr/bin/ldd -r "$artifact" 2>&1) ||
        { printf '%s\n' "$output" >&2; die "ldd failed: $artifact"; }
    printf '%s\n' "$output"
    if grep -Eqi 'not found|undefined symbol|version .* not found|cannot open shared object' <<<"$output"; then
        die "unresolved host dependency: $artifact"
    fi
    while IFS= read -r path; do
        resolved=$(realpath -e -- "$path") || die "cannot resolve library: $path"
        # Reuse the stock host runtime libraries; never load a dependency
        # from the source checkout, chroot, or another user-writable tree.
        [[ "$resolved" == "$prefix/"* || "$resolved" == /usr/lib/* ]] ||
            die "dependency outside trusted library paths: $resolved"
    done < <(awk '$2 == "=>" && $3 ~ /^\// {print $3} $1 ~ /^\// {print $1}' <<<"$output")
}

# Fixed allowlist: runtime location and bridge policy cannot be supplied
# as arbitrary paths or read from a user-writable profile file by root.
deployment_profile_select() {
    case "$1" in
        upstream-xrizer) runtime_name=upstream-xrizer; include_xrizer=1 ;;
        driverkit-edup) runtime_name=driverkit-edup; include_xrizer=0 ;;
        *) return 1 ;;
    esac
}

copy_profile_artifacts() {
    local monado=$1 xrizer=$2 candidate=$3 include_xrizer=$4
    copy_runtime_tree "$monado" "$candidate"
    [[ ! -e "$candidate/xrizer" && ! -L "$candidate/xrizer" ]] || die "unexpected xrizer path in Monado stage"
    case "$include_xrizer" in
        1)
            mkdir -- "$candidate/xrizer"
            copy_runtime_tree "$xrizer" "$candidate/xrizer"
            ;;
        0)
            # The fork staged private unit files despite service activation
            # being disabled. Do not install them even under our prefix.
            if [[ -d "$candidate/lib/systemd" && ! -L "$candidate/lib/systemd" ]]; then
                rm -rf -- "$candidate/lib/systemd"
            fi
            ;;
        *) die "invalid bridge selection" ;;
    esac
}

main() {
    (( EUID == 0 )) || die "invoke through install.sh --deploy"
    (( $# == 6 || $# == 7 )) || die "invalid deployment arguments"
    local work=$1 build_id=$2 uid=$3 gid=$4 monado_rev=$5 xrizer_rev=$6 profile=${7:-upstream-xrizer}
    local runtime_name include_xrizer
    deployment_profile_select "$profile" || die "unsupported deployment profile"
    [[ "$uid" =~ ^[1-9][0-9]*$ && "$gid" =~ ^[1-9][0-9]*$ ]] || die "invalid build identity"
    [[ "$uid" == "${SUDO_UID:-}" && "$gid" == "${SUDO_GID:-}" ]] || die "wrong invoking user"
    [[ "$build_id" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || die "invalid SteamOS build ID"
    [[ "$monado_rev" =~ ^[a-f0-9]{40}$ ]] || die "invalid Monado source revision"
    if (( include_xrizer )); then
        [[ "$xrizer_rev" =~ ^[a-f0-9]{40}$ ]] || die "invalid xrizer source revision"
    else
        [[ "$xrizer_rev" == none ]] || die "DriverKit must not deploy xrizer"
    fi
    [[ "$work" == /* && -d "$work" && ! -L "$work" && "$(stat -c %u -- "$work")" == "$uid" ]] ||
        die "workspace must belong to invoking user"
    source /etc/os-release
    [[ "${ID:-}" == steamos && "${BUILD_ID:-}" == "$build_id" ]] || die "host build changed; rebuild first"
    local script_dir
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    source "$script_dir/prepare-build-root.sh"
    local project=/home/steamos-native-vr
    local parent
    parent=$(build_root_parent "$profile")
    local build="$parent/$build_id"
    local rootfs="$build/rootfs"
    local runtime="$project/runtime"
    local prefix="$runtime/$runtime_name"
    local monado="$work/by-os/$build_id/monado/stage$prefix"
    local xrizer="$work/by-os/$build_id/xrizer/stage"
    local dir tool mount_options pkg host guest source_lib name
    for tool in findmnt readelf ldd setpriv setcap getcap; do
        command -v "$tool" >/dev/null || die "missing host tool: $tool"
    done
    for dir in / /home "$project" "$project/build-roots" "$parent" "$build" "$rootfs" "$rootfs/usr" "$rootfs/usr/lib"; do
        check_dir "$dir"
    done
    [[ -f "$build/ready" && ! -L "$build/ready" && "$(cat "$build/ready")" == "$build_id" ]] ||
        die "build root not ready"
    exec 9>"$parent/.prepare.lock"
    flock -n 9 || die "build root is busy"
    for pkg in glibc gcc-libs; do
        host=$(pacman -Q "$pkg")
        guest=$(grep -E "^$pkg " "$build/packages.txt")
        [[ "$host" == "$guest" ]] || die "$pkg differs from recorded build root"
    done
    ensure_dir "$runtime"
    mount_options=$(findmnt -n -o OPTIONS -T "$runtime")
    case ",$mount_options," in
        *,nosuid,*|*,noexec,*|*,ro,*) die "runtime filesystem cannot support executable file capabilities: $mount_options" ;;
    esac
    [[ ! -e "$prefix" && ! -L "$prefix" ]] || die "refusing to overwrite existing runtime: $prefix"

    verify_tree "$monado"
    [[ -f "$monado/bin/monado-service" && ! -L "$monado/bin/monado-service" && -x "$monado/bin/monado-service" ]] ||
        die "missing regular monado-service executable"
    if (( include_xrizer )); then
        verify_tree "$xrizer"
        [[ -f "$xrizer/bin/linux64/vrclient.so" && ! -L "$xrizer/bin/linux64/vrclient.so" ]] || die "missing staged vrclient.so"
    fi
    # Assemble a protected candidate first; on failure retain it for diagnosis.
    # If it has already moved to the final path, remove the capability and move it back.
    local candidate moved=0 complete=0
    candidate=$(mktemp -d "$runtime/.$runtime_name.pending.XXXXXXXX")
    cleanup() {
        local status=$?
        trap - EXIT INT TERM
        if (( ! complete )); then
            if (( moved )); then
                setcap -r "$prefix/bin/monado-service" 2>/dev/null || true
                mv -T -- "$prefix" "$candidate" || true
            fi
            printf 'Deployment not completed. Candidate retained for diagnosis: %s\n' "$candidate" >&2
        fi
        exit "$status"
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    # Copy objects, never preserve source ownership or extended attributes.
    # The new directory is root-owned and initially accessible only to root.
    copy_profile_artifacts "$monado" "$xrizer" "$candidate" "$include_xrizer"
    [[ -d "$candidate/lib" && ! -L "$candidate/lib" ]] || die "missing runtime library directory"

    # The supplemental SONAMEs observed on the working manual install.
    # Resolve each inside the matching guest; do not copy glibc, Mesa,
    # Vulkan loader or other host system libraries.
    local -a supplemental=(
        libceres.so.4 libglog.so.2 libgflags.so.2.2 libcholmod.so.5
        libspqr.so.4 libamd.so.3 libcolamd.so.3 libcamd.so.3
        libccolamd.so.3 libsuitesparseconfig.so.7
    )
    for name in "${supplemental[@]}"; do
        source_lib=$(realpath -e -- "$rootfs/usr/lib/$name") || die "missing supplemental library: $name"
        [[ "$source_lib" == "$rootfs/usr/lib/"* && -f "$source_lib" ]] ||
            die "guest library escapes its trusted directory: $name"
        [[ ! -e "$candidate/lib/$name" && ! -L "$candidate/lib/$name" ]] ||
            die "supplemental library would overwrite staged data: $name"
        install -m 0644 -- "$source_lib" "$candidate/lib/$name"
    done
    verify_tree "$candidate"
    protect_tree "$candidate"
    [[ -z "$(getcap -r "$candidate")" ]] || die "unexpected capabilities in staged files"

    # The reference uses an absolute DT_RPATH pointing to the eventual
    # root-owned prefix. Verify this before placing the runtime there.
    local rpath
    rpath=$(readelf -d "$candidate/bin/monado-service" | grep -F '(RPATH)')
    [[ "$rpath" == *"[$prefix/lib]"* ]] || die "unexpected service RPATH: $rpath"
    printf 'Verified service RPATH: %s\n' "$rpath"

    # Linkage must be checked at the final absolute RPATH, not the staging path.
    mv -T -- "$candidate" "$prefix"
    moved=1
    verify_tree "$prefix"
    check_dir "$prefix"
    check_dir "$prefix/lib"
    check_dir "$prefix/bin"
    [[ -x "$prefix/bin/monado-service" ]] || die "installed service is not executable"
    setpriv --reuid "$uid" --regid "$gid" --clear-groups --no-new-privs /usr/bin/test -x "$prefix/bin/monado-service" ||
        die "installed service is not executable by the invoking user"

    local manifest="$prefix/share/openxr/1/openxr_monado.json"
    local library_path
    [[ -f "$manifest" && ! -L "$manifest" ]] || die "missing runtime manifest"
    library_path=$(sed -n 's/^[[:space:]]*"library_path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$manifest")
    [[ "$library_path" == ../../../lib/libopenxr_monado.so ]] || die "unexpected OpenXR runtime library path: $library_path"
    [[ -f "$prefix/lib/libopenxr_monado.so" ]] || die "missing OpenXR runtime library"
    verify_linkage "$prefix/bin/monado-service" "$prefix" "$uid" "$gid"
    verify_linkage "$prefix/lib/libopenxr_monado.so" "$prefix" "$uid" "$gid"
    if (( include_xrizer )); then
        grep -Fq "$prefix/xrizer" "$prefix/xrizer/openvrpaths.vrpath" || die "incorrect staged xrizer configuration"
        verify_linkage "$prefix/xrizer/bin/linux64/vrclient.so" "$prefix" "$uid" "$gid"
    else
        [[ ! -e "$prefix/xrizer" && ! -L "$prefix/xrizer" ]] || die "unexpected xrizer in DriverKit runtime"
    fi

    # Record provenance before granting the only capability required by
    # the native compositor. The installed runtime is never user-writable.
    printf 'steamos_build=%s\nmonado_revision=%s\nxrizer_revision=%s\n' \
        "$build_id" "$monado_rev" "$xrizer_rev" >"$prefix/deployment.txt"
    install -m 0644 -- "$build/packages.txt" "$prefix/build-packages.txt"
    setcap cap_sys_nice=ep "$prefix/bin/monado-service"
    getcap "$prefix/bin/monado-service" | grep -Fxq "$prefix/bin/monado-service cap_sys_nice=ep" ||
        die "file capability verification failed"
    complete=1
    trap - EXIT INT TERM
    printf 'Standalone %s runtime deployed: %s\n' "$profile" "$prefix"
    getcap "$prefix/bin/monado-service"
    printf 'Host linkage and file capability verified. Hardware launch test still required.\n'
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
