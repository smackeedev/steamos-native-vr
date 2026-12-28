#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# Source functions without running privileged or network operations.
source "$root/scripts/fetch-sources.sh"
git init -q "$tmp/upstream"
git -C "$tmp/upstream" -c user.name=Test -c user.email=test@example.invalid commit -q --allow-empty -m initial
rev=$(git -C "$tmp/upstream" rev-parse HEAD)
git -C "$tmp/upstream" -c user.name=Test -c user.email=test@example.invalid commit -q --allow-empty -m newer
fetch_checkout "$tmp/checkout" "$tmp/upstream" "$rev"
[[ "$(git -C "$tmp/checkout" rev-parse HEAD)" == "$rev" ]]
fetch_checkout "$tmp/checkout" "$tmp/upstream" "$rev"
touch "$tmp/checkout/local-change"
if (fetch_checkout "$tmp/checkout" "$tmp/upstream" "$rev") >/dev/null 2>&1; then
    echo "Dirty source checkout accepted" >&2; exit 1
fi

source "$root/scripts/prepare-build-root.sh"
cat >"$tmp/host.conf" <<'CONF'
[options]
DBPath = /usr/lib/holo/pacmandb/
SigLevel = Optional TrustAll
[jupiter-3.9]
Include = /etc/pacman.d/mirrorlist
[holo-3.9]
[core-3.9]
[extra-3.9]
[multilib-3.9]
CONF
detect_repositories "$tmp/host.conf" 3.9
write_config "$tmp/build.conf" "$tmp/keyring"
grep -Fxq 'SigLevel = Required DatabaseOptional' "$tmp/build.conf"
grep -Fxq "GPGDir = $tmp/keyring" "$tmp/build.conf"
grep -Fxq 'Server = https://steamdeck-packages.steamos.cloud/archlinux-mirror/$repo/os/$arch' "$tmp/build.conf"
if grep -Eq 'DBPath|TrustAll|Include' "$tmp/build.conf"; then
    echo "Host configuration unexpectedly copied" >&2; exit 1
fi
write_config "$tmp/guest.conf"
if grep -q 'GPGDir' "$tmp/guest.conf"; then
    echo "External keyring unexpectedly configured inside guest" >&2; exit 1
fi
printf '\n[custom]\n' >> "$tmp/host.conf"
if (detect_repositories "$tmp/host.conf" 3.9) >/dev/null 2>&1; then
    echo "Unexpected host repo accepted" >&2; exit 1
fi

if "$root/install.sh" --profile driverkit-edup --fetch >/dev/null 2>&1; then
    echo "Experimental fetch unexpectedly accepted" >&2; exit 1
fi
if "$root/install.sh" --dry-run --prepare >/dev/null 2>&1; then
    echo "Conflicting actions unexpectedly accepted" >&2; exit 1
fi
printf 'Preparation helper tests passed (no sudo or network).\n'
