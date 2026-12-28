#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
for script in "$root/install.sh" "$root/scripts/launch-elite.sh"; do
    bash -n "$script"
done
base=$("$root/install.sh" --profile base --dry-run --jobs 4)
grep -Fq 'f00d9558bf51ad70ca84664b0b48434ace83becf' <<<"$base"
grep -Fq 'Build jobs: 4' <<<"$base"
grep -Fq 'No changes made.' <<<"$base"
experimental=$("$root/install.sh" --profile experimental --dry-run)
grep -Fq 'PLANNED, not yet buildable' <<<"$experimental"
for args in 'base' '../bad'; do
    if "$root/install.sh" --profile "$args" >/dev/null 2>&1; then
        echo "Unexpected success without --dry-run: $args" >&2; exit 1
    fi
done
if "$root/install.sh" --dry-run --jobs 0 >/dev/null 2>&1; then
    echo 'Invalid jobs accepted' >&2; exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/runtime/share/openxr/1" "$tmp/xrizer"
touch "$tmp/runtime/share/openxr/1/openxr_monado.json"
options=$("$root/scripts/launch-elite.sh" --print-steam-options --prefix "$tmp/runtime" --xrizer-dir "$tmp/xrizer")
grep -Fq "VR_OVERRIDE=$tmp/xrizer" <<<"$options"
grep -Fq "XR_RUNTIME_JSON=$tmp/runtime/share/openxr/1/openxr_monado.json" <<<"$options"
grep -Fq '%command% /vr /autorun /autoquit' <<<"$options"
if "$root/scripts/launch-elite.sh" --print-steam-options --prefix "$tmp/runtime" --xrizer-dir "$tmp/missing" >/dev/null 2>&1; then
    echo 'Missing xrizer directory accepted' >&2; exit 1
fi
echo 'CLI smoke checks passed (no VR hardware required).'
