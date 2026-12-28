#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/session-audio.sh"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
card=alsa_card.pci-test
tv=alsa_output.pci-test.hdmi-stereo
headset=alsa_output.pci-test.hdmi-stereo-extra3
# Fake pactl state. No actual audio system is touched.
pactl() {
    case "$*" in
        'list cards')
            printf 'Card #1\n\tName: %s\n\tActive Profile: %s\n' "$card" "$(cat "$tmp/profile")" ;;
        'list short sinks')
            local profile
            profile=$(cat "$tmp/profile")
            printf '1\talsa_output.pci-test.%s\tPipeWire\n' "${profile#output:}" ;;
        'get-default-sink') cat "$tmp/default" ;;
        "set-card-profile $card "*)
            printf '%s\n' "$3" > "$tmp/profile" ;;
        'set-default-sink '*)
            if [[ "$2" == "$headset" && -e "$tmp/fail" ]]; then return 1; fi
            printf '%s\n' "$2" > "$tmp/default" ;;
        *) echo "Unexpected mock call: $*" >&2; return 1 ;;
    esac
}
reset_state() {
    printf 'output:hdmi-stereo\n' > "$tmp/profile"
    printf '%s\n' "$tv" > "$tmp/default"
}
reset_state
audio_begin "$card" output:hdmi-stereo-extra3
[[ "$(cat "$tmp/profile")" == output:hdmi-stereo-extra3 ]]
[[ "$(cat "$tmp/default")" == "$headset" ]]
audio_restore
[[ "$(cat "$tmp/profile")" == output:hdmi-stereo ]]
[[ "$(cat "$tmp/default")" == "$tv" ]]
# If setting default fails after switching the card, restore on cleanup.
reset_state
touch "$tmp/fail"
if audio_begin "$card" output:hdmi-stereo-extra3; then
    echo "Unexpected success after default-sink failure" >&2; exit 1
fi
audio_restore
[[ "$(cat "$tmp/profile")" == output:hdmi-stereo ]]
[[ "$(cat "$tmp/default")" == "$tv" ]]
rm "$tmp/fail"
# Preserve a manually selected different profile rather than forcing a rollback.
audio_begin "$card" output:hdmi-stereo-extra3
printf 'output:hdmi-stereo-extra1\n' > "$tmp/profile"
audio_restore
[[ "$(cat "$tmp/profile")" == output:hdmi-stereo-extra1 ]]
echo "Session audio mock checks passed (no sound device required)."
