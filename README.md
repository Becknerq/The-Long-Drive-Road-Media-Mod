# The Long Drive Road Media Mod

Watch YouTube videos and livestreams on the TVs, and listen to internet radio
on the radios, in The Long Drive (Godot version), alone or with friends.

**Experimental.** Windows only. Not affiliated with The Long Drive, YouTube or
Google.

> **Before you use it:** "YouTube on model" and "Play for everyone" copy the
> picture of YouTube's embedded player onto the in-game TV. This may not be
> allowed by [YouTube's Terms of Service](https://www.youtube.com/static?template=terms),
> and you use it at your own risk. The mod does not download or save videos.
> "YouTube on TV" instead places the visible player over the TV screen; it has
> not been reviewed for YouTube policy compliance either.

## Install

You need:

- The Long Drive, Godot version
- [TLDWorkshop](https://github.com/TLDModding/Client/releases), used to install
  the Godot mod loader
- Microsoft [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/)
  (most Windows 10 and 11 PCs have it)

Steps:

1. Start the game once, then close it.
2. In TLDWorkshop, install the Godot mod loader and wait until it is **Ready**.
3. Download `RoadMedia-SharedPlayer.zip` from
   [Releases](https://github.com/Becknerq/The-Long-Drive-Road-Media-Mod/releases).
4. Press Windows+R, enter `%APPDATA%\TLD\mods`, and copy the ZIP there.
   **Do not unzip or rename it.**
5. Start the game and press **Ctrl+Shift+Y**. The Road Media window should open.

The mod loads through the mod loader, not the game's own **Mods** page, which
does not load scripts.

## Use

Load a TV, press Ctrl+Shift+Y and paste a YouTube link.

| To | Do this |
|---|---|
| Watch on the TV model | **Share selection**, then **YouTube on model** |
| Start together (host) | **Play for everyone** |
| Use the visible player over the TV | **Share selection**, then **YouTube on TV** |
| Play or pause the TV model | Ctrl+Shift+P |
| Use the visible player's controls | Ctrl+Shift+U |

For the TV buttons, enter `https://road-media-player.surge.sh` or your own
published copy of `hosted-player` in the address field. The **Test TV** and
**Test browser TV** buttons are developer tests.

Videos keep playing when you look away from the TV. The **TV volume** and
**Radio volume** sliders are separate, local to you and saved.

## Internet radio

Aim at an in-game radio and press **J**, or press Ctrl+Shift+Y and choose
**Browse internet radio**. Search by station name, or choose **World map** and
pick a pin. Then choose **Play here** (only you) or **Play for everyone**
(host only). Turn on a radio nearby: the sound follows its power, volume and
distance.

- **Stop here** affects only you; **Stop shared** is host-only.
- The map shows up to 1,000 popular stations with known locations, and some
  locations are approximate.
- Some stations are offline or use formats that cannot be played.

In multiplayer everyone needs the same ZIP and a loaded TV, and only the host
chooses the video. With **Play for everyone**, other players do not need to
press anything; those without a saved address use
`https://road-media-player.surge.sh`.

## Known limits

- Pause and stop affect only your own TV.
- Ads can differ between players and put them out of step.
- To restart together, or include a late joiner, choose **Play for everyone**
  again.
- Some video owners block playback outside YouTube.
- The embedded browser used about 400 MB of memory in testing.
- It has not yet been tested between two separate PCs.

## Privacy

Playing a video connects your PC to Surge (the player page) and to YouTube,
under their privacy policies. The embedded browser keeps its cache and YouTube
site data in the game's user folder under `roadmedia`.

Internet radio connects you to [Radio Browser](https://www.radio-browser.info/)
and to the station's server. The world map also downloads MapLibre GL JS from
unpkg and map data from OpenFreeMap (OpenMapTiles, OpenStreetMap). All of
these receive your IP address.

## Verify your download

In PowerShell, in the folder with the ZIP:

```powershell
Get-FileHash .\RoadMedia-SharedPlayer.zip
```

The hash must match the SHA-256 value in the release notes. This shows the file
is the one published here; it is not a guarantee of safety. The source,
including the native library, is in this repository so you can review it.

## Build from source

You need Python, Rust and the Visual Studio C++ build tools. From the project
folder in PowerShell (the first command keeps your folder names out of the DLL):

```powershell
$env:CARGO_ENCODED_RUSTFLAGS = @('--remap-path-prefix', "$env:USERPROFILE=user", '--remap-path-prefix', "$PWD=roadmedia", '-C', 'link-arg=/PDBALTPATH:godot_wry.pdb') -join [char]0x1f
Set-Location native\godot-wry
cargo build --release --locked
cargo build --release --locked --features tv-capture-prototype --target-dir target\capture-prototype
Set-Location ..\..
python package.py --browser-tv
```

The release package is written to `dev-build\RoadMedia-SharedPlayer.zip`. A
rebuilt ZIP will not have the same hash as the published one. `python
package.py` builds a smaller package without the TV model features. Tests are
in `tests` and need Godot 4.

To publish your own player page, upload the contents of `hosted-player` to a
static host at a `surge.sh` address, replacing the address in `CNAME`.

## License

[MIT](LICENSE). Third-party code keeps its own license: see
[THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt).
