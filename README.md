# Notchcast

Notchcast is the launcher that ships with [XNotch](https://github.com/Lxvi101/XNotch): a fast,
native macOS launcher with clipboard history, an inline calculator, snippets, quicklinks, window
management, an emoji picker, AI commands, and support for Raycast extensions.

It runs on macOS 15 Sequoia and later, on Apple silicon.

## Install

Install it from XNotch: open XNotch's Settings, enable the **Notchcast** extension, and choose
**Install**. XNotch keeps Notchcast up to date; Notchcast never updates itself.

## Build from source

```sh
git clone https://github.com/Lxvi101/notchcast.git
cd notchcast
xcodegen generate
xcodebuild -project Notchcast.xcodeproj -scheme Notchcast -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/Release \
  CODE_SIGN_IDENTITY=- -jobs 4 build
open build/Release/Build/Products/Release/Notchcast.app
```

See the [development guide](docs/development.md) for signing and tests.

## Performance

Set `NOTCHCAST_PALETTE_BENCHMARK=/tmp/out.json` when
launching the app to time summoning, typing, arrow keys and Clipboard History on the real palette.
Add `NOTCHCAST_BENCHMARK_ONLY=type` (or `summon`, `arrow`, `clipboard`) to loop one scenario
for profiling with `sample`.

## License

Notchcast is a modified version of Tinycast by Abue Ammar, and like it is licensed under the
[AGPL-3.0](LICENSE). See [NOTICE.md](NOTICE.md).
