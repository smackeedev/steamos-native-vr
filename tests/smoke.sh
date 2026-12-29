#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
for script in "$root/install.sh" "$root/scripts/launch-elite.sh"; do
    bash -n "$script"
done
base=$("$root/install.sh" --profile upstream-xrizer --dry-run --jobs 4)
[[ "$base" == "$("$root/install.sh" --profile base --dry-run --jobs 4)" ]]
grep -Fq "Profile: upstream-xrizer" <<<"$base"
grep -Fxq "Target: /home/steamos-native-vr/runtime/base" <<<"$base"
grep -Fq 'f00d9558bf51ad70ca84664b0b48434ace83becf' <<<"$base"
grep -Fq 'Build jobs: 4' <<<"$base"
grep -Fq 'No changes made.' <<<"$base"
experimental=$("$root/install.sh" --profile driverkit-edup --dry-run)
[[ "$experimental" == "$("$root/install.sh" --profile experimental --dry-run)" ]]
grep -Fq "Profile: driverkit-edup" <<<"$experimental"
grep -Fxq "Target: /home/steamos-native-vr/runtime/driverkit-edup" <<<"$experimental"
grep -Fxq "Build workspace: build/driverkit-edup" <<<"$experimental"
grep -Fxq "Build roots: /home/steamos-native-vr/build-roots/driverkit-edup" <<<"$experimental"
grep -Fq 'DEVELOPMENT, fetch, prepare, build and deploy Monado' <<<"$experimental"
grep -Fxq 'Release: v0.6' <<<"$experimental"
grep -Fxq 'Build jobs: 6' <<<"$experimental"
grep -Fxq 'Build jobs: 3' <<<"$("$root/install.sh" --profile driverkit-edup --dry-run --jobs 3)"
grep -Fq '8052f3ee74dfd5c44450e1ea7c8f036fe59c97a3' <<<"$experimental"
profiles=$("$root/install.sh" --list-profiles)
grep -Fq upstream-xrizer <<<"$profiles"
grep -Fq driverkit-edup <<<"$profiles"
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
for profile in upstream-xrizer base driverkit-edup experimental; do
    [[ "$options" == "$("$root/scripts/launch-elite.sh" --profile "$profile" --print-steam-options)" ]]
done
[[ "$options" == "bash $(printf '%q' "$root/scripts/steam-elite-wrapper.sh") %command%" ]]
if "$root/scripts/launch-elite.sh" --profile upstream-xrizer --passthrough >/dev/null 2>&1; then
    echo 'Upstream accepted DriverKit-only passthrough' >&2; exit 1
fi
if "$root/install.sh" --profile upstream-xrizer --fetch-tools >/dev/null 2>&1; then
    echo 'Upstream accepted DriverKit-only tool fetch' >&2; exit 1
fi
echo 'CLI smoke checks passed (no VR hardware required).'
