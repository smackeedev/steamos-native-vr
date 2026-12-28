#!/usr/bin/env bash
# Explicit, separate source and isolated build-root stages.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
profile=base
action=''
jobs=''
usage() {
    cat <<'USAGE'
Usage: ./install.sh [--profile base|experimental] ACTION [--jobs N]

  --dry-run   Print the proposed configuration without making changes.
  --fetch     Fetch exact upstream source revisions (no sudo).
  --prepare   Bootstrap a separate SteamOS build root (requires sudo).
  --build-monado  Compile and stage Monado inside that root (requires sudo to mount).
  --build-xrizer  Compile and stage xrizer, adding Rust/Clang only to the build root.
  --deploy        Install and verify the standalone root-owned base runtime.
  --rollback      Atomically exchange base and base.known-good on the same SteamOS build.

Only the base profile supports build and deployment actions.
USAGE
}
die() { printf 'Error: %s\n' "$*" >&2; exit 2; }
while (($#)); do
    case "$1" in
        --profile) (($# >= 2)) || die "--profile requires a value"; profile=$2; shift 2 ;;
        --jobs) (($# >= 2)) || die "--jobs requires a value"; jobs=$2; shift 2 ;;
        --dry-run|--fetch|--prepare|--build-monado|--build-xrizer|--deploy|--rollback)
            [[ -z "$action" ]] || die "choose exactly one action"
            action=$1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
done
case "$profile" in base|experimental) ;; *) die "unknown profile: $profile" ;; esac
if [[ -n "$jobs" && ! "$jobs" =~ ^[1-9][0-9]*$ ]]; then
    die "--jobs must be a positive integer"
fi
[[ -n "$action" ]] || die "choose --dry-run, --fetch, --prepare, --build-monado, --build-xrizer, --deploy, or --rollback"
if [[ "$action" != --dry-run ]]; then
    [[ "$profile" == base ]] || die "the experimental profile is not implemented"
    [[ -z "$jobs" || "$action" == --build-monado || "$action" == --build-xrizer ]] || die "--jobs applies only to --dry-run or a build action"
    ((EUID != 0)) || die "run install.sh as your normal user, not root"
    case "$action" in
        --fetch) exec "$root/scripts/fetch-sources.sh" ;;
        --build-monado) exec "$root/scripts/build-monado.sh" "$jobs" ;;
        --build-xrizer) exec "$root/scripts/build-xrizer.sh" "$jobs" ;;
        --deploy) exec "$root/scripts/deploy-base.sh" ;;
        --rollback) exec /usr/bin/bash "$root/scripts/rollback-base.sh" ;;
        --prepare)
            echo "Preparing a separate root-owned build environment under /home/steamos-native-vr/build-roots."
            echo "This downloads packages and needs sudo. Your host packages and existing VR runtime will not be replaced."
            exec sudo /usr/bin/unshare --mount --propagation private /usr/bin/bash "$root/scripts/prepare-build-root.sh" ;;
    esac
fi
# shellcheck source=/dev/null
source "$root/profiles/$profile.conf"
if [[ "$profile" == experimental ]]; then
    printf 'Profile: experimental (PLANNED, not yet buildable)\nMonado: %s\nBridge: %s\nPassthrough: %s\nAudio: %s\nTarget: %s\n' \
        "$MONADO_VARIANT" "$VR_BRIDGE" "$PASSTHROUGH" "$AUDIO" "$INSTALL_PREFIX"
    exit 0
fi
printf 'Profile: base (reference configuration; fetch, preparation, compilation and deployment stages implemented)\n'
printf 'Monado: %s @ %s\nBridge: %s @ %s\nPassthrough: %s\nAudio: %s\nTarget: %s\n' \
    "$MONADO_VARIANT" "$MONADO_REV" "$VR_BRIDGE" "$XRIZER_REV" "$PASSTHROUGH" "$AUDIO" "$INSTALL_PREFIX"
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
