# Generals Launcher

A Mac app that puts *Command & Conquer: Generals* and its expansion *Zero Hour* on your **iPhone, iPad, Android device or Mac**, using your own game files.

It is an unofficial project, based on the source code Electronic Arts released under the GPL v3. It is not affiliated with or endorsed by Electronic Arts.

**No game data is included.** You need your own copy of the game. Zero Hour also needs the original Generals files.

## How to use it

1. Open Generals Launcher on an Apple silicon Mac (macOS 15 or later).
2. Choose the folder that holds your game files. The launcher finds both games inside it.
3. Pick Generals, Zero Hour or both, and where to install them.
4. Press **Install Missing Tools** if anything in the list is red.
5. Press **Build and Install**. The launcher builds the game, installs it and copies your files to the device.

For the Mac itself, pick **This Mac** and press **Build and Install**. That needs no tools: it makes self-contained apps in Applications with your game files inside.

**Saved games** can sync between iPhone, iPad and Mac through iCloud. This needs a paid Apple developer account. Xcode creates the iCloud container `iCloud.<your app ID>`; Apple does not let you delete it later. Use the same app ID for all your devices. With a free account the games are built without syncing. On the Mac, choose Allow when macOS asks whether the game may access the folder; saves do not sync until you do.

| Target | What you need |
|---|---|
| Mac | Nothing else |
| iPhone / iPad | Xcode, an Apple developer account signed in to Xcode, Developer Mode on the device, iOS 16.3 or later |
| Android | USB debugging on the device, Android 9 or later, arm64 |

The tools and builds take up to about 40 GB. The work folder can be on an external APFS drive (Launcher > Settings).

## From the command line

The launcher runs `scripts/launcher/gx.sh`, which works the same from a terminal:

```
scripts/launcher/gx.sh doctor ios          # list missing tools
scripts/launcher/gx.sh fix vulkan          # install one of them
scripts/launcher/gx.sh build mac           # build the launcher with both games in it
scripts/launcher/gx.sh build ios zerohour
```

## Status

Work in progress. A platform is listed as working only after it has been built from this tree and run on real hardware.

| Platform | Generals | Zero Hour |
|---|---|---|
| macOS (Apple silicon) | starts | starts |
| iPhone / iPad | starts on iPad mini 6 | runs on iPad mini 6 |
| Android (arm64) | builds, not tested | builds, not tested |

## Changes in this tree

- The iPhone and iPad app ships without game data and tells you which files are missing.
- Dependencies are built in release mode only.
- The upstream engine update channel is turned off, so the app never replaces its own engine.
- Prebuilt binaries and third-party installers were removed from the source tree.
- The original Generals also runs on iPhone and iPad.
- Touch input and resolution fixes for iPhone and iPad.
- The launcher, and new names, icons and app identifiers.

## Credits

This project adds a small amount of work on top of a long chain:

- Westwood Studios and EA Pacific made the game; Electronic Arts released the source.
- [TheSuperHackers/GeneralsGameCode](https://github.com/TheSuperHackers/GeneralsGameCode): community mainline
- [Fighter19/CnC_Generals_Zero_Hour](https://github.com/Fighter19/CnC_Generals_Zero_Hour): the original Unix port
- [fbraz3/GeneralsX](https://github.com/fbraz3/GeneralsX): macOS and Linux port
- [ammaarreshi/Generals-Mac-iOS-iPad](https://github.com/ammaarreshi/Generals-Mac-iOS-iPad): iPhone and iPad port
- [MYSOREZ/GeneralsZH-Android-Port](https://github.com/MYSOREZ/GeneralsZH-Android-Port): Android port, and the direct base of this tree (commit `aeaaf33727eef5e4ba4ab11ccc9a3f7a75867a7e`)
- DXVK, MoltenVK, SDL, OpenAL Soft, FFmpeg and the Liberation fonts

The upstream README is kept in [docs/upstream](docs/upstream/README-android-port.md).

## License

GPL v3 with EA's additional terms. See [LICENSE.md](LICENSE.md). Game data and trademarks belong to Electronic Arts and are not covered by it.
