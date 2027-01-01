# Source from installer and launcher. Only explicitly supported profiles are allowed.
profile_resolve() {
    case "$1" in
        upstream-xrizer) printf '%s\n' upstream-xrizer ;;
        driverkit-steamvr) printf '%s\n' driverkit-steamvr ;;
        driverkit-edup) printf '%s\n' driverkit-edup ;;
        *) return 1 ;;
    esac
}

profile_list() {
    printf '%s\n' \
        'upstream-xrizer  verified on reference Steam Machine (upstream Monado + xrizer)' \
        'driverkit-edup   development (DriverKit Monado + ED-UP, optional WayVR passthrough)' \
        'driverkit-steamvr development (externally installed DriverKit + SteamVR, stock Elite)'
}

profile_select() {
    local repo=$1 canonical
    canonical=$(profile_resolve "$2") || return 1
    # shellcheck source=/dev/null
    source "$repo/profiles/$canonical.conf" || return 1
    [[ "$PROFILE_ID" == "$canonical" ]]
}

# All profiles may need the DriverKit tool when switching the shared game.
# Use a subshell so selecting its paths cannot overwrite the active profile.
managed_edup_launcher() (
    local repo=$1
    profile_select "$repo" driverkit-edup || return 1
    printf '%s\n' "$repo/build/$WORKSPACE_SUBDIR/tools/ed-up-launcher-linux-$EDUP_LAUNCHER_VERSION/ed-up-launcher.sh"
)
