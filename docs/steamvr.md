# SteamVR + PSVR2-DriverKit (development)

This is the stock Elite OpenVR baseline. Elite → Proton OpenVR client → Valve SteamVR compositor → DriverKit PSVR2 SteamVR driver. It neither starts standalone Monado nor uses xrizer or ED-UP.

The profile currently **reuses an externally installed SteamVR and DriverKit driver**, rather than building or deploying them. This avoids changing the existing isolated Monado deployments. It has mock-test coverage, but still needs verification on SteamOS hardware.

## 1. Prepare the driver outside this project

In Desktop Mode, close Elite, SteamVR and standalone Monado. Install SteamVR through Steam if it isn't already installed. Use the native Linux PSVR2-DriverKit app; see [installation](https://mkooner.github.io/PSVR2-DriverKit/installation/) and [SteamVR settings](https://mkooner.github.io/PSVR2-DriverKit/steamvr/).

First check whether the driver and SteamVR are already installed (read-only):

```bash
steamvr="$HOME/.local/share/Steam/steamapps/common/SteamVR"
ls -l "$steamvr/bin/linux64/"{vrserver,vrcompositor,vrclient.so,vrcompositor-launcher}
getcap "$steamvr/bin/linux64/vrcompositor-launcher"
find "$HOME/.local/share/PSVR2-DriverKit" -name driver_monado_psvr2.so -print 2>/dev/null
cat "${XDG_CONFIG_HOME:-$HOME/.config}/openvr/openvrpaths.vrpath" 2>/dev/null
```

If the DriverKit SteamVR driver has already been built, reuse it and register it through DriverKit if necessary. Record the exact DriverKit version or revision and the SteamVR version. The standalone DriverKit/ED-UP build deliberately disables the SteamVR plugin; it is not a substitute for this driver.

If the native SteamVR driver is missing, stop at this preflight. The official app can build it, but its dependency installation and implicit OpenXR layer registration may change the host/system configuration used by our reference profiles. Do not run the upstream dependency installer on the SteamOS host, or disable read-only protection. Provisioning a pinned, isolated SteamVR plugin build is a separate stage not yet implemented by this profile.

With SteamVR closed, configure DriverKit:

- Refresh rate: 90 Hz.
- **Direct Mode: Off.** This is DriverKit's option for using its own compositor inside SteamVR; leave it off to test Valve's compositor.
- GPU queue: High Priority (optional official privileged action; restart SteamVR). This enables async reprojection on supported GPUs.
- Hand tracking: Off if not needed; WayVR autostart off. Room View can be enabled separately.

Start SteamVR using DriverKit or Steam once the correct driver is registered. Verify the headset is recognized by the DriverKit driver and that tracked stereo output is working before continuing. If not, stop here rather than trying to launch the game. The launcher checks process presence, not HMD readiness or the active DriverKit version.

## 2. Configure Elite

From this repository checkout:

```bash
./install.sh --profile driverkit-steamvr --dry-run
./scripts/launch-elite.sh --print-steam-options
```

Copy the second command's output into Elite's Steam Properties → General → Launch Options (save the prior options first). It is identical for all profiles. If switching from ED-UP, the project uses the official ED-UP launcher to restore stock DLLs and retain settings. Run the following only if the launcher reports that the required ED-UP tools are missing:

```bash
./install.sh --profile driverkit-edup --fetch-tools
```

The native SteamVR profile uses the same shared lock, ED-UP state checks and optional headset audio as standalone profiles. It selects SteamVR explicitly through the per-game Proton wrapper; it does not change the system OpenXR default or rewrite the global OpenVR registry itself.

## 3. Run

With SteamVR already running and the headset ready:

```bash
./scripts/launch-elite.sh --profile driverkit-steamvr
```

Optional: add `--headset-audio auto`, or let SteamVR manage audio. If SteamVR is on another Steam library, add `--steamvr-dir "/absolute/path/to/SteamVR"`.

When Elite exits, the launcher leaves SteamVR running. Close SteamVR before launching either standalone Monado profile. No reinstall is required to switch back.

## 4. First benchmark

Keep Proton and Elite's settings constant across profiles. In SteamVR use 90 Hz, disable SteamVR Home and start with manual resolution near 2400 × 2400 per eye if practical. Set Elite to VR Low, HMD quality 1.0, antialiasing off. Record actual per-eye dimensions (not percentages), GPU/CPU frame times, dropped/reprojected frames and head movement smoothness. Compare cockpit text and distant stars. At 90 Hz the frame budget is 11.1 ms.

The launcher records the selected runtime and exit status under `${XDG_STATE_HOME:-$HOME/.local/state}/steamos-native-vr/driverkit-steamvr/session.log`. For driver/compositor troubleshooting use SteamVR's logs (typically `~/.local/share/Steam/logs/vrserver.txt` and `vrcompositor.txt`) and DriverKit's logs. Check SteamVR's frame timing display for reprojection; the DXVK HUD is an application-side measurement, not a headset frame-delivery counter.

If the build fails or SteamVR cannot display tracking, avoid changing the verified Monado installation. Capture DriverKit version, SteamVR version, errors and logs first.
