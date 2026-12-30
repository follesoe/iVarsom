fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

## iOS

### ios validate_release

```sh
[bundle exec] fastlane ios validate_release
```

Validate local store copy, screenshots and app previews: format, size and per-device counts

### ios prepare_release

```sh
[bundle exec] fastlane ios prepare_release
```

Prepare iOS and macOS release drafts, metadata and screenshots (version:6.1)

### ios capture_simulator

```sh
[bundle exec] fastlane ios capture_simulator
```

Capture an iPhone/iPad screen (locale:en-US device:<UDID> name:01_iphone_iceland)

### ios capture_duo

```sh
[bundle exec] fastlane ios capture_duo
```

Capture a Duo display (locale:en-US display:outer|inner name:forecast)

### ios download_metadata

```sh
[bundle exec] fastlane ios download_metadata
```

Download existing metadata from App Store Connect

### ios upload_metadata

```sh
[bundle exec] fastlane ios upload_metadata
```

Upload metadata to App Store Connect (without submitting)

### ios upload_metadata_mac

```sh
[bundle exec] fastlane ios upload_metadata_mac
```

Upload metadata to macOS App Store Connect

### ios upload_metadata_all

```sh
[bundle exec] fastlane ios upload_metadata_all
```

Upload metadata to both iOS and macOS App Store Connect

### ios preview_metadata

```sh
[bundle exec] fastlane ios preview_metadata
```

Preview metadata changes (dry run)

### ios upload_screenshots

```sh
[bundle exec] fastlane ios upload_screenshots
```

Upload screenshots to App Store Connect

### ios upload_screenshots_mac

```sh
[bundle exec] fastlane ios upload_screenshots_mac
```

Upload screenshots to macOS App Store Connect

### ios upload_screenshots_all

```sh
[bundle exec] fastlane ios upload_screenshots_all
```

Upload screenshots to both iOS and macOS App Store Connect

### ios upload_previews

```sh
[bundle exec] fastlane ios upload_previews
```

Replace the app previews in an open iOS draft, and nothing else (version:6.1)

### ios submit_for_review

```sh
[bundle exec] fastlane ios submit_for_review
```

Submit the current build for review

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
