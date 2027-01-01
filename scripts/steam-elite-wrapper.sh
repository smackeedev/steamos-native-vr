#!/usr/bin/env bash
# Steam launch options call this BEFORE Proton/pressure-vessel. Do not source
# shell text from a session file; read a fixed record written by the launcher.
set -euo pipefail
die() { printf 'Native VR: %s\n' "$*" >&2; exit 1; }
rundir=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
record="$rundir/steamos-native-vr.elite-session"
[[ -f "$record" && ! -L "$record" && -O "$record" ]] ||
    die "start scripts/launch-elite.sh first (or restore your normal Steam launch options)"
mapfile -t fields <"$record"
(( ${#fields[@]} == 5 && $# > 0 )) || die "invalid session or missing Steam command"
profile=${fields[0]}
prefix=${fields[1]}
bridge=${fields[2]}
owner=${fields[3]}
session=${fields[4]}
[[ "$owner" =~ ^[1-9][0-9]*$ ]] && kill -0 "$owner" 2>/dev/null ||
    die "the VR launcher is no longer running"
[[ "$session" == "$rundir"/steamos-native-vr.* && -d "$session" && ! -L "$session" && -O "$session" ]] ||
    die "invalid session directory"
[[ "$prefix" == /* && "$bridge" == /* && "$prefix$bridge" != *:* ]] || die "invalid runtime paths"
export DXVK_HUD=devinfo,fps,frametimes,gpuload
if [[ "$profile" == driverkit-steamvr ]]; then
    [[ "$prefix" == "$bridge" && -x "$prefix/bin/linux64/vrserver" &&
        -x "$prefix/bin/linux64/vrcompositor" && -r "$prefix/bin/linux64/vrclient.so" ]] ||
        die "SteamVR runtime missing"
    # Force the real SteamVR OpenVR client even if the default registry
    # still points at xrizer. Proton translates VR_OVERRIDE to its own
    # PROTON_VR_RUNTIME. Stock Elite does not need an OpenXR manifest.
    unset DXVK_NO_VR XR_RUNTIME_JSON PROTON_VR_RUNTIME VR_PATHREG_OVERRIDE
    unset PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES
    export VR_OVERRIDE="$prefix"
    export PRESSURE_VESSEL_FILESYSTEMS_RO="$prefix"
else
    manifest="$prefix/share/openxr/1/openxr_monado.json"
    [[ -r "$manifest" && -r "$bridge/bin/linux64/vrclient.so" ]] || die "runtime or bridge missing"
    # DriverKit uses ED-UP native OpenXR; suppress DXVK's extra OpenVR provider.
    # XRizer needs ordinary DXVK OpenVR integration.
    case "$profile" in
        upstream-xrizer) unset DXVK_NO_VR ;;
        driverkit-edup) export DXVK_NO_VR=1 ;;
        *) die "unsupported profile: $profile" ;;
    esac
    export VR_OVERRIDE="$bridge"
    export XR_RUNTIME_JSON="$manifest"
    # Expose the runtime and, if outside that prefix, the bridge to the Steam
    # container read-only. Import the selected host OpenXR manifest into Proton.
    export PRESSURE_VESSEL_FILESYSTEMS_RO="$prefix"
    if [[ "$bridge" != "$prefix/"* ]]; then
        export PRESSURE_VESSEL_FILESYSTEMS_RO="$prefix:$bridge"
    fi
    export PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES=1
fi
# A handshake prevents a stale set of Steam options silently starting VR.
printf '%s\n' "$profile" >"$session/steam-wrapper.started"
exec "$@" /vr /autorun /autoquit
