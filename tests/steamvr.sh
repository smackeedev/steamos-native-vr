#!/usr/bin/env bash
# Exercise the entire SteamVR launcher lifecycle with fake processes and game.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_RUNTIME_DIR="$tmp/run" XDG_STATE_HOME="$tmp/state"
export TEST_DIR="$tmp" WRAPPER="$root/scripts/steam-elite-wrapper.sh"
game="$tmp/game"
runtime="$tmp/SteamVR path"
mkdir -p "$XDG_RUNTIME_DIR" "$tmp/bin" "$game/Openvr/win64" "$runtime/bin/linux64"
touch "$game/EliteDangerous64.exe" "$game/Openvr/win64/openvr_api.dll"
touch "$runtime/bin/linux64/"{vrserver,vrcompositor,vrclient.so}
chmod +x "$runtime/bin/linux64/"{vrserver,vrcompositor}
export EXPECT_VR="$runtime"
export PATH="$tmp/bin:$PATH"

cat >"$tmp/bin/pgrep" <<'MOCK'
#!/usr/bin/env bash
case "${*: -1}" in
    vrserver) [[ -e "$TEST_DIR/vrserver" ]] ;;
    vrcompositor) [[ -e "$TEST_DIR/vrcompositor" ]] ;;
    monado-service) [[ -e "$TEST_DIR/monado" ]] ;;
    *liteDangerous64*)
        [[ -e "$TEST_DIR/game-running" ]] || exit 1
        if [[ -s "$TEST_DIR/game-running" ]]; then rm "$TEST_DIR/game-running"; else echo seen >"$TEST_DIR/game-running"; fi
        ;;
    *) exit 1 ;;
esac
MOCK
printf '#!/bin/bash\nexit 0\n' >"$tmp/bin/ss"
cat >"$tmp/bin/steam" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$*" == '-applaunch 359320' ]]
# Simulate stale environment from an earlier translated profile.
DXVK_NO_VR=1 XR_RUNTIME_JSON=/monado.json VR_OVERRIDE=/xrizer \
    PROTON_VR_RUNTIME=/xrizer VR_PATHREG_OVERRIDE=/fake \
    PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES=1 \
    bash "$WRAPPER" "$TEST_DIR/verify" 'arg with spaces'
touch "$TEST_DIR/game-running"
MOCK
cat >"$tmp/verify" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$VR_OVERRIDE" == "$EXPECT_VR" && "$PRESSURE_VESSEL_FILESYSTEMS_RO" == "$EXPECT_VR" ]]
[[ ! ${DXVK_NO_VR+x} && ! ${XR_RUNTIME_JSON+x} && ! ${PROTON_VR_RUNTIME+x} &&
   ! ${VR_PATHREG_OVERRIDE+x} && ! ${PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES+x} ]]
[[ "$DXVK_HUD" == devinfo,fps,frametimes,gpuload ]]
[[ "$#" == 4 && "$1" == 'arg with spaces' && "$2" == /vr && "$3" == /autorun && "$4" == /autoquit ]]
touch "$TEST_DIR/verified"
MOCK
chmod +x "$tmp/bin/"* "$tmp/verify"

launch() {
    "$root/scripts/launch-elite.sh" --profile driverkit-steamvr --steamvr-dir "$runtime" --game-dir "$game" "$@"
}
# Preparation can happen before SteamVR starts. Actual sessions require
# both compositor and server, and refuse a competing Monado service.
launch --prepare-only
if launch; then exit 1; fi
touch "$tmp/vrserver"
if launch; then exit 1; fi
touch "$tmp/vrcompositor" "$tmp/monado"
if launch; then exit 1; fi
rm "$tmp/monado"
if "$root/scripts/launch-elite.sh" --profile upstream-xrizer --game-dir "$game" --prepare-only; then exit 1; fi
launch
[[ -f "$tmp/verified" && -f "$tmp/vrserver" && -f "$tmp/vrcompositor" ]]
[[ ! -e "$XDG_RUNTIME_DIR/steamos-native-vr.elite-session" ]]
grep -Fq 'Session ended (exit 0)' "$XDG_STATE_HOME/steamos-native-vr/driverkit-steamvr/session.log"
echo 'SteamVR profile lifecycle and isolated wrapper environment passed.'
