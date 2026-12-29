# User-session audio routing; source from launch-elite.sh (never sudo).
audio_saved_profile=''
audio_saved_default=''
audio_target_card=''
audio_target_profile=''
audio_target_sink=''

audio_profile() {
    LC_ALL=C pactl list cards | awk -v card="$1" '
        $1 == "Name:" { selected = ($2 == card) }
        selected && $1 == "Active" && $2 == "Profile:" { result = $3 }
        END { if (result == "") exit 1; print result }
    '
}

audio_has_sink() {
    pactl list short sinks | awk -v sink="$1" '
        $2 == sink { found = 1 }
        END { exit !found }
    '
}

# Match the active DisplayPort port by its EDID product name as exposed by
# PipeWire/PulseAudio. Use the associated stereo profile, not port numbering.
# Exit 1 for no match, 2 for an ambiguous match; never change audio here.
audio_discover() {
    LC_ALL=C pactl list cards | awk '
        $1 == "Name:" { card = $2; port = 0; named = 0 }
        $1 ~ /^hdmi-output-[0-9]+:$/ {
            port = ($0 ~ /, available\)$/)
            named = 0
        }
        port && $1 == "device.product.name" {
            named = ($0 ~ /device\.product\.name[[:space:]]*=[[:space:]]*"PS VR2"[[:space:]]*$/)
        }
        /^[[:space:]]*Part of profile\(s\):/ {
            if (port && named && card ~ /^alsa_card\./) {
                for (i = 4; i <= NF; i++) {
                    profile = $i
                    sub(/,$/, "", profile)
                    if (profile ~ /^output:hdmi-stereo(-extra[0-9]+)?$/) {
                        count++
                        result = card "\t" profile
                    }
                }
            }
            port = 0
            named = 0
        }
        END {
            if (count == 0) exit 1
            if (count != 1) exit 2
            print result
        }
    '
}

audio_wait_for_headset() {
    local result status i
    # The GPU audio port may appear a little after Monado starts.
    for ((i=0; i<10; i++)); do
        if result=$(audio_discover); then
            printf '%s\n' "$result"
            return 0
        else
            status=$?
            if (( status == 2 )); then
                echo "Multiple PS VR2 stereo profiles detected; specify CARD and PROFILE explicitly." >&2
                return 1
            fi
        fi
        sleep 1
    done
    echo "No available PS VR2 DisplayPort stereo profile detected; use explicit CARD and PROFILE if needed." >&2
    return 1
}

audio_begin() {
    local card=$1 profile=$2 old_profile old_default sink i detected
    command -v pactl >/dev/null || { echo "Headset audio requires pactl." >&2; return 1; }
    if [[ "$card" == auto ]]; then
        detected=$(audio_wait_for_headset) || return 1
        IFS=$'\t' read -r card profile <<< "$detected"
        echo "Detected PS VR2 audio: $card $profile"
    fi
    [[ "$card" == alsa_card.* && "$profile" =~ ^output:hdmi-stereo(-extra[0-9]+)?$ ]] ||
        { echo "Headset audio requires an ALSA card and HDMI stereo profile." >&2; return 1; }
    old_profile=$(audio_profile "$card") ||
        { echo "Could not find audio card: $card" >&2; return 1; }
    old_default=$(pactl get-default-sink) ||
        { echo "Could not identify the previous default audio sink." >&2; return 1; }
    sink="alsa_output.${card#alsa_card.}.${profile#output:}"
    # Save the state before changing anything, so partial failures can roll back.
    audio_saved_profile=$old_profile
    audio_saved_default=$old_default
    audio_target_card=$card
    audio_target_profile=$profile
    audio_target_sink=$sink
    if [[ "$old_profile" != "$profile" ]]; then
        pactl set-card-profile "$card" "$profile" || return 1
    fi
    for ((i=0; i<30; i++)); do
        audio_has_sink "$sink" && break
        sleep 0.2
    done
    audio_has_sink "$sink" ||
        { echo "Selected audio profile did not expose the expected sink: $sink" >&2; return 1; }
    pactl set-default-sink "$sink" || return 1
    echo "Headset audio selected: $sink"
}

# Restore the saved profile and sink when possible, but do not override a
# different card profile deliberately selected while the game was running.
audio_restore() {
    [[ -n "$audio_target_card" ]] || return 0
    local current i
    current=$(audio_profile "$audio_target_card") || {
        echo "Warning: audio card disappeared; restore its prior profile manually: $audio_saved_profile" >&2
        return 0
    }
    if [[ "$current" != "$audio_target_profile" && "$current" != "$audio_saved_profile" ]]; then
        echo "Audio profile changed during the session; leaving user selection intact."
        return 0
    fi
    if [[ "$current" == "$audio_target_profile" && "$audio_saved_profile" != "$audio_target_profile" ]]; then
        if ! pactl set-card-profile "$audio_target_card" "$audio_saved_profile"; then
            echo "Warning: could not restore audio profile: $audio_saved_profile" >&2
            return 0
        fi
    fi
    if [[ -n "$audio_saved_default" ]]; then
        for ((i=0; i<30; i++)); do
            audio_has_sink "$audio_saved_default" && break
            sleep 0.2
        done
        if audio_has_sink "$audio_saved_default"; then
            pactl set-default-sink "$audio_saved_default" ||
                echo "Warning: could not restore default audio sink: $audio_saved_default" >&2
        else
            echo "Warning: previous audio sink is no longer available: $audio_saved_default" >&2
        fi
    fi
    echo "Headset audio session ended."
}
