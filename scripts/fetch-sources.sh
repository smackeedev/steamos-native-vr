#!/usr/bin/env bash
# Clone the exact reference commits without using Envision or requiring root.
set -euo pipefail

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

# Always verify existing checkouts; do not reset, overwrite or silently update.
verify_checkout() {
    local dest=$1 url=$2 revision=$3 actual_url actual_revision submodules
    [[ -d "$dest/.git" ]] || die "$dest is not an independent Git checkout"
    actual_url=$(git -C "$dest" remote get-url origin)
    actual_revision=$(git -C "$dest" rev-parse HEAD)
    [[ "$actual_url" == "$url" ]] || die "unexpected origin in $dest"
    [[ "$actual_revision" == "$revision" ]] || die "unexpected revision in $dest"
    [[ -z "$(git -C "$dest" status --porcelain --untracked-files=all)" ]] ||
        die "local changes in $dest; preserve or move that checkout before retrying"
    submodules=$(git -C "$dest" submodule status --recursive)
    if grep -Eq '^[-+U]' <<<"$submodules"; then
        die "missing or mismatched submodules in $dest"
    fi
}

fetch_checkout() (
    local dest=$1 url=$2 revision=$3 tag=${4:-} temp=''
    if [[ -e "$dest" || -L "$dest" ]]; then
        [[ ! -L "$dest" ]] || die "refusing symlink: $dest"
        verify_checkout "$dest" "$url" "$revision"
        printf 'Already verified: %s @ %s\n' "$dest" "$revision"
        return
    fi
    temp=$(mktemp -d "$(dirname -- "$dest")/.checkout.XXXXXXXX")
    trap 'rm -rf -- "$temp"' EXIT
    printf 'Fetching %s @ %s\n' "$url" "$revision"
    if [[ -n "$tag" ]]; then
        # Fetch a single release and verify its peeled commit before checkout.
        git check-ref-format "refs/tags/$tag" || die "invalid release tag"
        git init -q "$temp/source"
        git -C "$temp/source" remote add origin "$url"
        git -C "$temp/source" fetch --depth 1 --no-tags origin "refs/tags/$tag"
        [[ "$(git -C "$temp/source" rev-parse 'FETCH_HEAD^{commit}')" == "$revision" ]] ||
            die "release tag $tag no longer matches pinned revision $revision"
    else
        git clone --no-checkout -- "$url" "$temp/source"
        if ! git -C "$temp/source" cat-file -e "$revision^{commit}" 2>/dev/null; then
            git -C "$temp/source" fetch origin "$revision"
        fi
    fi
    git -C "$temp/source" checkout --detach "$revision"
    git -C "$temp/source" submodule update --init --recursive
    verify_checkout "$temp/source" "$url" "$revision"
    [[ ! -e "$dest" && ! -L "$dest" ]] || die "destination appeared during checkout: $dest"
    mv -T -- "$temp/source" "$dest"
    printf 'Verified: %s @ %s\n' "$dest" "$revision"
)

main() {
    ((EUID != 0)) || die "run source fetching as your normal user"
    command -v git >/dev/null || die "git is required"
    command -v flock >/dev/null || die "flock is required"
    local root work profile=${1:-upstream-xrizer}
    root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
    # shellcheck source=/dev/null
    source "$root/scripts/profile-selection.sh"
    profile_select "$root" "$profile" || die "unknown profile: $profile"
    work="$root/build/$WORKSPACE_SUBDIR/sources"
    mkdir -p -- "$work"
    exec 9>"$work/.fetch.lock"
    flock -n 9 || die "another source fetch is running"
    case "$PROFILE_IMPLEMENTATION" in
        upstream-xrizer)
            fetch_checkout "$work/monado" "$MONADO_URL" "$MONADO_REV"
            fetch_checkout "$work/xrizer" "$XRIZER_URL" "$XRIZER_REV"
            ;;
        driverkit-edup)
            fetch_checkout "$work/driverkit" "$MONADO_URL" "$MONADO_REV" "$DRIVERKIT_TAG"
            [[ -f "$work/driverkit/monado/CMakeLists.txt" ]] || die "bundled Monado source not found"
            ;;
        *) die "unsupported profile implementation" ;;
    esac
    printf 'Pinned sources ready in %s\n' "$work"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
