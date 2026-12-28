#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/session-audio.sh"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
card=alsa_card.pci-test
mock_card=$card
tv=alsa_output.pci-test.hdmi-stereo
headset=alsa_output.pci-test.hdmi-stereo-extra3
# Fake pactl state. No actual audio system is touched.
pactl() {
    case "$*" in
        'list cards')
            printf 'Card #1\n\tName: %s\n\tActive Profile: %s\n' "$mock_card" "$(cat "$tmp/profile")"
            cat <<'PORTS'
        Ports:
                hdmi-output-0: HDMI / DisplayPort (type: HDMI, priority: 5900, latency offset: 0 usec, available)
                        Properties:
                                device.product.name = "32S305"
                        Part of profile(s): output:hdmi-stereo, output:hdmi-surround
PORTS
            if [[ -e "$tmp/disconnected" ]]; then
                cat <<'PORTS'
                hdmi-output-3: HDMI / DisplayPort 4 (type: HDMI, priority: 5600, not available)
                        Part of profile(s): output:hdmi-stereo-extra3
PORTS
            else
                cat <<'PORTS'
                hdmi-output-3: HDMI / DisplayPort 4 (type: HDMI, priority: 5600, latency offset: 0 usec, availability group: Legacy 4, available)
                        Properties:
                                device.product.name = "PS VR2"
                        Part of profile(s): output:hdmi-stereo-extra3, output:hdmi-surround-extra3
PORTS
            fi
            if [[ -e "$tmp/ambiguous" ]]; then
                cat <<'PORTS'
Card #3
        Name: alsa_card.pci-other
        Ports:
                hdmi-output-0: HDMI / DisplayPort (type: HDMI, available)
                        Properties:
                                device.product.name = "PS VR2"
                        Part of profile(s): output:hdmi-stereo
PORTS
            fi
            cat <<'PORTS'
Card #2
        Name: alsa_card.usb-Sony_PlayStation__VR2-01
        Properties:
                device.product.name = "PlayStation®VR2"
        Ports:
                analog-input: Microphone (type: Mic, available)
                        Part of profile(s): input:mono-fallback
PORTS
            ;;
        'list short sinks')
            local profile
            profile=$(cat "$tmp/profile")
            printf '1\talsa_output.pci-test.%s\tPipeWire\n' "${profile#output:}" ;;
        'get-default-sink') cat "$tmp/default" ;;
        "set-card-profile $mock_card "*)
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
[[ "$(audio_discover)" == "$card"$'\t'output:hdmi-stereo-extra3 ]]
touch "$tmp/disconnected"
if audio_discover; then echo "Disconnected headset accepted" >&2; exit 1; fi
rm "$tmp/disconnected"
touch "$tmp/ambiguous"
if audio_discover; then echo "Ambiguous headset accepted" >&2; exit 1; else
    [[ $? == 2 ]]
fi
rm "$tmp/ambiguous"
audio_begin auto ''
[[ "$(cat "$tmp/profile")" == output:hdmi-stereo-extra3 ]]
[[ "$(cat "$tmp/default")" == "$headset" ]]
audio_restore
[[ "$(cat "$tmp/profile")" == output:hdmi-stereo ]]
[[ "$(cat "$tmp/default")" == "$tv" ]]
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
