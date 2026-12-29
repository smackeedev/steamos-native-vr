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
[[ "${*: -1}" != --dry-run ]] || exit 0
case "$1" in
    --update)
        [[ "$2" == --channel && "$3" == stable ]]
        touch "$game/fetched-payload"
        ;;
    --install)
        [[ "$2" == --scope && "$3" == vr ]]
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
