#!/usr/bin/env bash
# Mock game DLLs, ED-UP installer and Steam invocation; never touch real game.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_RUNTIME_DIR="$tmp/run"
mkdir -p "$XDG_RUNTIME_DIR"
game="$tmp/Elite Dangerous"
vr="$game/Openvr/win64"
mkdir -p "$vr"
touch "$game/EliteDangerous64.exe"
printf 'stock DLL' >"$vr/openvr_api.dll"
source "$root/scripts/session-edup.sh"
[[ $(edup_state "$game") == stock ]]
edup_prepare "$game" stock ''
if edup_prepare "$game" vr ''; then exit 1; fi
# Simulate the documented installer operations and only its forwarded args.
cat >"$tmp/installer" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$1" == --store && "$2" == steam && "$3" == --game-dir && "$5" == -- ]]
game=$4; vr="$game/Openvr/win64"
shift 5
printf '%s\n' "$*" >>"$game/installer-calls"
[[ "${*: -1}" != --dry-run ]] || exit 0
case "$1" in
    --update)
        [[ "$2" == --channel && "$3" == stable ]]
        touch "$game/fetched-payload"
        ;;
    --install)
        [[ "$2" == --scope && "$3" == vr && -f "$game/fetched-payload" ]]
        mv "$vr/openvr_api.dll" "$vr/openvr_api_orig.dll"
        echo edup >"$vr/openvr_api.dll"
        touch "$game/d3d11.dll" "$vr/openxr_loader.dll" "$vr/edup_openxr.ini" "$game/edup.ini"
        printf '[install]\nschema = 2\nscope = vr\n' >"$game/edup_profile.ini"
        ;;
    --uninstall)
        mv "$vr/openvr_api_orig.dll" "$vr/openvr_api.dll"
        rm "$game/d3d11.dll" "$vr/openxr_loader.dll" "$vr/edup_openxr.ini" "$game/edup_profile.ini"
        ;;
    *) exit 1 ;;
esac
MOCK
chmod +x "$tmp/installer"
edup_fetch_payload "$game" "$tmp/installer"
[[ -f "$game/fetched-payload" && $(edup_state "$game") == stock ]]
edup_prepare "$game" vr "$tmp/installer"
[[ $(edup_state "$game") == vr ]]
# Repeated same-profile launch needs no installer.
edup_prepare "$game" vr ''
edup_prepare "$game" stock "$tmp/installer"
[[ $(edup_state "$game") == stock && -f "$game/edup.ini" ]]
[[ $(cat "$vr/openvr_api.dll") == 'stock DLL' ]]
touch "$game/d3d11.dll"
[[ $(edup_state "$game") == unknown ]]
if edup_prepare "$game" vr "$tmp/installer"; then exit 1; fi

# Exercise the real launcher CLI with a fixture checkout and the managed tool
# location. --prepare-only never starts Steam or accesses a headset. The host
# isn't SteamOS, so supply a fixture shim path to bypass host BUILD_ID lookup.
fixture="$tmp/checkout"
mkdir -p "$fixture/scripts" "$fixture/profiles" "$tmp/mockbin"
cp "$root/scripts/launch-elite.sh" "$root/scripts/profile-selection.sh" "$root/scripts/session-edup.sh" "$fixture/scripts/"
cp "$root/profiles/"*.conf "$fixture/profiles/"
source "$root/scripts/profile-selection.sh"
managed=$(managed_edup_launcher "$fixture")
for cmd in ss pgrep steam; do
    case "$cmd" in
        ss) status=0 ;;
        pgrep) status=1 ;;
        steam) status=99 ;;
    esac
    printf '#!/bin/bash\nexit %s\n' "$status" >"$tmp/mockbin/$cmd"
    chmod +x "$tmp/mockbin/$cmd"
done
prepare_profile() {
    local profile=$1; shift
    local -a opts=()
    if [[ "$profile" == driverkit-edup ]]; then opts+=(--proton-shim-dir "$tmp/shim"); fi
    PATH="$tmp/mockbin:$PATH" EDUP_LAUNCHER= "$fixture/scripts/launch-elite.sh" \
        --profile "$profile" --game-dir "$game" --prepare-only "${opts[@]}" "$@"
}
# A truly stock upstream-only user does not need the managed ED-UP launcher.
rm "$game/d3d11.dll" "$game/fetched-payload" "$game/installer-calls"
prepare_profile upstream-xrizer
[[ ! -e "$game/installer-calls" ]]
if prepare_profile driverkit-edup; then exit 1; fi
[[ $(edup_state "$game") == stock && ! -e "$game/installer-calls" ]]
mkdir -p "$(dirname "$managed")"
cp "$tmp/installer" "$managed"
# First use explicitly fetches, then installs. All later profile switches
# use only the cached payload and do not invoke an update.
prepare_profile driverkit-edup --fetch-edup-payload
[[ $(edup_state "$game") == vr && -e "$game/fetched-payload" ]]
[[ $(grep -cx -- '--update --channel stable' "$game/installer-calls") == 1 ]]
cp "$game/installer-calls" "$tmp/previous-calls"
prepare_profile driverkit-edup
cmp "$game/installer-calls" "$tmp/previous-calls"
if prepare_profile driverkit-edup --fetch-edup-payload; then exit 1; fi
cmp "$game/installer-calls" "$tmp/previous-calls"
prepare_profile driverkit-steamvr
[[ $(edup_state "$game") == stock && -e "$game/edup.ini" ]]
prepare_profile driverkit-edup
[[ $(edup_state "$game") == vr && $(grep -cx -- '--update --channel stable' "$game/installer-calls") == 1 ]]
prepare_profile upstream-xrizer
[[ $(edup_state "$game") == stock && $(cat "$vr/openvr_api.dll") == 'stock DLL' ]]
# Refuse unexpected files without running any installer operation.
touch "$game/d3d11.dll"
cp "$game/installer-calls" "$tmp/previous-calls"
if prepare_profile driverkit-edup; then exit 1; fi
cmp "$game/installer-calls" "$tmp/previous-calls"

# Mock Steam command while preserving argument boundaries, including spaces.
session=$(mktemp -d "$XDG_RUNTIME_DIR/steamos-native-vr.XXXXXX")
prefix="$tmp/runtime path"
mkdir -p "$prefix/share/openxr/1" "$prefix/xrizer/bin/linux64" "$tmp/shim/bin/linux64"
touch "$prefix/share/openxr/1/openxr_monado.json" "$prefix/xrizer/bin/linux64/vrclient.so" "$tmp/shim/bin/linux64/vrclient.so"
record="$XDG_RUNTIME_DIR/steamos-native-vr.elite-session"
wrapper="$root/scripts/steam-elite-wrapper.sh"
if bash "$wrapper" true; then exit 1; fi
mock="$tmp/steam"
cat >"$mock" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$DXVK_HUD" == devinfo,fps,frametimes,gpuload ]]
[[ "$XR_RUNTIME_JSON" == "$EXPECT_PREFIX/share/openxr/1/openxr_monado.json" ]]
[[ "$VR_OVERRIDE" == "$EXPECT_BRIDGE" ]]
[[ "$PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES" == 1 ]]
[[ "${DXVK_NO_VR-unset}" == "$EXPECT_NO_VR" ]]
[[ "$PRESSURE_VESSEL_FILESYSTEMS_RO" == "$EXPECT_RO" ]]
[[ "$#" == 4 && "$1" == 'arg with space' && "$2" == /vr && "$3" == /autorun && "$4" == /autoquit ]]
MOCK
chmod +x "$mock"
export EXPECT_PREFIX="$prefix"
for profile in upstream-xrizer driverkit-edup; do
    case "$profile" in
        upstream-xrizer) export EXPECT_BRIDGE="$prefix/xrizer" EXPECT_NO_VR=unset EXPECT_RO="$prefix" ;;
        driverkit-edup) export EXPECT_BRIDGE="$tmp/shim" EXPECT_NO_VR=1 EXPECT_RO="$prefix:$tmp/shim" ;;
    esac
    printf '%s\n' "$profile" "$prefix" "$EXPECT_BRIDGE" "$$" "$session" >"$record"
    DXVK_NO_VR=wrong bash "$wrapper" "$mock" 'arg with space'
    [[ $(cat "$session/steam-wrapper.started") == "$profile" ]]
done
printf '%s\n' driverkit-edup "$prefix" "$tmp/shim" 99999999 "$session" >"$record"
if bash "$wrapper" true; then exit 1; fi
echo 'ED-UP switching and Steam wrapper mock checks passed.'
