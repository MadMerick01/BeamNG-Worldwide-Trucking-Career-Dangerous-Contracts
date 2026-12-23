# Worldwide Trucking Cab Radio • Windows x64 preview

The optional tray player streams Radio Paradise's main MP3 feed directly to Windows. No web page, account, separate VLC install or administrator access is required. The browser radio remains available for local stations and favourites. Stop any browser station before using this one.

1. Install the matching trucking mod ZIP as usual. Keep the companion outside the mods folder.
2. Extract the entire CabRadio-win-x64 archive into a permanent folder and run CabRadio.exe. This is an unsigned preview. Only run a build you trust.
3. In BeamNG, open **Dispatch → Radio → Enable cab radio**. The tray app connects automatically in either launch order. On the HUD, press power and use −/+ for volume. Allow a few seconds to tune.
4. Right-click the tray icon to enable **Start with Windows** for your user if desired. It is off by default. The app remembers no station history. The mod remembers visibility and volume, never power.

The player contacts only the mod at 127.0.0.1 port 47170 for controls. It sends playback status, receives power and volume, and never needs the truck location. Playback contacts the broadcaster when switched on and uses your internet connection. If the game closes or stops answering, audio stops after a short timeout. The tray app waits for the next session. Switching off the shared Street View server also disables cab radio. On a stream error, cycle power to retry.

To remove, turn off Windows startup from the tray menu, select Exit and delete the extracted folder. In Dispatch choose **Turn off and hide**. Browser features share the local server. Stop Street View too if you want that server off.

## Development

Build on Windows with the .NET 10 SDK using `dotnet publish companion/CabRadio.csproj -c Release -o dist/CabRadio`. The GitHub Cab Radio workflow builds the self-contained player and runs `CabRadio.exe --self-test` using a generated WAV and measuring decoded audio levels in memory. It also packages the matching mod for testing. The test does not contact the station.

Before release, test live playback in BeamNG, adjust volume, close the game while playing, relaunch with the player open, and verify power stays off. Check disconnects, offline startup and the original browser player.

## Third-party software

LibVLCSharp 3.10.2 and VideoLAN.LibVLC.Windows 3.0.24 are separate dynamically loaded components under LGPL-2.1-or-later. See COPYING.LGPL-2.1, the package notices and upstream sources at https://code.videolan.org/videolan/LibVLCSharp and https://code.videolan.org/videolan/vlc . Their licences permit replacement and debugging of changes to the libraries. The .NET Windows runtime is distributed under its own terms at https://github.com/dotnet/runtime . Radio Paradise is an independent service. No station audio is distributed.
