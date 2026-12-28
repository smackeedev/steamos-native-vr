# Source from installer and launcher. Only explicitly supported profiles are allowed.
profile_resolve() {
    case "$1" in
        upstream-xrizer|base) printf '%s\n' upstream-xrizer ;;
        driverkit-edup|experimental) printf '%s\n' driverkit-edup ;;
        *) return 1 ;;
    esac
}

profile_list() {
    printf '%s\n' \
        'upstream-xrizer  verified on reference Steam Machine (upstream Monado + xrizer)' \
        'driverkit-edup   development (DriverKit Monado + ED-UP; fetch, prepare, build and deploy Monado)' \
        'Legacy aliases: base = upstream-xrizer; experimental = driverkit-edup'
}

profile_select() {
    local repo=$1 canonical
    canonical=$(profile_resolve "$2") || return 1
    # shellcheck source=/dev/null
    source "$repo/profiles/$canonical.conf" || return 1
    [[ "$PROFILE_ID" == "$canonical" ]]
}
