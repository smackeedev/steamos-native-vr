#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/rollback-base.sh"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/base" "$tmp/base.known-good"
printf 'original\n' > "$tmp/base/identity"
printf 'backup\n' > "$tmp/base.known-good/identity"
# Mock exchange on hosts whose mv lacks --exchange. Real atomic exchange was
# separately tested on the reference Steam Machine.
exchange_dirs() {
    mv -T -- "$1" "$tmp/swap" &&
        mv -T -- "$2" "$1" &&
        mv -T -- "$tmp/swap" "$2"
}
validate_active() {
    [[ ! -e "$tmp/fail" ]]
}
swap_and_validate "$tmp/base" "$tmp/base.known-good" 1000 1000
[[ "$(cat "$tmp/base/identity")" == backup ]]
[[ "$(cat "$tmp/base.known-good/identity")" == original ]]
touch "$tmp/fail"
if swap_and_validate "$tmp/base" "$tmp/base.known-good" 1000 1000; then
    echo "Unexpected successful validation" >&2; exit 1
fi
[[ "$(cat "$tmp/base/identity")" == backup ]]
[[ "$(cat "$tmp/base.known-good/identity")" == original ]]
if bash "$root/install.sh" --profile driverkit-edup --rollback >/dev/null 2>&1; then
    echo 'Planned DriverKit rollback accepted' >&2; exit 1
fi
echo "Rollback transaction mock tests passed (no sudo)."
