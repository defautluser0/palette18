# <img src="design/Palette18-icon.svg" width="36" height="36" align="absmiddle" alt=""> Palette18

[![iOS 15–17](https://img.shields.io/badge/iOS-15%E2%80%9317-555555?logo=apple&logoColor=white)](control)
[![Rootless jailbreak](https://img.shields.io/badge/jailbreak-rootless-555555)](Makefile)
[![MIT License](https://img.shields.io/badge/license-MIT-0075C2)](LICENSE)

Palette18 brings iOS 18’s Home Screen customization from iOS 15 to iOS 17, including iPadOS. It also comes with a few extras in Settings.

Tested on iPhone SE (1st generation, iOS 15.3.1), iPhone SE (2nd generation, iOS 16.5.1) and iPhone X (iOS 16.7.16).

![Home Screen styles across iOS and iPadOS](design/Palette18-appearances.svg)

## A bit more detail

The goal of the project is a 1:1 backport, or as close as possible. In Home Screen edit mode, the + button opens the iOS 18-style Edit menu with the **Customize** and **Edit Pages** options. Palette18 uses original iOS 18 artwork where available and recreates the color conversion Apple uses to generate dark and tinted icons. The icon style also shows up in Settings, the share sheet, and the app switcher.

## Installation

Add [repo.sayaome.moe](https://repo.sayaome.moe/) to Sileo or grab the `.deb` from the [latest release](https://github.com/sayaome/palette18/releases/latest).

Each push to `main` triggers a dev build. You can find it under **Artifacts** in the [CI run](https://github.com/sayaome/palette18/actions/workflows/ci.yml?query=branch%3Amain).

If something looks or feels off, [file an issue](https://github.com/sayaome/palette18/issues/new) – it'd help to know what happened, which device you're on, and which versions of iOS and Palette18 you're running.

## Building from source

On macOS with Theos and an iOS SDK that includes private framework stubs, run this from the project root to use the same ad hoc signing as CI.

```sh
make package TARGET_CODESIGN=/usr/bin/codesign TARGET_CODESIGN_FLAGS='--force --sign -'
```

The rootless `.deb` is written to `packages/`. The iOS 18 system icons are already included. If for any reason you need the icon extractor (and, of course, its lovely tests), see the [scripts README](scripts/README.md).

Use [RootHide Theos](https://github.com/roothide/theos) to build the RootHide package. Set `THEOS` to that checkout and pass `THEOS_PACKAGE_SCHEME=roothide` to `make package`. Run `make clean` before switching package schemes in the same build directory.

## Kudos

- **rllbe** for iOS 17 and RootHide support, along with bringing icon styles to notifications. ([#1](https://github.com/sayaome/palette18/pull/1))
- **defautluser0** for the Spanish localization. ([#7](https://github.com/sayaome/palette18/pull/7))

## License

Palette18’s source code is licensed under the [MIT License](LICENSE).

The bundled iOS icons and animations are Apple artwork. Third-party artwork belongs to its respective owners.
