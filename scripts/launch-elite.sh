#!/usr/bin/env bash
# Native Monado + xrizer launcher, based on the tested Steam Machine script.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=/dev/null
source "$root/scripts/profile-selection.sh"

profile=upstream-xrizer
unset prefix mode_override scale_override
xrizer_dir=''
print_options=0
audio_card=''
audio_profile_name=''
usage() {
    cat <<'USAGE'
Usage: ./scripts/launch-elite.sh [--profile PROFILE] [--prefix PATH] [--mode INDEX] [--render-scale PERCENT]
                          [--headset-audio auto | --headset-audio CARD PROFILE]
       ./scripts/launch-elite.sh [--profile PROFILE] --print-steam-options --prefix PATH --xrizer-dir PATH

Default profile: upstream-xrizer. driverkit-edup is not runnable yet.
The Steam launch options must already be configured before launching.
--prefix points to the installed native Monado runtime.
--mode is the driver display mode index, not a refresh rate.
--headset-audio auto detects the available PS VR2 DisplayPort stereo port.
--headset-audio CARD PROFILE selects a specific HDMI/DisplayPort stereo profile.
Both modes restore the prior audio profile and default sink on exit.
This script starts its own Monado and refuses to stop or reuse another service.
USAGE
}
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
while (($#)); do
    case "$1" in
        --profile|--prefix|--xrizer-dir|--mode|--render-scale)
            (($# >= 2)) || die "$1 requires a value"
            case "$1" in
                --profile) profile=$2 ;;
                --prefix) prefix=$2 ;;
                --xrizer-dir) xrizer_dir=$2 ;;
                --mode) mode_override=$2 ;;
                --render-scale) scale_override=$2 ;;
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
        --print-steam-options) print_options=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done
profile_select "$root" "$profile" || die "unknown profile: $profile"
[[ "$PROFILE_IMPLEMENTATION" == upstream-xrizer ]] || die "profile $PROFILE_ID is not runnable yet"
prefix=${prefix-$INSTALL_PREFIX}
DISPLAY_MODE=${mode_override-$DISPLAY_MODE}
RENDER_SCALE=${scale_override-$RENDER_SCALE}
[[ "$prefix" == /* ]] || die "--prefix must be absolute"
[[ "$DISPLAY_MODE" =~ ^[0-9]+$ ]] || die "invalid display mode index"
[[ "$RENDER_SCALE" =~ ^[1-9][0-9]*$ ]] || die "render scale must be a positive integer"

service="$prefix/bin/monado-service"
manifest="$prefix/share/openxr/1/openxr_monado.json"
if ((print_options)); then
    [[ -z "$audio_card" && -z "$audio_profile_name" ]] || die "--headset-audio applies only to launching"
    [[ "$xrizer_dir" == /* && -d "$xrizer_dir" ]] || die "--xrizer-dir must be an existing absolute directory"
    [[ -r "$manifest" ]] || die "runtime manifest not found: $manifest"
    printf 'DXVK_HUD=devinfo,fps,frametimes,gpuload VR_OVERRIDE=%q XR_RUNTIME_JSON=%q PRESSURE_VESSEL_FILESYSTEMS_RO=%q PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES=1 %%command%% /vr /autorun /autoquit\n' \
        "$xrizer_dir" "$manifest" "$prefix"
    exit 0
fi

((EUID != 0)) || die "run as your normal desktop user, not root"
[[ -x "$service" ]] || die "native Monado is not installed at $prefix"
[[ -r "$manifest" ]] || die "runtime manifest not found: $manifest"
for tool in steam ss pgrep flock mkfifo mktemp; do
    command -v "$tool" >/dev/null || die "required command not found: $tool"
done
rundir=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
[[ -d "$rundir" && -O "$rundir" && -w "$rundir" ]] || die "invalid user runtime directory: $rundir"
socket="$rundir/monado_comp_ipc"
logdir="${XDG_STATE_HOME:-$HOME/.local/state}/$LOG_SUBDIR"
umask 077
exec 9>"$rundir/steamos-native-vr.lock"
flock -n 9 || die "another launcher is running"
monado_ready() {
    ss -xlH | awk -v path="$socket" '{ for (i=1;i<=NF;i++) if ($i==path) found=1 } END { exit !found }'
}
elite_running() {
    pgrep -u "$(id -u)" -f '[E]liteDangerous64\.exe' >/dev/null
}
elite_running && die "Elite Dangerous is already running"
if monado_ready || pgrep -u "$(id -u)" -x monado-service >/dev/null; then
    die "another Monado service is running; stop it before starting this launcher"
fi

mkdir -p -- "$logdir"
log="$logdir/monado.log"
session=$(mktemp -d "$rundir/steamos-native-vr.XXXXXX")
fifo="$session/stdin"
monado_pid=''
# shellcheck source=/dev/null
source "$root/scripts/session-audio.sh"
cleanup() {
    local status=$?
    trap - EXIT INT TERM
    if [[ -n "$monado_pid" ]]; then
        echo "Stopping native Monado..."
        kill -TERM "$monado_pid" 2>/dev/null || true
        wait "$monado_pid" 2>/dev/null || true
    fi
    audio_restore
    rm -f -- "$fifo"
    rmdir -- "$session" 2>/dev/null || true
    echo "VR session ended. Log: $log"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkfifo -m 600 -- "$fifo"
# A regular file or /dev/null is not epoll-compatible on this Monado build.
exec 8<>"$fifo"

export XRT_COMPOSITOR_COMPUTE="$COMPUTE"
export XRT_COMPOSITOR_DESIRED_MODE="$DISPLAY_MODE"
export XRT_COMPOSITOR_SCALE_PERCENTAGE="$RENDER_SCALE"
export XRT_COMPOSITOR_LOG="$COMPOSITOR_LOG"
export U_PACING_APP_USE_MIN_FRAME_PERIOD="$MIN_FRAME_PERIOD"
echo "Starting native Monado ($PROFILE_ID)..."
"$service" <&8 >"$log" 2>&1 8>&- 9>&- &
monado_pid=$!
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
if [[ -n "$audio_card" || -n "$audio_profile_name" ]]; then
    audio_begin "$audio_card" "$audio_profile_name" || die "headset audio setup failed"
fi
echo "Launching Elite Dangerous..."
steam -applaunch 359320 8>&- 9>&-
echo "Waiting for Elite Dangerous..."
for ((i=0; i<180; i++)); do
    elite_running && break
    kill -0 "$monado_pid" 2>/dev/null || die "Monado stopped"
    sleep 1
done
elite_running || die "Elite startup timed out"
echo "Elite is running. Monado will stop when Elite exits."
while elite_running; do
    kill -0 "$monado_pid" 2>/dev/null || die "Monado stopped"
    sleep 2
done
echo "Elite Dangerous has exited."
