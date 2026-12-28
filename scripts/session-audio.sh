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

audio_begin() {
    local card=$1 profile=$2 old_profile old_default sink i
    [[ "$card" == alsa_card.* && "$profile" =~ ^output:hdmi-stereo(-extra[0-9]+)?$ ]] ||
        { echo "Headset audio requires an ALSA card and HDMI stereo profile." >&2; return 1; }
    command -v pactl >/dev/null || { echo "Headset audio requires pactl." >&2; return 1; }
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
