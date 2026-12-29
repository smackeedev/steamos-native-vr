# ED-UP owns the game DLL transaction and settings. Never manually replace
# game DLLs here. A partial, flat or unknown installation is not safe to switch.
# Return stock, vr or unknown; never infer a complete install from a single DLL.
edup_state() {
    local game=$1 vr="$1/Openvr/win64" scope
    [[ -f "$game/EliteDangerous64.exe" && -f "$vr/openvr_api.dll" ]] || { echo unknown; return; }
    if [[ -f "$game/edup_profile.ini" ]]; then
        scope=$(sed -n 's/^[[:space:]]*scope[[:space:]]*=[[:space:]]*\([^[:space:]\r]*\)[[:space:]\r]*$/\1/p' "$game/edup_profile.ini")
        if [[ "$scope" == vr && -f "$game/d3d11.dll" && -f "$vr/openvr_api_orig.dll" &&
              -f "$vr/openxr_loader.dll" && -f "$vr/edup_openxr.ini" ]]; then
            echo vr
        else
            echo unknown
        fi
    elif [[ ! -e "$vr/openvr_api_orig.dll" && ! -e "$game/d3d11.dll" &&
            ! -e "$vr/edup_openxr.ini" && ! -e "$vr/openxr_loader.dll" ]]; then
        echo stock
    else
        echo unknown
    fi
}
edup_prepare() {
    local game=$1 expected=$2 launcher=$3 actual before after
    actual=$(edup_state "$game")
    if [[ "$actual" == "$expected" ]]; then
        printf 'ED-UP game state: %s\n' "$actual"
        return 0
    fi
    if [[ "$actual" == unknown ]]; then
        printf 'Unrecognized or partial ED-UP game state: %s. Inspect using ED-UP launcher; no files changed.\n' "$game" >&2
        return 1
    fi
    if [[ -z "$launcher" || ! -x "$launcher" ]]; then
        printf 'Game state is %s, but profile requires %s. Fetch the ED-UP tools with install.sh --profile driverkit-edup --fetch-tools, or pass --edup-launcher /absolute/path/ed-up-launcher.sh.\n' "$actual" "$expected" >&2
        return 1
    fi
    # Compare the original OpenVR DLL before and after each transaction.
    # This is a per-switch integrity check, not a fixed game-version checksum.
    local vr="$game/Openvr/win64"
    local -a args
    if [[ "$expected" == vr ]]; then
        before=$(sha256sum "$vr/openvr_api.dll") || return 1
        args=(--install --scope vr)
    else
        before=$(sha256sum "$vr/openvr_api_orig.dll") || return 1
        args=(--uninstall)
    fi
    echo "Switching ED-UP from $actual to $expected using its own installer (settings retained)..."
    "$launcher" --store steam --game-dir "$game" -- "${args[@]}" --dry-run || return 1
    "$launcher" --store steam --game-dir "$game" -- "${args[@]}" || return 1
    [[ "$(edup_state "$game")" == "$expected" ]] || {
        echo 'ED-UP state did not match the requested profile after the installer ran.' >&2; return 1;
    }
    if [[ "$expected" == vr ]]; then
        after=$(sha256sum "$vr/openvr_api_orig.dll") || return 1
    else
        after=$(sha256sum "$vr/openvr_api.dll") || return 1
    fi
    [[ "${before%% *}" == "${after%% *}" ]] || {
        echo 'Original OpenVR DLL checksum did not match; inspect ED-UP backups before launching.' >&2; return 1;
    }
    printf 'ED-UP game state: %s; original OpenVR DLL checksum verified.\n' "$expected"
}

# Official --update adopts a signed patch into the Proton prefix's cache;
# it does not touch the game's DLLs. Only call when explicitly requested.
edup_fetch_payload() {
    local game=$1 launcher=$2
    echo "Fetching current signed stable ED-UP payload using the official launcher..."
    "$launcher" --store steam --game-dir "$game" -- --update --channel stable
}
