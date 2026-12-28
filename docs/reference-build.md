# Base installation reference

This records the successful manual setup, rather than asserting that a clean
install has been independently reproduced. Keep these pins until a later
revision has passed a controlled comparison.

## Reference host

| Item | Observed |
| --- | --- |
| OS | SteamOS 3.9.8 stable, build 20261208.2 |
| Kernel | 7.2.15-valve1-nofrl-1-neptune-72-g904927b2f2ed |
| glibc | 2.43+r37+gfdf10644d6ee-1 |
| gcc-libs | 16.1.1+r346+g4e03491b401d-4 |
| mesa | 26.1.2.221562.radeonsi_26.1.2-2.1 |
| vulkan-radeon | 26.2.0_devel.222162.steamos_26.05.21.2-1 |
| Headset | Sony PSVR2, native Monado PSVR2 driver |
| Game | Elite Dangerous, Proton 11.0-3 (tested) |
| Runtime install | /var/lib/monado-native |
| GPU | AMD discrete Steam Machine GPU |

The repository pins Monado at
`f00d9558bf51ad70ca84664b0b48434ace83becf` and xrizer at
`d01051e67d75a6a302ef4dbb12c15477c330fa60`. The confirmed upstream origins are
[Monado](https://gitlab.freedesktop.org/monado/monado.git) and
[xrizer](https://github.com/Supreeeme/xrizer). Both reference checkouts
reported no local changes. The manual Monado checkout was cloned from
the local Envision source tree; the automated fetch uses its upstream
origin directly. The xrizer binary used in the reference was built
by Envision; an independent xrizer build is not yet validated.

## Build approach

The original rolling Arch Distrobox build required newer glibc symbols than
the SteamOS host exposed. It also ran in a private user namespace, and the
Vulkan compositor did not obtain REALTIME GPU priority. A host-native
Monado binary built against compatible SteamOS packages did acquire it.

- Bootstrap a separate root using Valve's matching repositories, not generic
  rolling Arch packages. Never upgrade the host using Arch repositories.
- Reference repositories: `jupiter-3.9`, `holo-3.9`, `core-3.9`,
  `extra-3.9`, `multilib-3.9`, from the host's mirrorlist.
- The reference used `pacstrap` and `arch-chroot` with an isolated package
  database and keyring. Do not disable signature checks. The build root
  ownership and mount points matter; root-owned directories avoid the unsafe
  path transition warnings seen during early bootstrap testing. The first
  automated bootstrap filled the 230 MiB /var partition during package
  downloads. Create subsequent build roots under the root-owned
  /home/steamos-native-vr/build-roots directory on the larger home volume.
  New installed runtimes are planned for /home/steamos-native-vr/runtime/
  rather than /var. Verify the volume permits file capabilities before
  deploying, and keep every privileged runtime/library directory root-owned.
- The exact explicit package list observed with `pacman -Qqe` in the
  reference build root was:

  ```text
  base base-devel ceres-solver cmake eigen git glslang hidapi holo-keyring
  libdrm libglvnd libjpeg-turbo libx11 libxcb libxrandr mesa ninja opencv
  qt6-base sdl2-compat shaderc vulkan-headers vulkan-icd-loader wayland
  wayland-protocols
  ```

  The reference selected the `jupiter-3.9/pipewire-jack` provider; the
  preparation script explicitly selects that provider from the matching
  Jupiter repository. Dependencies such as libusb and Python are resolved
  by pacman. This is an explicit package list, not an exact version lock.
  The preparation stage records the fully resolved package versions and
  verifies glibc and gcc-libs against the host. Compiler dependencies
  specific to xrizer are added only when building xrizer (Rust and Clang).
  Both automated compilation stages completed on the reference Steam Machine.

- Qt6 was required because the installed OpenCV HighGUI library depended on
  Qt6 libraries that were initially missing.
- Build as an unprivileged user inside the isolated root. Stage installation
  before deploying; record source revisions, package versions and build logs.

### Intended CMake settings

The reference build used Release, no tests, six parallel build jobs, and the
following principal switches. Derived CMake options need not all be forced:
verify the resulting cache instead. For a new profile the install prefix and
RPATH must match that profile's final path.

```text
-DBUILD_TESTING=OFF
-DCMAKE_BUILD_TYPE=Release
-DCMAKE_INSTALL_PREFIX=/var/lib/monado-native
-DCMAKE_INSTALL_RPATH=/var/lib/monado-native/lib
-DCMAKE_EXE_LINKER_FLAGS=-Wl,--disable-new-dtags
-DXRT_BUILD_DRIVER_PSVR2=ON
-DXRT_BUILD_DRIVER_STEAMVR_LIGHTHOUSE=OFF
-DXRT_BUILD_DRIVER_WMR=OFF
-DXRT_HAVE_VULKAN=ON
-DXRT_HAVE_WAYLAND_DIRECT=ON
-DXRT_FEATURE_OPENXR=ON
-DXRT_FEATURE_SERVICE=ON
-DXRT_FEATURE_SERVICE_SYSTEMD=OFF
-DXRT_INSTALL_SYSTEMD_UNIT_FILES=OFF
-DXRT_FEATURE_STEAMVR_PLUGIN=OFF
```

The manual build also passed `-DXRT_MODULE_MERCURY_HANDTRACKING=OFF`; the
cache recorded this as UNINITIALIZED rather than BOOL. Do not assume it is
a recognized switch at the pinned revision; investigate before using it
in the automated build.

Observed cache values include PS Sense ON, SLAM ON, OpenVR ON,
constellation tracking ON, debug GUI ON, client debug GUI OFF,
OpenCV ON, BigCeres ON, Vulkan ON, Wayland Direct ON,
OpenXR FB passthrough OFF, relative runtime manifest paths ON, and active
runtime installation OFF. Other drivers mostly remained at upstream defaults.

### Runtime packaging and verification

The reference Monado executable used DT_RPATH to load supplemental libraries
from its root-owned install directory, with the rest supplied by SteamOS.
These additional SONAMEs had to be copied from the compatible build root:

```text
libceres.so.4
libglog.so.2
libgflags.so.2.2
libcholmod.so.5
libspqr.so.4
libamd.so.3
libcolamd.so.3
libcamd.so.3
libccolamd.so.3
libsuitesparseconfig.so.7
```

This list must be verified on a new SteamOS version. Do not bundle glibc,
Mesa, RADV, or the system Vulkan loader merely to satisfy an ldd check.
Check `ldd -r` for missing libraries, undefined symbols, or version errors
on the trusted built executable and OpenXR runtime. The reference manifest
was `share/openxr/1/openxr_monado.json`, with relative library paths back
to the installed `lib` directory.

Before granting CAP_SYS_NICE to the service, ensure that the executable,
its library search directories, and every parent of the runtime prefix are
root-owned and not writable by unprivileged users. Never apply file
capabilities to an executable in a user-writable installation tree. Do
not run Monado as root or use arbitrary passwordless sudo. The older
container-specific prlimit workaround is not part of the native design.

The privileged deployment stage must be explicit and separate from building
unprivileged source code. Keep the existing install intact for rollback.
Retain the build manifest and recheck compatibility after SteamOS updates;
a rebuild may be needed. Do not silently upgrade host packages.

## Runtime tuning

The actual service startup used:

```bash
XRT_COMPOSITOR_COMPUTE=1
XRT_COMPOSITOR_DESIRED_MODE=2
XRT_COMPOSITOR_SCALE_PERCENTAGE=130
XRT_COMPOSITOR_LOG=info
U_PACING_APP_USE_MIN_FRAME_PERIOD=1
```

90 Hz was verified on the reference system at display mode index 2.
The render scale is not the panel's physical pixel resolution. Custom
4 ms pacing experiments caused jitter and are intentionally excluded.
The headset's underlying tracking must also work in a minimal OpenXR
application before interpreting game-performance results.

Successful runtime logs showed:

```text
Created device and COMPUTE queue with VK_QUEUE_GLOBAL_PRIORITY_REALTIME_EXT.
Raised priority of thread 'VBlank Events' to policy: 'SCHED_FIFO', priority: '99'
Raised priority of thread 'Multi Client Module' to policy: 'SCHED_FIFO', priority: '99'
```

The FIFO in the launcher keeps stdin open and epoll-compatible. Redirecting
stdin from /dev/null caused the service to fail during IPC initialization.
The script identifies Elite by the full command line, not the truncated
15-character Linux process name.

## Acceptance checks for an independent installation

1. Verify all native runtime library dependencies on the SteamOS host.
2. Test a minimal OpenXR scene with stable head tracking.
3. Confirm REALTIME Vulkan priority and the expected real-time threads.
4. Start Elite using xrizer with SteamVR closed and ED-UP uninstalled.
5. Verify cockpit clarity, head tracking and frame timing in both a station
   and deep space; record compositor warnings alongside GPU load.
6. Exit the game; confirm the launcher stops only its own Monado.
7. Reboot and repeat without starting Envision or Distrobox.

The manual native build felt smooth, including improved cockpit readability,
and still had occasional missed frames and station-specific frame drops.
This is not a controlled benchmark or a promise of 90 FPS everywhere.
