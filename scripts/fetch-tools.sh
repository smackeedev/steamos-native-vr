#!/usr/bin/env bash
# Download the exact reference-tested user-space tools. Nothing here runs
# the downloaded executables, modifies Elite, or installs host packages.
set -euo pipefail

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

check_hash() {
    local path=$1 expected=$2 actual
    [[ -f "$path" && ! -L "$path" ]] || return 1
    actual=$(sha256sum -- "$path") || return 1
    [[ "${actual%% *}" == "$expected" ]]
}

# Download to a temporary location and verify the pinned hash before publishing.
download_verified() (
    local url=$1 expected=$2 dest=$3 pending
    if [[ -e "$dest" || -L "$dest" ]]; then
        check_hash "$dest" "$expected" || die "existing file has unexpected checksum: $dest (move it aside and retry)"
        printf 'Already verified: %s\n' "$dest"
        exit 0
    fi
    # Download into the same filesystem and publish only after verification.
    pending=$(mktemp "${dest}.pending.XXXXXXXX")
    trap 'rm -f -- "$pending"' EXIT
    curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' --output "$pending" "$url" || die "download failed: $url"
    check_hash "$pending" "$expected" || die "download checksum mismatch: $url"
    mv -T -- "$pending" "$dest"
    printf 'Downloaded and verified: %s\n' "$dest"
)

# An incomplete extraction must never be treated as an installed launcher.
# Validate archive paths and file types before extracting into a pending directory.
extract_edup() (
    local archive=$1 dest=$2 pending
    # The archive is checked before extraction. Keep the complete bundle;
    # the shell wrapper needs the Python helper and Windows launcher beside it.
    if [[ -e "$dest" || -L "$dest" ]]; then
        [[ -d "$dest" && ! -L "$dest" && -x "$dest/ed-up-launcher.sh" &&
           -f "$dest/ed-up-launcher.exe" && -f "$dest/ed-up-launcher-linux.py" ]] ||
            die "incomplete ED-UP tool directory: $dest (move it aside and retry)"
        printf 'ED-UP launcher already extracted: %s\n' "$dest"
        exit 0
    fi
    pending=$(mktemp -d "${dest}.pending.XXXXXXXX")
    trap 'rm -rf -- "$pending"' EXIT
    # Accept either the release's top-level folder or a flat ZIP. Reject
    # traversal, absolute paths, and symlinks before extracting any entries.
    python3 - "$archive" "$pending" <<'PY' || die "ED-UP ZIP extraction failed"
from pathlib import Path, PurePosixPath
import stat
import sys
import zipfile

archive, folder = map(Path, sys.argv[1:])
with zipfile.ZipFile(archive) as z:
    for entry in z.infolist():
        name = PurePosixPath(entry.filename)
        if name.is_absolute() or ".." in name.parts or "\\" in entry.filename:
            raise SystemExit("Unsafe ZIP path: " + entry.filename)
        if stat.S_ISLNK(entry.external_attr >> 16):
            raise SystemExit("Unexpected ZIP symlink: " + entry.filename)
    z.extractall(folder)
    for entry in z.infolist():
        if not entry.is_dir() and entry.external_attr >> 16 & 0o111:
            (folder / entry.filename).chmod(0o755)
PY
    local -a launchers=()
    mapfile -d '' -t launchers < <(find "$pending" -type f -name ed-up-launcher.sh -print0)
    ((${#launchers[@]} == 1)) || die "expected exactly one ED-UP launcher in ZIP"
    local extracted
    extracted=$(dirname -- "${launchers[0]}")
    [[ -f "$extracted/ed-up-launcher.exe" && -f "$extracted/ed-up-launcher-linux.py" ]] ||
        die "ED-UP launcher ZIP is missing required files"
    chmod 0755 -- "$extracted/ed-up-launcher.sh"
    mv -T -- "$extracted" "$dest"
    printf 'ED-UP launcher extracted: %s\n' "$dest"
)

main() {
    (( EUID != 0 )) || die "run as your normal user"
    local root
    root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
    source "$root/scripts/profile-selection.sh"
    profile_select "$root" driverkit-edup
    for tool in curl sha256sum python3 flock; do
        command -v "$tool" >/dev/null || die "required command unavailable: $tool"
    done
    local tools_dir="$root/build/$WORKSPACE_SUBDIR/tools"
    mkdir -p -- "$tools_dir"
    exec 9>"$tools_dir/.fetch.lock"
    flock -n 9 || die "tool download already in progress"
    local bundle="ed-up-launcher-linux-$EDUP_LAUNCHER_VERSION"
    download_verified \
        "https://github.com/characterecho-sean/ed-unofficial-patch/releases/download/v$EDUP_LAUNCHER_VERSION/$bundle.zip" \
        "$EDUP_LAUNCHER_SHA256" "$tools_dir/$bundle.zip"
    extract_edup "$tools_dir/$bundle.zip" "$tools_dir/$bundle"
    download_verified \
        "https://github.com/wayvr-org/wayvr/releases/download/v26.12.0/$WAYVR_FILENAME" \
        "$WAYVR_SHA256" "$tools_dir/$WAYVR_FILENAME"
    chmod 0755 -- "$tools_dir/$WAYVR_FILENAME"
    printf 'Tools ready at %s\nNo ED-UP patch installed or updated.\n' "$tools_dir"
    printf 'For the first installation, run launch-elite.sh --profile driverkit-edup --switch-edup --fetch-edup-payload --prepare-only\n'
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
