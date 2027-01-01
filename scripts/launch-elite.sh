#!/usr/bin/env bash
# Profile-aware native VR launcher, based on the tested Steam Machine script.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$root/scripts/profile-selection.sh"

# Parse user options before resolving the requested profile and its paths.
profile=upstream-xrizer
unset prefix mode_override scale_override
xrizer_dir=''
steamvr_dir=''
print_options=0
passthrough=0
wayvr=''
proton_shim=''
edup_launcher=${EDUP_LAUNCHER:-}
fetch_edup_payload=0
game_dir="$HOME/.local/share/Steam/steamapps/common/Elite Dangerous/Products/elite-dangerous-odyssey-64"
prepare_only=0
audio_card=''
audio_profile_name=''
usage() {
    cat <<'USAGE'
Usage: ./scripts/launch-elite.sh [--profile PROFILE] [--prefix PATH] [--mode INDEX] [--render-scale PERCENT]
                          [--headset-audio auto | --headset-audio CARD PROFILE]
       ./scripts/launch-elite.sh --profile driverkit-edup [--passthrough] [--wayvr-appimage PATH]
       ./scripts/launch-elite.sh --profile driverkit-steamvr [--steamvr-dir PATH]
       ./scripts/launch-elite.sh --print-steam-options

Default profile: upstream-xrizer. Set the printed Steam launch options once for all profiles.
Selecting a profile automatically installs/uninstalls ED-UP VR as needed (settings retained).
--edup-launcher PATH overrides the fetched launcher; alternatively set EDUP_LAUNCHER.
  Ordinary profile launches never request a patch update or purge settings.
--fetch-edup-payload explicitly downloads the current signed stable patch using ED-UP
  before a DriverKit install. Use on the first run; ordinary launches never update.
--game-dir PATH selects the Elite product directory (default Steam library).
--prepare-only switches/verifies ED-UP state without starting VR.
--proton-shim-dir PATH overrides the DriverKit build's Proton VR shim directory.
--passthrough enables DriverKit camera passthrough and starts WayVR (DriverKit only).
--wayvr-appimage PATH overrides the default pinned WayVR AppImage path.
--xrizer-dir PATH overrides the upstream profile's deployed xrizer.
--prefix points to the installed native Monado runtime.
--mode is the driver display mode index, not a refresh rate.
--headset-audio auto detects the available PS VR2 DisplayPort stereo port.
--headset-audio CARD PROFILE selects a specific HDMI/DisplayPort stereo profile.
Both modes restore the prior audio profile and default sink on exit.
Monado profiles start and stop their own service. SteamVR must be started and stopped
separately; use DriverKit with Direct Mode off and verify the headset is ready.
--steamvr-dir PATH overrides the installed SteamVR directory (SteamVR profile only).
USAGE
}
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
while (($#)); do
    case "$1" in
        --profile|--prefix|--xrizer-dir|--mode|--render-scale|--edup-launcher|--game-dir|--proton-shim-dir|--wayvr-appimage|--steamvr-dir)
            (($# >= 2)) || die "$1 requires a value"
            case "$1" in
                --profile) profile=$2 ;;
                --steamvr-dir) steamvr_dir=$2 ;;
                --prefix) prefix=$2 ;;
                --xrizer-dir) xrizer_dir=$2 ;;
                --mode) mode_override=$2 ;;
                --render-scale) scale_override=$2 ;;
                --edup-launcher) edup_launcher=$2 ;;
                --game-dir) game_dir=$2 ;;
                --proton-shim-dir) proton_shim=$2 ;;
                --wayvr-appimage) wayvr=$2 ;;
            esac
            shift 2 ;;
        --headset-audio)
            (($# >= 2)) || die "$1 requires auto or CARD PROFILE"
            if [[ "$2" == auto ]]; then
                audio_card=auto; audio_profile_name=''; shift 2
            else
                (($# >= 3)) || die "$1 requires CARD and PROFILE"
                audio_card=$2; audio_profile_name=$3; shift 3
            fi ;;
        --fetch-edup-payload) fetch_edup_payload=1; shift ;;
        --passthrough) passthrough=1; shift ;;
        --prepare-only) prepare_only=1; shift ;;
        --print-steam-options) print_options=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done
profile_select "$root" "$profile" || die "unknown profile: $profile"
if ((print_options)); then
    printf 'bash %q %%command%%\n' "$root/scripts/steam-elite-wrapper.sh"
    exit 0
fi
if [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then
    [[ -z "${prefix-}${mode_override-}${scale_override-}$xrizer_dir$wayvr$proton_shim" ]] &&
        (( ! passthrough && ! fetch_edup_payload )) ||
        die "SteamVR uses DriverKit/SteamVR settings, not Monado, ED-UP, xrizer or WayVR options"
    prefix=${steamvr_dir:-$STEAMVR_DIR}
    bridge=$prefix
else
    [[ -z "$steamvr_dir" ]] || die "--steamvr-dir is SteamVR-only"
    prefix=${prefix-$INSTALL_PREFIX}
    RENDER_SCALE=${scale_override-$RENDER_SCALE}
    [[ "$RENDER_SCALE" =~ ^[1-9][0-9]*$ ]] || die "render scale must be a positive integer"
fi
[[ "$prefix" == /* && "$prefix" != *:* && "$prefix" != *$'\n'* ]] || die "runtime path must be absolute and contain no colon or newline"

service="$prefix/bin/monado-service"
manifest="$prefix/share/openxr/1/openxr_monado.json"
case "$PROFILE_IMPLEMENTATION" in
    upstream-xrizer)
        (( ! passthrough )) && [[ -z "$wayvr$proton_shim" ]] || die "WayVR passthrough and Proton shim are DriverKit-only"
        (( ! fetch_edup_payload )) || die "--fetch-edup-payload is DriverKit-only"
        DISPLAY_MODE=${mode_override-$DISPLAY_MODE}
        [[ "$DISPLAY_MODE" =~ ^[0-9]+$ ]] || die "invalid display mode index"
        bridge=${xrizer_dir:-$prefix/xrizer}
        expected_edup=stock
        ;;
    driverkit-edup)
        [[ -z "$xrizer_dir" && -z "${mode_override-}" ]] || die "DriverKit uses the Proton shim and PSVR2 refresh rate, not xrizer or --mode"
        if [[ -z "$proton_shim" ]]; then
            # The shim is produced by the pinned DriverKit CMake build;
            # no copy to or modification of the installed runtime is needed.
            source /etc/os-release
            [[ "${BUILD_ID:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || die "cannot determine SteamOS build ID; pass --proton-shim-dir"
            proton_shim="$root/build/$WORKSPACE_SUBDIR/by-os/$BUILD_ID/monado/compile/proton-vr-setup"
        fi
        bridge=$proton_shim
        expected_edup=vr
        if ((passthrough)); then
            wayvr=${wayvr:-$root/build/$WORKSPACE_SUBDIR/tools/$WAYVR_FILENAME}
            [[ "$wayvr" == /* && -x "$wayvr" ]] || die "WayVR executable missing: $wayvr (run install.sh --profile driverkit-edup --fetch-tools or pass --wayvr-appimage PATH)"
        elif [[ -n "$wayvr" ]]; then
            die "--wayvr-appimage requires --passthrough"
        fi
        ;;
    driverkit-steamvr) expected_edup=stock ;;
    *) die "unsupported profile" ;;
esac
((EUID != 0)) || die "run as your normal desktop user, not root"
if (( ! prepare_only )) && [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then
    [[ -x "$prefix/bin/linux64/vrserver" && -x "$prefix/bin/linux64/vrcompositor" && -r "$prefix/bin/linux64/vrclient.so" ]] ||
        die "SteamVR installation missing at $prefix (install SteamVR or pass --steamvr-dir)"
elif (( ! prepare_only )); then
    [[ -x "$service" ]] || die "native Monado is not installed at $prefix"
    [[ -r "$manifest" ]] || die "runtime manifest not found: $manifest"
    [[ "$bridge" == /* && "$bridge" != *:* && -r "$bridge/bin/linux64/vrclient.so" ]] ||
        die "missing VR bridge: $bridge/bin/linux64/vrclient.so"
fi
for tool in steam ss pgrep flock mkfifo mktemp sha256sum; do
    command -v "$tool" >/dev/null || die "required command not found: $tool"
done
rundir=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
[[ -d "$rundir" && -O "$rundir" && -w "$rundir" ]] || die "invalid user runtime directory: $rundir"
socket="$rundir/monado_comp_ipc"
logdir="${XDG_STATE_HOME:-$HOME/.local/state}/$LOG_SUBDIR"
umask 077
# All profiles share Elite game files and the headset. Serializing
# the entire session also prevents overlapping ED-UP install/uninstall actions.
exec 9>"$rundir/steamos-native-vr.lock"
flock -n 9 || die "another launcher is running"
monado_ready() {
    ss -xlH | awk -v path="$socket" '{ for (i=1;i<=NF;i++) if ($i==path) found=1 } END { exit !found }'
}
elite_running() {
    pgrep -u "$(id -u)" -f '[E]liteDangerous64\.exe' >/dev/null
}
steamvr_active() {
    pgrep -u "$(id -u)" -x vrserver >/dev/null || pgrep -u "$(id -u)" -x vrcompositor >/dev/null
}
steamvr_ready() {
    pgrep -u "$(id -u)" -x vrserver >/dev/null && pgrep -u "$(id -u)" -x vrcompositor >/dev/null
}
elite_running && die "Elite Dangerous is already running"
pgrep -u "$(id -u)" -f '[E]DLaunch\.exe' >/dev/null && die "close the Elite launcher first"
if monado_ready || pgrep -u "$(id -u)" -x monado-service >/dev/null; then
    die "another Monado service is running; stop it before starting this launcher"
fi
if [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then
    if (( ! prepare_only )); then
        steamvr_ready || die "start SteamVR with DriverKit first and verify tracking in the headset"
    fi
elif steamvr_active; then
    die "close SteamVR before launching a standalone Monado profile"
fi

[[ "$game_dir" == /* && -f "$game_dir/EliteDangerous64.exe" ]] || die "Elite product directory missing: $game_dir (pass --game-dir)"
if [[ -n "$edup_launcher" && "$edup_launcher" != /* ]]; then
    die "--edup-launcher must be an absolute path"
fi
# Selecting the profile determines the required ED-UP scope. Resolve the
# managed launcher path without demanding its existence when no switch is
# needed (a stock upstream-only user does not need the ED-UP tools).
edup_launcher=${edup_launcher:-$(managed_edup_launcher "$root")}
source "$root/scripts/session-edup.sh"
if ((fetch_edup_payload)); then
    [[ -n "$edup_launcher" && -x "$edup_launcher" ]] ||
        die "ED-UP launcher missing: $edup_launcher (run install.sh --profile driverkit-edup --fetch-tools)"
    # Only download before a stock-to-VR transition. Updating an installed
    # mod in place is a separate operation; do not claim an update occurred
    # when edup_prepare would simply recognize an already-installed scope.
    [[ "$(edup_state "$game_dir")" == stock ]] ||
        die "switch to stock first, then fetch the new ED-UP payload"
    edup_fetch_payload "$game_dir" "$edup_launcher" 9>&- || die "ED-UP signed payload download failed"
fi
edup_prepare "$game_dir" "$expected_edup" "$edup_launcher" 9>&- || die "ED-UP preparation failed"
(( ! prepare_only )) || exit 0

mkdir -p -- "$logdir"
log="$logdir/monado.log"
if [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then log="$logdir/session.log"; fi
session=$(mktemp -d "$rundir/steamos-native-vr.XXXXXX")
fifo="$session/stdin"
monado_pid=''
wayvr_pid=''
record="$rundir/steamos-native-vr.elite-session"
record_owned=0
# shellcheck source=/dev/null
source "$root/scripts/session-audio.sh"
# The EXIT trap also handles startup failures. Only stop child services
# started here, and leave a pre-existing runtime installation untouched.
cleanup() {
    local status=$?
    trap - EXIT INT TERM
    if ((record_owned)); then rm -f -- "$record"; fi
    if [[ -n "$wayvr_pid" ]]; then
        echo "Stopping WayVR..."
        kill -TERM "$wayvr_pid" 2>/dev/null || true
        wait "$wayvr_pid" 2>/dev/null || true
    fi
    if [[ -n "$monado_pid" ]]; then
        echo "Stopping native Monado..."
        kill -TERM "$monado_pid" 2>/dev/null || true
        wait "$monado_pid" 2>/dev/null || true
    fi
    audio_restore
    if [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then
        printf 'Session ended (exit %s)\n' "$status" >>"$log"
    fi
    rm -f -- "$fifo" "$session/steam-wrapper.started" "$session/record"
    rmdir -- "$session" 2>/dev/null || true
    echo "VR session ended. Log: $log"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# SteamVR owns the headset/compositor and remains running after this session.
# Keep fd 8 open for the common launch code, but do not start Monado.
if [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then
    exec 8<>/dev/null
    printf 'Profile: %s\nSteamVR runtime: %s\nStock OpenVR; SteamVR was started externally.\n' "$PROFILE_ID" "$prefix" >"$log"
    echo "Using the running SteamVR instance ($prefix)."
else
    mkfifo -m 600 -- "$fifo"
    # A regular file or /dev/null is not epoll-compatible on this Monado build.
    exec 8<>"$fifo"

    # Common compositor settings plus driver-specific refresh and pacing knobs.
    # Unset incompatible inherited settings rather than combining both drivers.
    export XRT_COMPOSITOR_COMPUTE="$COMPUTE"
    export XRT_COMPOSITOR_SCALE_PERCENTAGE="$RENDER_SCALE"
    export XRT_COMPOSITOR_LOG="$COMPOSITOR_LOG"
    case "$PROFILE_IMPLEMENTATION" in
        upstream-xrizer)
            export XRT_COMPOSITOR_DESIRED_MODE="$DISPLAY_MODE"
            export U_PACING_APP_USE_MIN_FRAME_PERIOD="$MIN_FRAME_PERIOD"
            unset PSVR2_REFRESH_HZ PSVR2_PASSTHROUGH
            ;;
        driverkit-edup)
            unset XRT_COMPOSITOR_DESIRED_MODE U_PACING_APP_USE_MIN_FRAME_PERIOD
            unset U_PACING_APP_IMMEDIATE_WAIT_FRAME_RETURN_BELOW_REFRESH
            export PSVR2_REFRESH_HZ="$REFRESH_HZ" PSVR2_PASSTHROUGH="$passthrough"
            ;;
    esac
    echo "Starting native Monado ($PROFILE_ID)..."
    "$service" <&8 >"$log" 2>&1 8>&- 9>&- &
    monado_pid=$!
    # An open IPC socket alone is not proof of a ready realtime compositor.
    realtime_ready() { grep -q 'Created device and .*queue with VK_QUEUE_GLOBAL_PRIORITY_REALTIME_EXT' "$log"; }
    for ((i=0; i<60; i++)); do
        if ! kill -0 "$monado_pid" 2>/dev/null; then
            tail -20 "$log" >&2
            die "Monado exited unexpectedly"
        fi
        if monado_ready && realtime_ready; then break; fi
        sleep 1
    done
    if ! monado_ready || ! realtime_ready; then
        tail -20 "$log" >&2
        die "Monado did not initialize with REALTIME Vulkan priority"
    fi
    echo "REALTIME Vulkan priority confirmed."
    sleep 3
fi
runtime_alive() {
    if [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then
        steamvr_ready
    else
        kill -0 "$monado_pid" 2>/dev/null
    fi
}
if [[ -n "$audio_card" || -n "$audio_profile_name" ]]; then
    audio_begin "$audio_card" "$audio_profile_name" || die "headset audio setup failed"
fi
if ((passthrough)); then
    if pgrep -u "$(id -u)" -x wayvr >/dev/null; then
        die "WayVR is already running; exit it before launching passthrough"
    fi
    echo "Starting WayVR for PSVR2 passthrough..."
    config="${XDG_CONFIG_HOME:-$HOME/.config}/steamos-native-vr/driverkit-edup"
    conf_dir="$config/wayvr/conf.d"
    mkdir -p -- "$conf_dir"
    # Skip first-run onboarding without --show, which opens overlays.
    # Keep any existing user configuration in this profile intact.
    tutorial_conf="$conf_dir/99-native-vr.yaml"
    if [[ ! -e "$tutorial_conf" && ! -L "$tutorial_conf" ]]; then
        (set -o noclobber; printf 'tutorial_graduated: true\n' >"$tutorial_conf")
    fi
    XR_RUNTIME_JSON="$manifest" XDG_CONFIG_HOME="$config" \
        "$wayvr" --openxr --headless --no-autostart </dev/null >"$logdir/wayvr.log" 2>&1 8>&- 9>&- &
    wayvr_pid=$!
    sleep 3
    kill -0 "$wayvr_pid" 2>/dev/null || { tail -20 "$logdir/wayvr.log" >&2; die "WayVR exited during startup"; }
fi
# This private, short-lived record is consumed by Steam's per-game wrapper.
# The launcher lock serializes both profiles.
[[ "$prefix$bridge$session" != *$'\n'* ]] || die "runtime paths cannot contain newlines"
printf '%s\n' "$PROFILE_ID" "$prefix" "$bridge" "$$" "$session" >"$session/record"
mv -T -- "$session/record" "$record"
record_owned=1
echo "Launching Elite Dangerous..."
steam -applaunch 359320 8>&- 9>&-
# Steam may already be running; it does not reliably inherit this shell
# environment. Require the wrapper handshake before accepting game startup.
echo "Waiting for Elite Dangerous..."
for ((i=0; i<180; i++)); do
    if [[ -f "$session/steam-wrapper.started" ]] && elite_running; then break; fi
    if ((i == 30)) && [[ ! -f "$session/steam-wrapper.started" ]]; then
        die "Steam wrapper was not invoked. Close Elite if it opened and replace Steam Launch Options with: $(printf 'bash %q %%command%%' "$root/scripts/steam-elite-wrapper.sh")"
    fi
    runtime_alive || die "VR runtime stopped"
    sleep 1
done
[[ -f "$session/steam-wrapper.started" ]] && elite_running || die "Elite startup timed out"
echo "Elite is running with $PROFILE_ID."
if [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then
    echo "SteamVR will remain running when Elite exits; close it manually before switching profiles."
else
    echo "Monado will stop when Elite exits."
fi
while elite_running; do
    runtime_alive || die "VR runtime stopped"
    sleep 2
done
echo "Elite Dangerous has exited."
