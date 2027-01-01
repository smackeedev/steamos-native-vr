#!/usr/bin/env bash
# Explicit, separate source and isolated build-root stages.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$root/scripts/profile-selection.sh"
# A profile selects paths and source pins; the action selects exactly one stage.
profile=upstream-xrizer
action=''
jobs=''
usage() {
    cat <<'USAGE'
Usage: ./install.sh [--profile PROFILE] ACTION [--jobs N]
       ./install.sh --list-profiles

  --dry-run   Print the proposed configuration without making changes.
  --fetch     Fetch exact upstream source revisions (no sudo).
  --fetch-tools   Fetch pinned ED-UP launcher and WayVR (DriverKit only, no sudo).
  --prepare   Bootstrap a separate SteamOS build root (requires sudo).
  --build-monado  Compile and stage Monado inside that root (requires sudo to mount).
  --build-xrizer  Compile and stage xrizer, adding Rust/Clang only to the build root.
  --deploy        Install and verify the selected standalone root-owned runtime.
  --rollback      Atomically exchange upstream-xrizer and upstream-xrizer.known-good on the same SteamOS build.

Default profile: upstream-xrizer. driverkit-edup supports --dry-run, --fetch, --fetch-tools, --prepare, --build-monado and --deploy only.
driverkit-steamvr uses an external SteamVR/DriverKit installation; --dry-run only.
USAGE
}
die() { printf 'Error: %s\n' "$*" >&2; exit 2; }
if [[ $# == 1 && "$1" == --list-profiles ]]; then
    profile_list
    exit 0
fi
while (($#)); do
    case "$1" in
        --profile) (($# >= 2)) || die "--profile requires a value"; profile=$2; shift 2 ;;
        --jobs) (($# >= 2)) || die "--jobs requires a value"; jobs=$2; shift 2 ;;
        --dry-run|--fetch|--fetch-tools|--prepare|--build-monado|--build-xrizer|--deploy|--rollback)
            [[ -z "$action" ]] || die "choose exactly one action"
            action=$1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done
profile_select "$root" "$profile" || die "unknown profile: $profile"
if [[ -n "$jobs" && ! "$jobs" =~ ^[1-9][0-9]*$ ]]; then
    die "--jobs must be a positive integer"
fi
[[ -n "$action" ]] || die "choose --dry-run, --fetch, --fetch-tools, --prepare, --build-monado, --build-xrizer, --deploy, or --rollback"
if [[ "$PROFILE_IMPLEMENTATION" == driverkit-steamvr ]]; then
    [[ "$action" == --dry-run && -z "$jobs" ]] || die "driverkit-steamvr uses the official DriverKit installer and SteamVR; see docs/steamvr.md (only --dry-run is supported)"
    printf 'Profile: %s (DEVELOPMENT; hardware verification pending)\nRuntime: SteamVR + native PSVR2-DriverKit SteamVR driver\nGame: stock OpenVR (no ED-UP, no xrizer)\nDefault SteamVR directory: %s\nSetup: docs/steamvr.md\nNo changes made.\n' "$PROFILE_ID" "$STEAMVR_DIR"
    exit 0
fi
# Dry runs only describe the selected profile. All real stages dispatch here.
if [[ "$action" != --dry-run ]]; then
    case "$PROFILE_IMPLEMENTATION" in
        upstream-xrizer) [[ "$action" != --fetch-tools ]] || die "--fetch-tools is DriverKit-only" ;;
        driverkit-edup)
            case "$action" in
                --fetch|--fetch-tools|--prepare|--build-monado|--deploy) ;;
                *) die "profile $PROFILE_ID supports only --dry-run, --fetch, --fetch-tools, --prepare, --build-monado and --deploy at this stage" ;;
            esac ;;
        *) die "unsupported profile implementation" ;;
    esac
    [[ -z "$jobs" || "$action" == --build-monado || "$action" == --build-xrizer ]] || die "--jobs applies only to --dry-run or a build action"
    ((EUID != 0)) || die "run install.sh as your normal user, not root"
    case "$action" in
        --fetch) exec "$root/scripts/fetch-sources.sh" "$PROFILE_ID" ;;
        --fetch-tools) exec "$root/scripts/fetch-tools.sh" ;;
        --build-monado) exec "$root/scripts/build-monado.sh" "$jobs" "$PROFILE_ID" ;;
        --build-xrizer) exec "$root/scripts/build-xrizer.sh" "$jobs" ;;
        --deploy) exec "$root/scripts/deploy-runtime.sh" "$PROFILE_ID" ;;
        --rollback) exec /usr/bin/bash "$root/scripts/rollback-runtime.sh" ;;
        --prepare)
            echo "Preparing a separate root-owned build environment under $BUILD_ROOT_PARENT."
            echo "This downloads packages and needs sudo. Your host packages and existing VR runtime will not be replaced."
            exec sudo /usr/bin/unshare --mount --propagation private /usr/bin/bash "$root/scripts/prepare-build-root.sh" "$PROFILE_ID" ;;
    esac
fi
if [[ "$PROFILE_IMPLEMENTATION" == driverkit-edup ]]; then
    printf 'Profile: %s (DEVELOPMENT, fetch, prepare, build and deploy Monado)\nMonado: %s @ %s\nSource: %s\nRelease: %s\nBridge: %s\nPassthrough: %s\nAudio: %s\nTarget: %s\nBuild workspace: build/%s\nBuild roots: %s\nLog namespace: %s\nBuild jobs: %s\nNo changes made.\n' \
        "$PROFILE_ID" "$MONADO_VARIANT" "$MONADO_REV" "$MONADO_URL" "$DRIVERKIT_TAG" "$VR_BRIDGE" "$PASSTHROUGH" "$AUDIO" "$INSTALL_PREFIX" "$WORKSPACE_SUBDIR" "$BUILD_ROOT_PARENT" "$LOG_SUBDIR" "${jobs:-$BUILD_JOBS}"
    exit 0
fi
printf 'Profile: %s (verified on reference hardware; fetch, preparation, compilation, deployment and rollback implemented)\n' "$PROFILE_ID"
printf 'Monado: %s @ %s\nBridge: %s @ %s\nPassthrough: %s\nAudio: %s\nTarget: %s\n' \
    "$MONADO_VARIANT" "$MONADO_REV" "$VR_BRIDGE" "$XRIZER_REV" "$PASSTHROUGH" "$AUDIO" "$INSTALL_PREFIX"
printf 'Build workspace: build/%s\nBuild roots: %s\nLog namespace: %s\n' \
    "$WORKSPACE_SUBDIR" "$BUILD_ROOT_PARENT" "$LOG_SUBDIR"
printf 'Build jobs: %s\nDisplay mode index: %s (89.91 Hz on reference hardware)\nRender scale: %s%%\nCompute: %s\n' \
    "${jobs:-$BUILD_JOBS}" "$DISPLAY_MODE" "$RENDER_SCALE" "$COMPUTE"
cat <<'PLAN'
Planned stages:
  1. Fetch pinned upstream sources (--fetch).
  2. Detect SteamOS and bootstrap an isolated compatible build root (--prepare).
  3. Compile and stage pinned Monado (--build-monado).
     Compile and stage pinned xrizer (--build-xrizer).
  4. Assemble, deploy and verify the native runtime (--deploy).
  5. Test Elite and OpenXR with the standalone runtime.
No changes made.
PLAN
