# Tinycast for macOS Sequoia

This fork modifies [Tinycast 0.17.0](https://github.com/abue-ammar/tinycast/releases/tag/v0.17.0)
to run on macOS 15 Sequoia. The backport was first published on November 27, 2026.

Tinycast is a native SwiftUI and AppKit launcher with clipboard history, an inline
calculator, window management, and support for Raycast extensions.

## Build and run

The commands below were tested on an Apple silicon Mac with macOS 15.8.1 and Xcode 26.3.
They build the app from source using the Xcode project included in this repository.

```sh
git clone https://github.com/Lxvi101/tinycast-sequoia.git
cd tinycast-sequoia
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/Sequoia \
  CODE_SIGN_IDENTITY=- build
open "build/Sequoia/Build/Products/Debug/Tinycast Sequoia.app"
```

You can move the built app to your Applications folder. On first launch, finish onboarding
and use the Tinycast menu bar icon to open the launcher. See the
[development guide](docs/development.md) for build settings and code signing.

## Sequoia compatibility

- A flat, Raycast-style surface with one window blur, on every supported macOS.
- The app and its helpers target macOS 15. The launcher, calculator, and Settings were verified on
  macOS 15.8.1. This fork has been tested on Apple silicon.
- Apple's on-device language model and Tinycast's Translate action require macOS 26.
- This build has its own preferences and does not receive upstream automatic updates. iCloud Sync
  requires the upstream CloudKit signing configuration.

## Upstream and license

Tinycast is developed by [Abue Ammar and contributors](https://github.com/abue-ammar/tinycast).
Visit [tinycast.dev](https://tinycast.dev/) for the original project and its macOS 26 releases.

Tinycast is licensed under the [AGPL-3.0 license](LICENSE). See [NOTICE.md](NOTICE.md) for notices.
