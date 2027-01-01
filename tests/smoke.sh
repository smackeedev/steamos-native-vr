#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
for script in "$root/install.sh" "$root/scripts/launch-elite.sh"; do
    bash -n "$script"
done
upstream=$("$root/install.sh" --profile upstream-xrizer --dry-run --jobs 4)
grep -Fq "Profile: upstream-xrizer" <<<"$upstream"
grep -Fxq "Target: /home/steamos-native-vr/runtime/upstream-xrizer" <<<"$upstream"
grep -Fxq 'Build workspace: build/upstream-xrizer' <<<"$upstream"
grep -Fxq 'Build roots: /home/steamos-native-vr/build-roots/upstream-xrizer' <<<"$upstream"
grep -Fxq 'Log namespace: steamos-native-vr/upstream-xrizer' <<<"$upstream"
grep -Fq 'f00d9558bf51ad70ca84664b0b48434ace83becf' <<<"$upstream"
grep -Fq 'Build jobs: 4' <<<"$upstream"
grep -Fq 'No changes made.' <<<"$upstream"
driverkit=$("$root/install.sh" --profile driverkit-edup --dry-run)
grep -Fq "Profile: driverkit-edup" <<<"$driverkit"
grep -Fxq "Target: /home/steamos-native-vr/runtime/driverkit-edup" <<<"$driverkit"
grep -Fxq "Build workspace: build/driverkit-edup" <<<"$driverkit"
grep -Fxq "Build roots: /home/steamos-native-vr/build-roots/driverkit-edup" <<<"$driverkit"
grep -Fxq 'Log namespace: steamos-native-vr/driverkit-edup' <<<"$driverkit"
grep -Fq 'DEVELOPMENT, fetch, prepare, build and deploy Monado' <<<"$driverkit"
grep -Fxq 'Release: v0.6' <<<"$driverkit"
grep -Fxq 'Build jobs: 6' <<<"$driverkit"
grep -Fxq 'Build jobs: 3' <<<"$("$root/install.sh" --profile driverkit-edup --dry-run --jobs 3)"
grep -Fq '8052f3ee74dfd5c44450e1ea7c8f036fe59c97a3' <<<"$driverkit"
profiles=$("$root/install.sh" --list-profiles)
grep -Fq upstream-xrizer <<<"$profiles"
grep -Fq driverkit-edup <<<"$profiles"
grep -Fq driverkit-steamvr <<<"$profiles"
steamvr=$("$root/install.sh" --profile driverkit-steamvr --dry-run)
grep -Fxq 'Game: stock OpenVR (no ED-UP, no xrizer)' <<<"$steamvr"
grep -Fxq 'No changes made.' <<<"$steamvr"
for action in --fetch --prepare --build-monado --build-xrizer --deploy --rollback --fetch-tools; do
    if "$root/install.sh" --profile driverkit-steamvr "$action" >/dev/null 2>&1; then exit 1; fi
done
for opt in --passthrough --fetch-edup-payload; do
    if "$root/scripts/launch-elite.sh" --profile driverkit-steamvr "$opt" >/dev/null 2>&1; then exit 1; fi
done
for opt in --prefix --mode --render-scale --xrizer-dir --proton-shim-dir --wayvr-appimage; do
    if "$root/scripts/launch-elite.sh" --profile driverkit-steamvr "$opt" 1 >/dev/null 2>&1; then exit 1; fi
done
for action in --build-xrizer --rollback; do
    if output=$("$root/install.sh" --profile driverkit-edup "$action" 2>&1); then
        echo "Development profile unexpectedly accepted $action" >&2; exit 1
    fi
    grep -Fq 'supports only --dry-run, --fetch, --fetch-tools, --prepare, --build-monado and --deploy' <<<"$output"
done
for args in 'upstream-xrizer' '../bad'; do
    if "$root/install.sh" --profile "$args" >/dev/null 2>&1; then
        echo "Unexpected success without --dry-run: $args" >&2; exit 1
    fi
done
if "$root/install.sh" --dry-run --jobs 0 >/dev/null 2>&1; then
    echo 'Invalid jobs accepted' >&2; exit 1
fi
options=$("$root/scripts/launch-elite.sh" --print-steam-options)
for profile in upstream-xrizer driverkit-edup driverkit-steamvr; do
    [[ "$options" == "$("$root/scripts/launch-elite.sh" --profile "$profile" --print-steam-options)" ]]
done
[[ "$options" == "bash $(printf '%q' "$root/scripts/steam-elite-wrapper.sh") %command%" ]]
if "$root/scripts/launch-elite.sh" --profile upstream-xrizer --passthrough >/dev/null 2>&1; then
    echo 'Upstream accepted DriverKit-only passthrough' >&2; exit 1
fi
if "$root/install.sh" --profile upstream-xrizer --fetch-tools >/dev/null 2>&1; then
    echo 'Upstream accepted DriverKit-only tool fetch' >&2; exit 1
fi
# The obsolete aliases are intentionally rejected, not silently redirected.
for obsolete in base experimental; do
    if "$root/install.sh" --profile "$obsolete" --dry-run >/dev/null 2>&1; then exit 1; fi
    if "$root/scripts/launch-elite.sh" --profile "$obsolete" --print-steam-options >/dev/null 2>&1; then exit 1; fi
done
if "$root/scripts/launch-elite.sh" --switch-edup --print-steam-options >/dev/null 2>&1; then exit 1; fi
echo 'CLI smoke checks passed (no VR hardware required).'
