#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/monado-build-config.sh"
source "$root/scripts/prepare-build-root.sh"
monado_build_select /home/steamos-native-vr/runtime/upstream-xrizer
[[ "$build_profile" == upstream-xrizer && "$guest_source" == /work/sources/monado ]]
[[ "$(build_root_parent "$build_profile")" == /home/steamos-native-vr/build-roots/upstream-xrizer ]]
[[ "${#profile_options[@]}" == 0 && "${required_on[*]}" == XRT_FEATURE_SLAM ]]
[[ "${#required_off[@]}" == 0 ]]
[[ "$exe_linker_flags" == -Wl,--disable-new-dtags ]]
monado_build_select /home/steamos-native-vr/runtime/driverkit-edup
[[ "$build_profile" == driverkit-edup && "$guest_source" == /work/sources/driverkit/monado ]]
[[ "$(build_root_parent "$build_profile")" == /home/steamos-native-vr/build-roots/driverkit-edup ]]
[[ "$exe_linker_flags" == "-Wl,--disable-new-dtags -Wl,-u,u_sink_queue_create" ]]
options=$(printf '%s\n' "${profile_options[@]}")
for name in XRT_BUILD_DRIVER_PSSENSE XRT_HAVE_BIGCERES XRT_MODULE_CONSTELLATION_TRACKING XRT_HAVE_JPEG XRT_FEATURE_OPENXR_OVERLAY; do
    grep -Fxq -- "-D$name:BOOL=ON" <<<"$options"
done
for name in XRT_HAVE_OPENCV XRT_HAVE_ONNXRUNTIME XRT_FEATURE_SLAM XRT_BUILD_DRIVER_HANDTRACKING XRT_FEATURE_OPENVR XRT_FEATURE_RECOLOR_CAMERA; do
    grep -Fxq -- "-D$name:BOOL=OFF" <<<"$options"
done
if monado_build_select /home/steamos-native-vr/runtime/anything-else; then
    echo 'Unexpected runtime prefix accepted' >&2; exit 1
fi
# Re-select the verified profile to ensure DriverKit flags cannot leak.
monado_build_select /home/steamos-native-vr/runtime/upstream-xrizer
[[ "${#profile_options[@]}" == 0 && "${required_on[*]}" == XRT_FEATURE_SLAM && "${#required_off[@]}" == 0 ]]
[[ "$exe_linker_flags" == -Wl,--disable-new-dtags ]]
echo 'Monado profile build configuration tests passed (no sudo).'
