# Profile-specific, fixed build configuration for the privileged mount helper.
# Source only; all source compilation itself is run without root privileges.
monado_build_select() {
    case "$1" in
        /home/steamos-native-vr/runtime/upstream-xrizer)
            build_profile=upstream-xrizer
            guest_source=/work/sources/monado
            profile_options=()
            exe_linker_flags=-Wl,--disable-new-dtags
            required_on=(XRT_FEATURE_SLAM)
            required_off=()
            ;;
        /home/steamos-native-vr/runtime/driverkit-edup)
            build_profile=driverkit-edup
            guest_source=/work/sources/driverkit/monado
            # Based on DriverKit v0.6 build-driver.sh's no-hand-tracking
            # configuration, keeping PS Sense and the full Ceres tracker.
            # This is standalone OpenXR, not DriverKit's SteamVR bundle.
            required_on=(
                XRT_BUILD_DRIVER_PSSENSE XRT_BUILD_DRIVER_SIMULATED
                XRT_HAVE_LIBUSB XRT_HAVE_BIGCERES XRT_MODULE_CONSTELLATION_TRACKING
                XRT_HAVE_JPEG XRT_FEATURE_OPENXR_OVERLAY
            )
            required_off=(
                XRT_HAVE_GST XRT_HAVE_SDL2 XRT_OPENCV_HIGHGUI
                XRT_FEATURE_DEBUG_GUI XRT_FEATURE_SLAM XRT_FEATURE_RENDERDOC
                XRT_HAVE_BLUETOOTH XRT_HAVE_HIDAPI XRT_HAVE_REALSENSE
                XRT_BUILD_DRIVER_EUROC XRT_FEATURE_RECOLOR_CAMERA
                XRT_HAVE_SYSTEM_CJSON XRT_HAVE_OPENCV XRT_HAVE_ONNXRUNTIME
                XRT_BUILD_DRIVER_HANDTRACKING XRT_FEATURE_OPENVR
            )
            profile_options=()
            # DriverKit v0.6 already documents the aux_tracking ->
            # aux_util_sink -> constellation archive cycle and fixes this
            # exact undefined symbol on GNU-toolchain Windows. Our minimal
            # Linux build (no SLAM/debug GUI/WMR) also exposes the cycle.
            # Pull the queue implementation in before static archive scan.
            # Scope the workaround to executables, not the IPC client .so.
            exe_linker_flags="-Wl,--disable-new-dtags -Wl,-u,u_sink_queue_create"
            local option
            for option in "${required_on[@]}"; do
                profile_options+=("-D$option:BOOL=ON")
            done
            for option in "${required_off[@]}"; do
                profile_options+=("-D$option:BOOL=OFF")
            done
            ;;
        *) return 1 ;;
    esac
}
