/// Nosmai Flutter Plugin Enums
///
/// This file contains all the enumeration types used by the Nosmai Flutter plugin.
library;

import 'dart:ui' show Color;

/// Camera position enumeration
enum NosmaiCameraPosition { front, back }

/// Filter types supported by Nosmai SDK
enum NosmaiFilterType {
  local, // Custom .nosmai effect packages
  cloud, // Cloud-based filters
}

/// Filter category types for metadata-based categorization
///
/// These correspond to the `filterType` field in the manifest.json file.
enum NosmaiFilterCategory {
  /// Standard color grading/LUT filters
  filter,

  /// AR effects (masks, 3D overlays, face tracking effects)
  effect,

  /// Background replacement/blur effects
  background,

  /// Preset beauty filter combinations
  beautyEffect,

  /// Interactive game packages
  game,

  /// Legacy beauty filters (deprecated, use beautyEffect instead)
  @Deprecated('Use beautyEffect instead')
  beauty,

  /// Unknown or uncategorized filters
  unknown,

  /// Face-tracked avatar packages
  avatar,
}

/// Filter source type enumeration
enum NosmaiFilterSourceType {
  filter,
  effect,
  background,
  beautyEffect,
  game,
  avatar,
}

/// Local filter type enumeration
///
/// Used to identify the type of local filter based on the `filterType` field
/// in the manifest.json file.
enum NosmaiLocalFilterType {
  /// Standard color grading/LUT filters
  filter('filter'),

  /// AR effects (masks, 3D overlays, face tracking effects)
  effect('effect'),

  /// Background replacement/blur effects
  background('background'),

  /// Preset beauty filter combinations
  beautyEffect('beauty_effect'),

  /// Interactive game packages
  game('game'),

  /// Face-tracked avatar packages
  avatar('avatar');

  final String value;
  const NosmaiLocalFilterType(this.value);

  /// Create from string value
  static NosmaiLocalFilterType fromString(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'filter':
        return NosmaiLocalFilterType.filter;
      case 'effect':
        return NosmaiLocalFilterType.effect;
      case 'background':
        return NosmaiLocalFilterType.background;
      case 'beauty_effect':
      case 'beautyeffect':
      case 'beauty-effect':
        return NosmaiLocalFilterType.beautyEffect;
      case 'game':
      case 'games':
        return NosmaiLocalFilterType.game;
      case 'avatar':
      case 'avatars':
        return NosmaiLocalFilterType.avatar;
      default:
        return NosmaiLocalFilterType.effect; // Default to effect
    }
  }
}

/// Cloud filter catalog compatibility version.
///
/// Used with [getCloudFilters]. Version 2 is selected by default.
enum NosmaiCloudFilterVersion {
  /// Cloud filter catalog version 2.
  v2('2.0.0');

  final String apiValue;
  const NosmaiCloudFilterVersion(this.apiValue);
}

/// Cloud filter type for API requests
///
/// Used with [getCloudFilters] to fetch specific types of cloud filters.
enum NosmaiCloudFilterType {
  /// Special effects (glitch, distortion, AR effects, etc.)
  effects('effects'),

  /// Color grading and LUT filters
  filter('filter'),

  /// Interactive background filters
  background('bg'),

  /// Beauty packages such as makeup and face beauty effects
  beautyEffect('beauty_effect'),

  /// Interactive game packages
  games('games'),

  /// Face-tracked avatar packages
  avatars('avatars');

  final String apiValue;
  const NosmaiCloudFilterType(this.apiValue);
}

/// Error types that can occur in the Nosmai SDK
enum NosmaiErrorType {
  // General errors
  unknown,
  stateError,
  operationTimeout,
  platformError,
  networkError,
  invalidParameter,

  // SDK initialization errors
  sdkNotInitialized,
  invalidLicense,
  licenseExpired,

  // Camera errors
  cameraPermissionDenied,
  cameraUnavailable,
  cameraConfigurationFailed,
  cameraSwitchFailed,

  // Filter errors
  filterNotFound,
  filterInvalidFormat,
  filterLoadFailed,
  filterDownloadFailed,

  // Recording errors
  recordingPermissionDenied,
  recordingStorageFull,
  recordingWriteFailed,
  recordingInProgress,
}

/// SDK state enumeration
enum NosmaiSdkState { uninitialized, initializing, ready, error }

/// High-level state of active `.nosmai` packages.
enum NosmaiActiveEffectsMode {
  idle,
  effectsFilters,
  filtersBackground,
  beautyFilters,
  beautyBackground,
  unknown;

  static NosmaiActiveEffectsMode fromString(String? value) {
    switch (value?.trim()) {
      case 'idle':
        return NosmaiActiveEffectsMode.idle;
      case 'effectsFilters':
        return NosmaiActiveEffectsMode.effectsFilters;
      case 'filtersBackground':
        return NosmaiActiveEffectsMode.filtersBackground;
      case 'beautyFilters':
        return NosmaiActiveEffectsMode.beautyFilters;
      case 'beautyBackground':
        return NosmaiActiveEffectsMode.beautyBackground;
      default:
        return NosmaiActiveEffectsMode.unknown;
    }
  }
}

/// Owner of the currently active background, if any.
enum NosmaiActiveBackgroundSource {
  none,
  manual,
  filter,
  package,
  effect,
  unknown;

  static NosmaiActiveBackgroundSource fromString(String? value) {
    switch (value?.trim()) {
      case 'none':
        return NosmaiActiveBackgroundSource.none;
      case 'manual':
        return NosmaiActiveBackgroundSource.manual;
      case 'filter':
        return NosmaiActiveBackgroundSource.filter;
      case 'package':
        return NosmaiActiveBackgroundSource.package;
      case 'effect':
        return NosmaiActiveBackgroundSource.effect;
      default:
        return NosmaiActiveBackgroundSource.unknown;
    }
  }
}

/// Flash mode enumeration
enum NosmaiFlashMode { off, on, auto }

/// Torch mode enumeration
enum NosmaiTorchMode { off, on, auto }

/// License status enumeration
enum NosmaiLicenseStatus { valid, expired, invalid }

/// What is known about the license key given to `NosmaiFlutter.initialize`.
enum NosmaiLicenseCheck {
  /// The key is valid for this app.
  valid,

  /// The key is wrong, expired, or belongs to another app.
  rejected,

  /// There is no answer, for example without internet, or `initialize` was not
  /// called.
  unverified,
}

/// Background segmentation mode enumeration
enum NosmaiBackgroundSegmentationMode { color, image, video }

/// Mesh-warp face reshape controls shared by Android and iOS.
///
/// Values passed to `setReshape` use the signed `-1.0...1.0` contract,
/// where `0.0` is neutral and a negative value applies the opposite direction.
/// These integer ids are part of the native cross-platform ABI and must not be
/// reordered.
enum NosmaiReshapeType {
  lip(0),
  faceSlim(1),
  eye(2),
  nose(3),
  chin(4),
  brow(5),
  browThickness(6),
  jaw(7),
  mouthWidth(8),
  forehead(9);

  final int value;
  const NosmaiReshapeType(this.value);
}

/// Lipstick style enumeration
///
/// Different lipstick texture/finish styles available in the SDK.
enum NosmaiLipstickStyle {
  /// Classic finish lipstick
  classic(0),

  /// Matte finish lipstick
  matte(1),

  /// Natural/subtle lipstick
  natural(2);

  final int value;
  const NosmaiLipstickStyle(this.value);

  /// Create from integer value
  static NosmaiLipstickStyle fromValue(int value) {
    switch (value) {
      case 0:
        return NosmaiLipstickStyle.classic;
      case 1:
        return NosmaiLipstickStyle.matte;
      case 2:
        return NosmaiLipstickStyle.natural;
      default:
        return NosmaiLipstickStyle.classic;
    }
  }
}

/// Eyeshadow style enumeration
///
/// Different eyeshadow texture/finish styles available in the SDK.
enum NosmaiEyeshadowStyle {
  /// Smokey eye effect
  smokey(0),

  /// Shimmery/sparkly finish
  shimmer(1),

  /// Natural/subtle eyeshadow
  natural(2);

  final int value;
  const NosmaiEyeshadowStyle(this.value);

  /// Create from integer value
  static NosmaiEyeshadowStyle fromValue(int value) {
    switch (value) {
      case 0:
        return NosmaiEyeshadowStyle.smokey;
      case 1:
        return NosmaiEyeshadowStyle.shimmer;
      case 2:
        return NosmaiEyeshadowStyle.natural;
      default:
        return NosmaiEyeshadowStyle.smokey;
    }
  }
}

/// Blusher style enumeration
///
/// Different blusher application styles available in the SDK.
enum NosmaiBlusherStyle {
  /// Round cheek blush
  round(0),

  /// Contoured cheek blush
  contour(1),

  /// Natural soft blush
  natural(2);

  final int value;
  const NosmaiBlusherStyle(this.value);

  /// Create from integer value
  static NosmaiBlusherStyle fromValue(int value) {
    switch (value) {
      case 0:
        return NosmaiBlusherStyle.round;
      case 1:
        return NosmaiBlusherStyle.contour;
      case 2:
        return NosmaiBlusherStyle.natural;
      default:
        return NosmaiBlusherStyle.round;
    }
  }
}

/// Eyelash style enumeration
///
/// Different eyelash styles available in the SDK.
enum NosmaiEyelashStyle {
  /// Natural looking eyelashes
  natural(0),

  /// Bold/dramatic eyelashes
  dramatic(1),

  /// Wispy/feathery eyelashes
  wispy(2);

  final int value;
  const NosmaiEyelashStyle(this.value);

  /// Create from integer value
  static NosmaiEyelashStyle fromValue(int value) {
    switch (value) {
      case 0:
        return NosmaiEyelashStyle.natural;
      case 1:
        return NosmaiEyelashStyle.dramatic;
      case 2:
        return NosmaiEyelashStyle.wispy;
      default:
        return NosmaiEyelashStyle.natural;
    }
  }
}

/// Eyebrow style enumeration
///
/// Different eyebrow styles available in the SDK.
enum NosmaiEyebrowStyle {
  /// Natural brow
  natural(0),

  /// Bold/thick brow
  bold(1),

  /// Arched shape brow
  arched(2);

  final int value;
  const NosmaiEyebrowStyle(this.value);

  /// Create from integer value
  static NosmaiEyebrowStyle fromValue(int value) {
    switch (value) {
      case 0:
        return NosmaiEyebrowStyle.natural;
      case 1:
        return NosmaiEyebrowStyle.bold;
      case 2:
        return NosmaiEyebrowStyle.arched;
      default:
        return NosmaiEyebrowStyle.natural;
    }
  }
}

/// Where a face sticker sits before any offset is applied.
///
/// Every value is a tracked landmark, so a [leftEye] sticker lands on the eye
/// of a wide face and a narrow face alike. Left and right are the SUBJECT's.
/// The landmark indices behind these names live inside the native engine.
///
/// These integer ids are part of the native cross-platform ABI (they match
/// Android's `NosmaiEffects.FaceStickerAnchor` ordinals and iOS's
/// `NosmaiFaceStickerAnchor`): append only, never reorder.
enum NosmaiFaceStickerAnchor {
  center(0, 0.50),
  forehead(1, 0.60),
  aboveHead(2, 0.80),
  leftEye(3, 0.25),
  rightEye(4, 0.25),

  /// Midpoint of both eyes, sized to span them. Sunglasses, masks.
  eyes(5, 0.90),
  nose(6, 0.40),
  mouth(7, 0.40),
  chin(8, 0.35);

  /// Wire value sent to the native layer.
  final int value;

  /// Width, as a multiple of face width, that looks right for this anchor.
  /// Passing `scale: 0` to an apply or placement call selects this.
  final double defaultScale;

  const NosmaiFaceStickerAnchor(this.value, this.defaultScale);

  /// Create from the native integer value; unknown values map to [center].
  static NosmaiFaceStickerAnchor fromValue(int? value) {
    for (final anchor in NosmaiFaceStickerAnchor.values) {
      if (anchor.value == value) return anchor;
    }
    return NosmaiFaceStickerAnchor.center;
  }
}

enum NosmaiFoundationShade {
  ivory(0xFFF1D6BC),
  beige(0xFFE4BA9C),
  sand(0xFFD5A080),
  honey(0xFFC2916E),
  caramel(0xFFA97551),
  mocha(0xFF80543A),
  deep(0xFF593C2D);

  final int argb;
  const NosmaiFoundationShade(this.argb);
  Color get color => Color(argb);
}
