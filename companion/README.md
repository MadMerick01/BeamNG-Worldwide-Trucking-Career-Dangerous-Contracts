# Trucking Radio Lite (default)

See [player instructions](native/INSTALL.txt). Build with Python 3.12, `python -m pip install ziglang==0.14.1` and `python tools/build_radio.py`. The build verifies the pinned nlohmann/json header and runs the tuning tests on Linux with g++. Run `TruckingRadio.exe --self-test` on Windows to check Media Foundation initialization and offline controls. Test live stations and disconnects on a PC with audio before release.

The regular release includes the standalone native player for BeamMP and a combined ZIP for single player. The larger VLC fallback is available as a separate Cab Radio workflow artifact. Exit one player before starting the other.

## VLC fallback — Worldwide Trucking Cab Radio • Windows x64 preview

The optional tray player streams nearby stations directly to Windows. No web page, account, separate VLC install or administrator access is required. The browser radio remains available for local stations. Stop any browser station before using this one.

1. Install the matching trucking mod ZIP as usual. Keep the companion outside the mods folder.
2. Keep the extracted CabRadio folder in a permanent location and run CabRadio.exe there. This is an unsigned preview. Only run a build you trust.
3. In BeamNG, open **Dispatch → Radio → Enable cab radio**. The tray app connects automatically in either launch order. On the HUD, press power and use −/+ for volume. Allow a few seconds to tune.
4. Right-click the tray icon to enable **Start with Windows** for your user if desired. It is off by default. The app remembers no station history. The mod remembers visibility, Follow and volume, never power.

Expand the dash radio with ▼. The six keys select nearby stations, ordered by distance. The right knob and previous button cycle through up to 20 stations. Scan searches again and tunes the nearest. Follow refreshes the station when you are over 150 km away and the local list updates. Turn Follow off to keep listening while travelling. Paradise selects the fixed Radio Paradise stream. Failed local stations are skipped and Paradise is the fallback. Click the display for settings.

The companion polls the mod at 127.0.0.1 port 47170. While powered on, it looks up nearby stations via Radio Browser using your simulated truck coordinates rounded to three decimal places. Searches expand from 50 to 1,500 km and refresh after driving 25 km, at most once a minute unless you press Scan. Playback connects to third-party broadcasters, including some using unencrypted HTTP. If the game closes or stops answering, audio stops after a short timeout. The tray app waits for the next session. Switching off the shared Street View server also disables cab radio. On a stream error, cycle power to retry.

To remove, turn off Windows startup from the tray menu, select Exit and delete the extracted folder. In Dispatch choose **Turn off and hide**. Browser features share the local server. Stop Street View too if you want that server off.

## Development

Build on Windows with the .NET 10 SDK using `dotnet publish companion/CabRadio.csproj -c Release -o dist/CabRadio`. The GitHub Cab Radio workflow builds the self-contained player and runs `CabRadio.exe --self-test` using a generated WAV and measuring decoded audio levels in memory. It bundles the matching mod and player in one download. The test does not contact the station.

Before release, test live playback in BeamNG, adjust volume, close the game while playing, relaunch with the player open, and verify power stays off. Check disconnects, offline startup and the original browser player.

## Third-party software

LibVLCSharp 3.10.2 and VideoLAN.LibVLC.Windows 3.0.24 are separate dynamically loaded components under LGPL-2.1-or-later. See COPYING.LGPL-2.1, the package notices and upstream sources at https://code.videolan.org/videolan/LibVLCSharp and https://code.videolan.org/videolan/vlc . Their licences permit replacement and debugging of changes to the libraries. The .NET Windows runtime is distributed under its own terms at https://github.com/dotnet/runtime . Radio Paradise is an independent service. No station audio is distributed.
