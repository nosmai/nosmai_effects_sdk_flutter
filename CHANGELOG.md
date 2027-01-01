# Changelog

## 2.1.0-beta.1

- Added `NosmaiFlutter.checkLicense()`: tells whether the license key is `valid`, `rejected` or `unverified`, for example when `initialize` returned false.
- Added `NosmaiFlutter.whenInitializationSettled()` and `NosmaiFlutter.nativeSdkVersion()`.
- Added `NosmaiFlutter.initialization`: true after a successful `initialize`, false after a failed one.
- Android: `initialize` returns false on a device whose processor the SDK does not support, in place of ending the app.
- iOS: `onLicenseStatusChanged` arrives before `initialize` returns, as on Android.
- iOS: the package contains the podspec of the native SDK, so the Podfile entry is the same for every version: `pod 'NosmaiCameraSDK', :podspec => '.symlinks/plugins/nosmai_effects_sdk/ios/NosmaiCameraSDK.podspec'`. Place it after `flutter_install_all_ios_pods`. The entry with the tagged URL still works.
- The ready-made camera screen of `nosmai_effects_ui_kit` runs on this package.

## 2.0.4-beta.1

- Updated the Android and iOS SDKs to `3.0.9-beta.1`. Supported effects can track up to four faces, swap faces in the same view, and respond to two-hand gestures.
- Added camera zoom control on Android and iOS with `NosmaiFlutter.instance.setCameraZoom(factor)`.
- Added support for avatars in the cloud filter catalog.
- Fixed an iOS preview startup issue and prevented flash-mode reads from blocking the preview.

## 2.0.3

- Updated the Android and iOS SDKs to `3.0.8`. On iOS, add the [tagged native podspec](https://raw.githubusercontent.com/nosmai/nosmai_effects_sdk_ios/v3.0.8/NosmaiCameraSDK.podspec) to your Podfile.
- Improved performance and reduced CPU usage by stopping unnecessary processing when effects are removed or inactive.
- Fixed an iOS interruption that could freeze the preview or stream, or end a recording, when opening Control Center or Notification Center.
- External filters now match their appearance in Nosmai Studio more closely on both platforms.
- Fixed stale cloud filter thumbnails when switching filters or starting a new SDK session.

## 2.0.3-beta.2

- Updated the Android and iOS SDKs to `3.0.8-beta.2`.
- Android fixes a network start-up crash, reduces pauses when first applying beauty presets or makeup, and fixes black preview frames while waiting for the next camera frame.
- Android improves low-end YUV streaming performance, releases processing when a filter is removed, and fixes package effects that use face-reshape brushes.
- On low-end Android devices, the SDK runs one external package at a time and automatically selects a lighter background mode.
- Package effects on Android and iOS now match Nosmai Studio more closely. iOS also improves beauty, sharpening and hair colour consistency with Android.
- Both platforms use the updated license and Cloud Filter services.

## 2.0.3-beta.1

- Pin the Android and iOS native SDKs to `3.0.8-beta.1` for integration testing.

## 2.0.2

- Added a GPU-backed Android texture preview using Flutter `SurfaceProducer`.
- Added processed-frame readiness and safe surface recreation handling.
- Added managed cloud-filter preview loading and bounded caching.
- Updated Android and iOS native dependencies to Nosmai Effects SDK `3.0.7`.
- Improved Android preview lifecycle behavior across pause, resume, camera
  switching, and widget disposal.
- Added `setGrayscaleEnabled(bool enabled)` for Android and iOS; disabling it
  removes only grayscale.
- Deprecated cache-clearing APIs in favor of force-refresh catalog calls while
  retaining backward compatibility.
- Deprecated `removeBuiltInFilterByName()` in favor of grayscale toggling and
  dedicated effect removal methods; existing calls remain supported.
- Improved native event delivery encapsulation and runtime reliability.

## 2.0.1

- Fixed Android eye-colour controls to use the production lens pipeline.
- Improved eye-colour preview stability and error reporting on Android.

## 2.0.0

- Updated Android and iOS native dependencies to Nosmai Effects SDK 3.0.6.
- Improved beauty, makeup, and face-reshape rendering.
- Added new built-in effects and beauty options.
- Added face stickers with PNG, JPEG, and animated GIF support.
- Added real-time hair colouring.
- Improved camera performance, stability, and effect responsiveness.
- Added Android `arm64-v8a` and `armeabi-v7a` support.
- Standardized local-filter APIs and removed deprecated development-only APIs.

## 1.0.3

- Updated Android and iOS native dependencies to Nosmai Effects SDK 3.0.5.
- Added Android `armeabi-v7a` support while retaining `arm64-v8a`.
- Improved beauty and face-shaping consistency.
- Improved camera lifecycle and stability across repeated preview sessions.
- Maintained backward compatibility with the existing public Dart API.

## 1.0.2

- Improved performance, stability, and reliability.

## 1.0.1

- Updated compatibility to Android Effects SDK `3.0.3` and
  `NosmaiCameraSDK 3.0.3` on iOS.
- Adopted the native license feature enforcement updates without changing the
  public Dart API or the existing cloud-filter workflow.

## 1.0.0

- Initial release as `nosmai_effects_sdk`.
- Preserves the production API and functionality from `nosmai_camera_sdk` 3.0.6.
- Supports real-time AR effects, beauty and makeup controls, backgrounds,
  interactive camera games, camera capture, local filters, and cloud filters
  on Android and iOS.
- Adds local/cloud game discovery, game lifecycle and input APIs, typed game
  event streams, and automatic tap handling in `NosmaiCameraPreview`.
- Uses Android Effects SDK `3.0.2` and the `NosmaiCameraSDK 3.0.2` CocoaPods
  dependency on iOS.

## Previous `nosmai_camera_sdk` releases

### 3.0.6

- Fixed iOS preview retention and stale-view camera cleanup.
- Fixed iOS cloud filter type and pagination parity.
- Propagated native platform failures instead of returning silent defaults.
- Removed Android source-repository coupling and documented the external AAR
  integration required by consuming applications.
- Added iOS privacy manifest packaging and synchronized pod/package versions.
- Added package tests and publish exclusions.
- Removed license keys and test-only controls from the example application.
- Hardened dispose callbacks and native cloud download concurrency.
- Disabled plugin-internal logs in release builds.
- Documented physical-device and ARM64 requirements.
- Updated the package to the Nosmai proprietary commercial license.
- Migrated Android local-filter discovery from the removed
  `AssetManifest.json` file to Flutter's supported `AssetManifest` API.
- Removed bundled `.nosmai` binaries and the loose-filter test UI from the
  example application.
- Moved the proprietary Android AAR and iOS framework out of the pub.dev
  archive. Android apps now supply the release AAR, while iOS resolves
  `NosmaiCameraSDK 3.0.0` through CocoaPods.

### 3.0.5
- **IMPROVED**: Enhanced rendering engine for better performance and smoother visual output

### 3.0.4
- **FIXED**: iOS camera dispose issue resolved to prevent crashes and ensure proper resource release

### 3.0.3
- **FIXED**: Resolve AAR library issue

### 3.0.2
- **FIXED**: Resolved native library bugs to improve overall SDK stability and performance
- **FIXED**: Flashlight issue resolved in plugin for both iOS and Android platforms


### 3.0.1
- **CHANGE**: Filter directory path updated for better consistency
  - Changed filter path from `assets/Nosmai_Filters/` to `assets/nosmai_filters/` (lowercase)
  - Updated native code paths on both iOS and Android platforms
  - Updated documentation and examples to reflect new path structure
  - **Migration**: Rename your filter directory from `Nosmai_Filters` to `nosmai_filters` and update `pubspec.yaml` asset paths

### 3.0.0
- **BREAKING CHANGE**: Filter structure updated for better performance
  - Old `assets/filters/` structure is now DEPRECATED
  - New structure: `assets/Nosmai_Filters/{filter_name}/` with manifest files
  - Each filter must include: `{filter_name}_manifest.json`, `{filter_name}_preview.png`, `{filter_name}.nosmai`
  - **Migration required**: Update pubspec.yaml to declare each filter path individually
  - See [example/pubspec.yaml](example/pubspec.yaml) for reference
  - Download new filters from: https://effects.nosmai.com/assets-store/filters
- **NEW FEATURES**:
  - Added metadata support: version, author, tags, creation date
  - Updated `NosmaiFilter` model with new optional fields
- **IMPROVEMENTS**:
  - **Native SDK Updates**: Updated native iOS and Android code for better performance and stability
  - Enhanced camera processing pipeline for smoother real-time effects
  - Improved memory management and resource handling
  - Optimized filter loading and application mechanism
  - Better error handling and recovery across all SDK operations
  - Updated `getLocalFilters()` to use new structure on iOS and Android
  - Expanded the filter guides.

### 2.0.1+8
- Fixed camera aspect ratio issue on Android (improves reliability across devices).

### 2.0.1+7
- Fix aspect ratio issue on Android.

### 2.0.1+6
- Fix no-audio issue in recorded video on Android.

### 2.0.1+5
- Resolve camera foreground issue on Android.

### 2.0.1+4
- Fixed mirror issue when switching camera on Android.

### 2.0.1+3
- Fixed Android camera crashing issue in release mode.

### 2.0.1+2
- improve app structure.

### 2.0.1+1
- Updated the package documentation.

### 2.0.1
- Fixed back camera mirror issue on Android.

### 2.0.0
- Fixed Android crashing issue
- Resolved iOS video recording issue

### 1.0.4+2
- Fix android camera issue

### 1.0.4+1
- resolve .AAR build issue

### 1.0.4
- Added Android .aar integration inside the plugin
- Fixed build.gradle configurations for Android
- Minor bug fixes and improvements

### 1.0.3
- Initial release of Nosmai Camera SDK Flutter plugin
- Real-time video filtering and beauty effects
- Comprehensive filter system with cloud and local filters
- Built-in beauty filters (skin smoothing, whitening, face slimming)
- Color adjustment filters (brightness, contrast, RGB)
- Effect filters (sharpening, hue, white balance)
- HSB (Hue, Saturation, Brightness) controls
- Video recording capabilities with filter effects
- Camera switching and position configuration
- Error handling and lifecycle management
- iOS platform support with comprehensive API
