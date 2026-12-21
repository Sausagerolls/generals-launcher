# Forward Base

An unofficial build of the *Command & Conquer: Generals – Zero Hour* engine for **Mac, iPhone, iPad and Android**, from one source tree.

It is based on the source code Electronic Arts released under the GPL v3. It is not affiliated with or endorsed by Electronic Arts.

**No game data is included.** You need your own copy of Zero Hour and the original Generals. The app does nothing without those files.

## Status

Work in progress. A platform is listed as working only after it has been built from this tree and run on real hardware.

| Platform | Builds from this tree | Tested on hardware |
|---|---|---|
| macOS (Apple silicon) | in progress | not yet |
| iPhone / iPad | in progress | not yet |
| Android (arm64) | in progress | not yet |

## Adding your game files

You need the contents of your Zero Hour folder, with `INIZH.big` at the top level, and the original Generals files in a folder inside it named `ZH_Generals`.

- **iPhone / iPad:** copy them into the app's folder with the Files app, or from a Mac in Finder under your device's Files tab.
- **Android:** open the app and pick the folder that holds your files.
- **Mac:** see `scripts/build/macos/`.

## Changes in this tree

- The iPhone and iPad app ships without game data and tells you which files are missing.
- Dependencies are built in release mode only.
- The upstream engine update channel is turned off, so the app never replaces its own engine.
- Prebuilt binaries and third-party installers were removed from the source tree.
- New name, icon and app identifiers.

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
