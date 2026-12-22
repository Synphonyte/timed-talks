# Timed Talks

An iPhone, iPad and Mac app for writing and timing talks, written in Swift with SwiftUI.

## Requirements

- Xcode 27 or newer
- iOS 27.0 or macOS 27.0, or newer

## Getting started

Open `TimedTalks.xcodeproj` in Xcode and run the `TimedTalks` scheme on My Mac or on an iPhone or iPad
simulator.

From the command line:

```sh
# Build the app for a device
xcodebuild -project TimedTalks.xcodeproj -scheme TimedTalks -destination 'generic/platform=iOS' build

# Run the unit tests on a simulator
xcodebuild -project TimedTalks.xcodeproj -scheme TimedTalks -destination 'platform=iOS Simulator,name=<simulator name>' test

# Run the unit tests on the Mac
xcodebuild -project TimedTalks.xcodeproj -scheme TimedTalks -destination 'platform=macOS' test
```

## Layout

- `TimedTalks-Info.plist` – entries that Xcode cannot generate; merged into the generated Info.plist.
- `TimedTalks/` – app sources and asset catalog. The Xcode project uses file-system synchronized
  groups, so new files added to this folder are picked up automatically.
- `docs/` – instructions for tests that need real devices.
- `TimedTalksTests/` – unit tests using Swift Testing.

## License

[MIT](LICENSE) © Synphonyte
