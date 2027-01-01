/// Nosmai Flutter Plugin Core API
///
/// This file contains the main NosmaiFlutter class and core API methods.
library;

import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier, internal;
import 'package:flutter/services.dart';

import '../types/enums.dart';
import '../types/models.dart';
import '../types/errors.dart';
import '../platform/platform_interface.dart';

// Before the first init, widgets ask native whether preview access is available.
// A null session explicitly closes access until a new verification succeeds.
final _previewSession = ValueNotifier<int?>(0);
int _lastPreviewSession = 0;

@internal
ValueListenable<int?> get filterPreviewSession => _previewSession;

// Null until the host has attempted initialization in this lifecycle.
final _cameraInitialization = ValueNotifier<bool?>(null);

@internal
ValueListenable<bool?> get cameraInitialization => _cameraInitialization;

/// Main NosmaiFlutter class that provides the public API
class NosmaiFlutter {
  /// Private constructor to prevent direct instantiation
  NosmaiFlutter._();

  /// Singleton instance
  static final NosmaiFlutter _instance = NosmaiFlutter._();

  /// Get the shared instance
  static NosmaiFlutter get instance => _instance;

  /// Stream controller for error events (lazy initialization)
  StreamController<NosmaiError>? _errorController;

  /// Stream controller for download progress events (lazy initialization)
  StreamController<NosmaiDownloadProgress>? _downloadProgressController;

  /// Stream controller for recording progress events (lazy initialization)
  StreamController<double>? _recordingProgressController;

  /// Stream controller for license status events (lazy initialization)
  StreamController<NosmaiLicenseStatus>? _licenseStatusController;

  /// Stream controller for active .nosmai package snapshots
  StreamController<NosmaiActiveEffects>? _activeEffectsController;

  /// Stream controller for active game outputs.
  StreamController<NosmaiGameEvent>? _gameEventController;

  /// Whether the SDK has been initialized
  bool _isInitialized = false;
  String? _licenseScope;

  /// The last answer about the key given to [initialize].
  NosmaiLicenseStatus? _lastLicenseStatus;
  int _disposeGeneration = 0;
  Future<void> _lifecycle = Future<void>.value();
  int _queuedLifecycleSteps = 0;

  Future<T> _queueLifecycle<T>(Future<T> Function() action) {
    _queuedLifecycleSteps++;
    final result = _lifecycle
        .then((_) => action())
        .whenComplete(() => _queuedLifecycleSteps--);
    _lifecycle = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  /// Whether processing is currently active
  bool _isProcessing = false;

  /// Whether recording is currently active
  bool _isRecording = false;

  /// Whether the instance has been disposed
  bool _isDisposed = false;

  /// List of active async operations to cancel on dispose
  final List<Future> _activeOperations = [];

  /// One serialized camera-route teardown at a time.
  Future<bool>? _cameraSessionEndOperation;

  /// Last pagination info from cloud filters request
  static NosmaiPaginationInfo? _lastPaginationInfo;

  /// Camera switch throttling
  static bool _isCameraSwitching = false;
  static DateTime? _lastSwitchTime;

  /// Stream of error events
  Stream<NosmaiError> get onError {
    _errorController ??= StreamController<NosmaiError>.broadcast();
    return _errorController!.stream;
  }

  /// Stream of download progress events
  Stream<NosmaiDownloadProgress> get onDownloadProgress {
    _downloadProgressController ??=
        StreamController<NosmaiDownloadProgress>.broadcast();
    return _downloadProgressController!.stream;
  }

  /// Stream of recording progress events (duration in seconds)
  Stream<double> get onRecordingProgress {
    _recordingProgressController ??= StreamController<double>.broadcast();
    return _recordingProgressController!.stream;
  }

  /// Stream of license status events
  Stream<NosmaiLicenseStatus> get onLicenseStatusChanged {
    _licenseStatusController ??=
        StreamController<NosmaiLicenseStatus>.broadcast();
    return _licenseStatusController!.stream;
  }

  /// Stream of currently active `.nosmai` packages.
  ///
  /// Use this to keep selected filter/effect/background UI in sync with the
  /// native SDK.
  Stream<NosmaiActiveEffects> get onActiveEffectsChanged {
    _activeEffectsController ??=
        StreamController<NosmaiActiveEffects>.broadcast();
    return _activeEffectsController!.stream;
  }

  /// JSON-safe events emitted by the active game package.
  Stream<NosmaiGameEvent> get onGameEvent {
    _gameEventController ??= StreamController<NosmaiGameEvent>.broadcast(
      onListen: () {
        unawaited(
            NosmaiFlutterPlatform.instance.setGameEventListenerEnabled(true));
      },
      onCancel: () {
        unawaited(
            NosmaiFlutterPlatform.instance.setGameEventListenerEnabled(false));
      },
    );
    return _gameEventController!.stream;
  }

  /// Whether the SDK is initialized
  bool get isInitialized => _isInitialized;

  /// Whether processing is active
  bool get isProcessing => _isProcessing;

  /// Whether recording is active
  bool get isRecording => _isRecording;

  /// Get the last pagination info from cloud filters request
  ///
  /// Returns null if no paginated request has been made yet.
  /// Use this after calling [getCloudFilters] with pagination parameters.
  NosmaiPaginationInfo? get lastPaginationInfo => _lastPaginationInfo;

  /// Controls optional performance reporting. Call before [initialize] to opt
  /// out from the start of the process. Reporting is enabled by default.
  static Future<void> setPerformanceReportingEnabled(bool enabled) =>
      NosmaiFlutterPlatform.instance.setPerformanceReportingEnabled(enabled);

  /// Initialize the SDK. Repeated calls with the same verified key are safe.
  /// On Android, await [cleanup] before switching keys. On iOS, the native SDK
  /// keeps its key for the app process. Supply the new key on a fresh launch.
  ///
  /// [licenseKey] - Your Nosmai SDK license key
  ///
  /// Returns true if initialization was successful, false otherwise.
  static Future<bool> initialize(String licenseKey) {
    final generation = instance._disposeGeneration;
    return instance._queueLifecycle(() async {
      final success = await instance._initialize(licenseKey, generation);
      if (generation == instance._disposeGeneration) {
        _cameraInitialization.value = instance.isInitialized;
      }
      return success;
    });
  }

  /// Completes when an [initialize] call in progress has finished, and at once
  /// when none is running. It never throws. Packages that open their own camera
  /// on this SDK wait for it, so an app does not need to await [initialize].
  static Future<void> whenInitializationSettled() =>
      instance._queuedLifecycleSteps == 0
          ? Future<void>.value()
          : instance._lifecycle;

  /// The result of the last [initialize]: true once the SDK is ready, false when
  /// it failed or the license was refused later, and null before the first call
  /// and after [cleanup].
  static ValueListenable<bool?> get initialization => _cameraInitialization;

  /// Waits for an [initialize] call in progress and tells what is known about
  /// its license key. Use it to explain why [initialize] returned false.
  static Future<NosmaiLicenseCheck> checkLicense() async {
    await whenInitializationSettled();
    if (instance._isInitialized) return NosmaiLicenseCheck.valid;
    switch (instance._lastLicenseStatus) {
      case NosmaiLicenseStatus.expired:
      case NosmaiLicenseStatus.invalid:
        return NosmaiLicenseCheck.rejected;
      case NosmaiLicenseStatus.valid:
      case null:
        return NosmaiLicenseCheck.unverified;
    }
  }

  /// The version of the native Nosmai Effects SDK in the app.
  static Future<String?> nativeSdkVersion() =>
      NosmaiFlutterPlatform.instance.getNativeSdkVersion();

  Future<bool> _initialize(String licenseKey, int generation) async {
    if (generation != _disposeGeneration || licenseKey.trim().isEmpty) {
      return false;
    }
    final scope = sha256.convert(utf8.encode(licenseKey)).toString();

    // Reset instance state if needed
    if (_isDisposed) {
      _isDisposed = false;
      _isInitialized = false;
      _isProcessing = false;
      _isRecording = false;
      _cameraSessionEndOperation = null;
      _activeOperations.clear();
    }

    // Initialization is intentionally idempotent. Camera/live screens may both
    // ensure the SDK is ready while a previous PlatformView is still finishing
    // its asynchronous detach. Cleaning up here used to let that old teardown
    // race with (and stop) the new preview, producing an intermittent black
    // screen. Call cleanup() explicitly only when a real context reset is needed.
    if (_licenseScope != null && _licenseScope != scope) return false;
    if (_isInitialized) return true;

    _lastLicenseStatus = null;
    try {
      final success = await _trackOperation(
          NosmaiFlutterPlatform.instance.initWithLicense(licenseKey));

      if (success) _licenseScope = scope;
      _isInitialized = success && generation == _disposeGeneration;
      if (_isInitialized) {
        _previewSession.value = ++_lastPreviewSession;
        _preloadEssentialFilters();
      } else {
        _previewSession.value = null;
      }
      return _isInitialized;
    } catch (e) {
      _previewSession.value = null;
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to initialize SDK',
        details: e.toString(),
        originalError: e,
      ));
      return false;
    }
  }

  static void _preloadEssentialFilters() {
    Future.microtask(() async {
      try {
        final instance = NosmaiFlutter.instance;
        await instance.getLocalFilters();
      } catch (e) {
        // Filter pre-loading failed
      }
    });
  }

  /// Configure camera with position and optional session preset
  Future<void> configureCamera({
    required NosmaiCameraPosition position,
    String? sessionPreset,
  }) async {
    _checkInitialized();

    try {
      await NosmaiFlutterPlatform.instance.configureCamera(
        position: position,
        sessionPreset: sessionPreset,
      );
    } on PlatformException catch (e) {
      throw NosmaiError.camera(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Camera configuration failed',
        details: e.details?.toString(),
      );
    } catch (e, stackTrace) {
      throw NosmaiError.general(
        type: NosmaiErrorType.cameraConfigurationFailed,
        message: 'Failed to configure camera: ${e.toString()}',
        originalError: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Start video processing
  Future<void> startProcessing() async {
    _checkInitialized();

    final endingSession = _cameraSessionEndOperation;
    if (endingSession != null) {
      await endingSession;
    }

    if (_isProcessing) {
      return;
    }

    try {
      await _trackOperation(NosmaiFlutterPlatform.instance.startProcessing());
      _isProcessing = true;
    } catch (e) {
      rethrow;
    }
  }

  /// Stop video processing
  Future<void> stopProcessing() async {
    if (_isDisposed) {
      return;
    }

    if (!_isProcessing) {
      return;
    }

    try {
      await _trackOperation(NosmaiFlutterPlatform.instance.stopProcessing());
      _isProcessing = false;
    } catch (e) {
      _isProcessing = false;
      rethrow;
    }
  }

  /// Apply any external `.nosmai` package.
  ///
  /// This is the unified production apply method for `filter`, `effect`,
  /// `beauty_effect`, `background`, and `game` packages. The native SDK reads the
  /// internal manifest and routes the package to the correct render slot.
  ///
  /// Use the returned value for the apply result, and use
  /// [onActiveEffectsChanged] / [getActiveEffects] to update selected UI.
  ///
  /// [effectPath] - Local path or bundled asset path to the `.nosmai` package.
  ///
  /// Returns true if successful, false otherwise.
  Future<bool> applyEffect(String effectPath) async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.applyEffect(effectPath);
  }

  /// Legacy alias for applying external `.nosmai` packages.
  ///
  /// Prefer [applyEffect] for new code. This method is kept for source
  /// compatibility and routes through the same native unified package path.
  ///
  /// [filterPath] - Path to the .nosmai filter file
  ///
  /// Returns true if successful, false otherwise.
  @Deprecated('Use applyEffect() instead.')
  Future<bool> applyFilter(String filterPath) async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.applyFilter(filterPath);
  }

  /// Read the currently active `.nosmai` packages.
  ///
  /// Call this once when opening a screen, then keep the UI updated with
  /// [onActiveEffectsChanged].
  Future<NosmaiActiveEffects> getActiveEffects() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.getActiveEffects();
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get active effects',
        details: e.details?.toString(),
      );
    } catch (_) {
      rethrow;
    }
  }

  /// Active color-filter slot metadata, if available.
  Future<NosmaiFilter?> getActiveFilterInfo() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.getActiveFilterInfo();
  }

  /// Active AR slot metadata. This may be an `effect`, `beauty_effect`, or `game`.
  Future<NosmaiFilter?> getActiveEffectInfo() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.getActiveEffectInfo();
  }

  /// Active beauty package metadata, if the active AR slot is `beauty_effect`.
  Future<NosmaiFilter?> getActiveBeautyEffectInfo() async {
    final activeEffect = await getActiveEffectInfo();
    if (activeEffect == null) return null;
    return activeEffect.isBeautyEffect ? activeEffect : null;
  }

  /// Remove a specific external package using its manifest type.
  ///
  /// The native SDK chooses the matching slot from [filter.sourceType].
  Future<bool> removeEffect(NosmaiFilter filter) async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.removeEffect(filter);
  }

  /// True when an initialized game package owns the active AR slot.
  Future<bool> isGameReady() async {
    _checkInitialized();
    return NosmaiFlutterPlatform.instance.isGameReady();
  }

  /// Send normalized preview coordinates to the active game.
  Future<bool> sendGameTap(double normalizedX, double normalizedY) async {
    _checkInitialized();
    return NosmaiFlutterPlatform.instance.sendGameTap(normalizedX, normalizedY);
  }

  /// Send a named input to the active game.
  Future<bool> sendGameInput(
    String name, {
    double normalizedX = 0,
    double normalizedY = 0,
    double value = 1,
  }) async {
    _checkInitialized();
    return NosmaiFlutterPlatform.instance.sendGameInput(
      name,
      normalizedX,
      normalizedY,
      value,
    );
  }

  Future<void> pauseGame() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.pauseGame();
  }

  Future<void> resumeGame() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.resumeGame();
  }

  Future<void> restartGame() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.restartGame();
  }

  /// Get list of available cloud filters with optional pagination support
  ///
  /// **Pagination Parameters (all optional - backward compatible):**
  /// - [filterType]: Filter by type using [NosmaiCloudFilterType] enum (null = all types)
  /// - [version]: Cloud filter compatibility version (default: version 2)
  /// - [page]: Page number to fetch (null = fetch all pages, legacy behavior)
  /// - [limit]: Number of items per page (default: 20)
  /// - [fetchAllPages]: If true, fetches all pages at once (default: true for backward compatibility)
  ///
  /// **Backward Compatibility:**
  /// When called without any parameters, behaves exactly like before - fetches all filters.
  ///
  /// **Pagination Info:**
  /// After calling with pagination params, access [lastPaginationInfo] to get
  /// pagination metadata (currentPage, totalPages, hasNextPage, etc.)
  ///
  /// **Example Usage:**
  /// ```dart
  /// // Legacy usage (unchanged) - fetches all filters
  /// final allFilters = await nosmai.getCloudFilters();
  ///
  /// // New paginated usage - fetch page 1 with 20 items
  /// final page1 = await nosmai.getCloudFilters(
  ///   filterType: NosmaiCloudFilterType.effects,
  ///   page: 1,
  ///   limit: 20,
  /// );
  /// final pagination = nosmai.lastPaginationInfo;
  /// if (pagination?.hasNextPage == true) {
  ///   final page2 = await nosmai.getCloudFilters(
  ///     filterType: NosmaiCloudFilterType.effects,
  ///     page: 2,
  ///     limit: 20,
  ///   );
  /// }
  ///
  /// // Filter by type
  /// final effects = await nosmai.getCloudFilters(
  ///   filterType: NosmaiCloudFilterType.effects,
  ///   page: 1,
  /// );
  /// final filters = await nosmai.getCloudFilters(
  ///   filterType: NosmaiCloudFilterType.filter,
  ///   page: 1,
  /// );
  /// final backgrounds = await nosmai.getCloudFilters(
  ///   filterType: NosmaiCloudFilterType.background,
  ///   page: 1,
  /// );
  /// final beautyEffects = await nosmai.getCloudFilters(
  ///   filterType: NosmaiCloudFilterType.beautyEffect,
  ///   page: 1,
  /// );
  /// final games = await nosmai.getCloudFilters(
  ///   filterType: NosmaiCloudFilterType.games,
  ///   page: 1,
  /// );
  /// final avatars = await nosmai.getCloudFilters(
  ///   filterType: NosmaiCloudFilterType.avatars,
  ///   page: 1,
  /// );
  /// ```
  Future<List<NosmaiFilter>> getCloudFilters({
    NosmaiCloudFilterType? filterType,
    NosmaiCloudFilterVersion version = NosmaiCloudFilterVersion.v2,
    int? page,
    int? limit,
    bool? fetchAllPages,
  }) async {
    _checkInitialized();
    try {
      // Determine fetchAllPages: default to true only when no pagination params provided
      final bool shouldFetchAll = fetchAllPages ?? (page == null);

      final Map<String, dynamic> result =
          await NosmaiFlutterPlatform.instance.getCloudFiltersWithOptions(
        filterType: filterType,
        version: version,
        page: page,
        limit: limit,
        fetchAllPages: shouldFetchAll,
      );

      // Parse pagination info if present
      if (result['pagination'] != null) {
        _lastPaginationInfo = NosmaiPaginationInfo.fromMap(
            Map<String, dynamic>.from(result['pagination']));
      } else if (page != null) {
        // Clear pagination info if paginated request but no info returned
        _lastPaginationInfo = null;
      }

      // Parse filters
      final filtersData = result['filters'];
      if (filtersData is List) {
        return filtersData
            .map((filter) =>
                NosmaiFilter.fromMap(Map<String, dynamic>.from(filter)))
            .toList();
      }

      return [];
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get cloud filters',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.networkError,
        message: 'Failed to get cloud filters',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Download a cloud filter
  Future<Map<String, dynamic>> downloadCloudFilter(String filterId) async {
    _checkInitialized();
    try {
      final result =
          await NosmaiFlutterPlatform.instance.downloadCloudFilter(filterId);

      return result;
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to download cloud filter',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove a downloaded cloud filter from local storage
  ///
  /// [filterId] - The filter ID to remove
  ///
  /// Returns true if successful, false otherwise.
  ///
  /// Example:
  /// ```dart
  /// final success = await nosmai.removeCloudFilter('filter_123');
  /// if (success) {
  ///   print('Filter removed');
  /// }
  /// ```
  Future<bool> removeCloudFilter(String filterId) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.removeCloudFilter(filterId);
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove cloud filter',
        details: e.details?.toString(),
      );
    }
  }

  /// Get production local .nosmai filters.
  ///
  /// Flutter production filters should use the manifest-based structure:
  /// `assets/nosmai_filters/{filter_name}/`.
  ///
  /// [forceRefresh] - If true, clears the cache and reloads filters from disk
  Future<List<NosmaiFilter>> getLocalFilters(
      {bool forceRefresh = false}) async {
    _checkInitialized();
    try {
      final List<dynamic> filters =
          await NosmaiFlutterPlatform.instance.getLocalFilters(
        forceRefresh: forceRefresh,
      );

      final filterList = filters
          .map((filter) =>
              NosmaiFilter.fromMap(Map<String, dynamic>.from(filter)))
          .toList();

      return filterList;
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get local filters',
        details: e.details?.toString(),
      );
    }
  }

  /// Get all production local .nosmai filters grouped by filterType.
  ///
  /// Keys are usually `filter`, `effect`, `background`, `beauty_effect`, and `game`.
  Future<Map<String, List<NosmaiFilter>>> getAllLocalFilters(
      {bool forceRefresh = false}) async {
    _checkInitialized();
    try {
      final grouped = await NosmaiFlutterPlatform.instance.getAllLocalFilters(
        forceRefresh: forceRefresh,
      );

      return grouped.map(
        (type, filters) => MapEntry(
          type,
          filters
              .map((filter) =>
                  NosmaiFilter.fromMap(Map<String, dynamic>.from(filter)))
              .toList(),
        ),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get all local filters',
        details: e.details?.toString(),
      );
    }
  }

  /// Get list of local AR effects (masks, 3D overlays, etc.)
  ///
  /// Returns only filters with filterType "effect".
  /// These are typically interactive AR effects that respond to face tracking.
  ///
  /// Example:
  /// ```dart
  /// final effects = await NosmaiFlutter.instance.getLocalEffects();
  /// for (final effect in effects) {
  ///   print('Effect: ${effect.displayName}');
  /// }
  /// ```
  Future<List<NosmaiFilter>> getLocalEffects() async {
    _checkInitialized();
    try {
      final List<dynamic> effects =
          await NosmaiFlutterPlatform.instance.getLocalEffects();

      return effects
          .map((effect) =>
              NosmaiFilter.fromMap(Map<String, dynamic>.from(effect)))
          .toList();
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get local effects',
        details: e.details?.toString(),
      );
    }
  }

  /// Get list of local background filters
  ///
  /// Returns only filters with filterType "background".
  /// These are background replacement/blur effects.
  ///
  /// Example:
  /// ```dart
  /// final backgrounds = await NosmaiFlutter.instance.getLocalBackgrounds();
  /// for (final bg in backgrounds) {
  ///   print('Background: ${bg.displayName}');
  /// }
  /// ```
  Future<List<NosmaiFilter>> getLocalBackgrounds() async {
    _checkInitialized();
    try {
      final List<dynamic> backgrounds =
          await NosmaiFlutterPlatform.instance.getLocalBackgrounds();

      return backgrounds
          .map((bg) => NosmaiFilter.fromMap(Map<String, dynamic>.from(bg)))
          .toList();
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get local backgrounds',
        details: e.details?.toString(),
      );
    }
  }

  /// Get list of local beauty effects
  ///
  /// Returns only filters with filterType "beauty_effect".
  /// These are preset beauty filter combinations.
  ///
  /// Example:
  /// ```dart
  /// final beautyEffects = await NosmaiFlutter.instance.getLocalBeautyEffects();
  /// for (final beauty in beautyEffects) {
  ///   print('Beauty Effect: ${beauty.displayName}');
  /// }
  /// ```
  Future<List<NosmaiFilter>> getLocalBeautyEffects() async {
    _checkInitialized();
    try {
      final List<dynamic> beautyEffects =
          await NosmaiFlutterPlatform.instance.getLocalBeautyEffects();

      return beautyEffects
          .map((beauty) =>
              NosmaiFilter.fromMap(Map<String, dynamic>.from(beauty)))
          .toList();
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get local beauty effects',
        details: e.details?.toString(),
      );
    }
  }

  /// Get local interactive game packages.
  Future<List<NosmaiFilter>> getLocalGames() async {
    _checkInitialized();
    try {
      final games = await NosmaiFlutterPlatform.instance.getLocalGames();
      return games
          .map((game) => NosmaiFilter.fromMap(Map<String, dynamic>.from(game)))
          .toList();
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get local games',
        details: e.details?.toString(),
      );
    }
  }

  /// Clear the cached local-filter catalog.
  ///
  /// Deprecated: request a refreshed catalog with
  /// `getLocalFilters(forceRefresh: true)` or
  /// `getAllLocalFilters(forceRefresh: true)` instead.
  @Deprecated(
    'Use getLocalFilters(forceRefresh: true) or '
    'getAllLocalFilters(forceRefresh: true).',
  )
  Future<bool> clearLocalFiltersCache() async {
    _checkInitialized();
    return NosmaiFlutterPlatform.instance.clearLocalFiltersCache();
  }

  /// Clear the native filter cache.
  ///
  /// Retained for source compatibility. Prefer force-refresh catalog calls.
  @Deprecated(
    'Use getLocalFilters(forceRefresh: true) or '
    'getAllLocalFilters(forceRefresh: true).',
  )
  Future<void> clearCache() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.clearFilterCache();
  }

  /// Validate local filters and return detailed error/warning information
  ///
  /// Use this method to debug why filters may not be loading correctly.
  /// Returns a list of validation results for each filter folder found.
  ///
  /// Example:
  /// ```dart
  /// final results = await nosmaiFlutter.validateLocalFilters();
  /// for (final result in results) {
  ///   if (!result.isValid) {
  ///     print('ERROR ${result.folderName}: ${result.errors}');
  ///   } else if (result.warnings.isNotEmpty) {
  ///     print('WARNING ${result.folderName}: ${result.warnings}');
  ///   } else {
  ///     print('OK ${result.folderName}');
  ///   }
  /// }
  /// ```
  Future<List<FilterValidationResult>> validateLocalFilters() async {
    _checkInitialized();
    try {
      final List<dynamic> results =
          await NosmaiFlutterPlatform.instance.validateLocalFilters();

      return results
          .map((result) =>
              FilterValidationResult.fromMap(Map<String, dynamic>.from(result)))
          .toList();
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to validate local filters',
        details: e.details?.toString(),
      );
    }
  }

  /// Switch camera position
  ///
  /// Switches between front and back camera with built-in protection against
  /// rapid switching that could cause crashes.
  ///
  /// Returns true if camera switch was performed, false if ignored.
  Future<bool> switchCamera() async {
    const throttleDuration = Duration(milliseconds: 500);
    _checkInitialized();

    // Check if camera switching is in progress - silently ignore
    if (_isCameraSwitching) {
      return false;
    }

    // Check throttle timing - silently ignore rapid taps
    final now = DateTime.now();
    if (_lastSwitchTime != null &&
        now.difference(_lastSwitchTime!) < throttleDuration) {
      return false;
    }

    // Set switching state
    _isCameraSwitching = true;
    _lastSwitchTime = now;

    try {
      // Perform the camera switch directly
      final success = await NosmaiFlutterPlatform.instance.switchCamera();
      if (!success) {
        throw NosmaiError.camera(
          type: NosmaiErrorType.cameraSwitchFailed,
          message: 'Camera switch operation failed',
          details: 'The camera switch operation was unsuccessful',
        );
      }
      return true;
    } on PlatformException catch (e) {
      throw NosmaiError.camera(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Camera switch failed',
        details: e.details?.toString(),
      );
    } catch (e, stackTrace) {
      if (e is NosmaiError) rethrow;
      throw NosmaiError.general(
        type: NosmaiErrorType.cameraSwitchFailed,
        message: 'Failed to switch camera: ${e.toString()}',
        originalError: e,
        stackTrace: stackTrace,
      );
    } finally {
      // Always reset switching state
      _isCameraSwitching = false;
    }
  }

  /// Whether a camera switch operation is currently in progress
  static bool get isCameraSwitching => _isCameraSwitching;

  /// Remove all applied filters (AR effects + regular filters)
  /// Does NOT clear beauty effects or background segmentation
  Future<void> removeAllFilters() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.removeAllFilters();
  }

  /// Clear only the AR effect
  ///
  /// Keeps regular filter, beauty effects, and background segmentation intact.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.clearAREffect();
  /// ```
  Future<void> clearAREffect() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.clearAREffect();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to clear AR effect',
        details: e.details?.toString(),
      );
    }
  }

  /// Clear only the regular filter
  ///
  /// Keeps AR effect, beauty effects, games, and background segmentation intact.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.clearFilter();
  /// ```
  Future<void> clearFilter() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.clearFilter();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to clear filter',
        details: e.details?.toString(),
      );
    }
  }

  /// Clears active AR effects, filters, beauty effects, games, and background segmentation.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.clearAll();
  /// ```
  Future<void> clearAll() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.clearAll();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to clear all effects',
        details: e.details?.toString(),
      );
    }
  }

  /// Clean up and release all resources
  Future<void> cleanup() => _queueLifecycle(_cleanup);

  Future<void> _cleanup() async {
    if (_isDisposed) return;
    _cameraInitialization.value = null;
    _previewSession.value = null;

    // Do not set _isDisposed here; this is called during re-initialization.
    // Only dispose() should set _isDisposed = true

    try {
      final endingSession = _cameraSessionEndOperation;
      if (endingSession != null) {
        await endingSession.catchError((_) => false);
      }

      if (_isRecording) {
        await stopRecording().catchError((e) {
          return NosmaiRecordingResult(
              success: false, videoPath: null, duration: 0.0, fileSize: 0);
        });
      }

      if (_isProcessing) {
        await stopProcessing().catchError((e) {
          // Processing stop failed during cleanup
        });
      }

      if (_licenseScope != null || _isInitialized) {
        await NosmaiFlutterPlatform.instance.cleanup().catchError((e) {
          // Platform cleanup failed during cleanup - ignore error
        });
      }

      _licenseScope = null;
      _lastLicenseStatus = null;
      _isInitialized = false;
      _isProcessing = false;
      _isRecording = false;
      _activeOperations.clear();
    } catch (e) {
      // Cleanup error ignored
    }
  }

  /// Pause camera hardware
  ///
  /// Only stops the camera hardware while keeping SDK processing active.
  /// This is faster than cleanup() and allows instant resume.
  /// Use this for temporary tab switches (e.g., navigation between tabs).
  ///
  /// Returns true if paused successfully, false otherwise.
  Future<bool> pauseCamera() async {
    _checkInitialized();

    try {
      final result = await NosmaiFlutterPlatform.instance.pauseCamera();
      return result == true;
    } catch (_) {
      rethrow;
    }
  }

  /// Resume camera hardware
  ///
  /// Only restarts the camera hardware, SDK processing already active.
  /// This provides instant camera restart after pauseCamera().
  /// Use this when returning to camera tab after temporary navigation.
  ///
  /// Returns true if resumed successfully, false otherwise.
  Future<bool> resumeCamera() async {
    _checkInitialized();

    try {
      final result = await NosmaiFlutterPlatform.instance.resumeCamera();
      return result == true;
    } catch (_) {
      rethrow;
    }
  }

  /// Start video recording
  Future<bool> startRecording() async {
    _checkInitialized();

    if (_isRecording) {
      return true;
    }

    final success =
        await _trackOperation(NosmaiFlutterPlatform.instance.startRecording());

    if (success) {
      _isRecording = true;
    }

    return success;
  }

  /// Stop video recording
  Future<NosmaiRecordingResult> stopRecording() async {
    _checkInitialized();

    if (!_isRecording) {
      return const NosmaiRecordingResult(
        success: false,
        duration: 0,
        fileSize: 0,
        error: 'Not currently recording',
      );
    }

    try {
      final result =
          await _trackOperation(NosmaiFlutterPlatform.instance.stopRecording());

      _isRecording = false;

      final recordingResult =
          NosmaiRecordingResult.fromMap(Map<String, dynamic>.from(result));

      // Recording stopped

      return recordingResult;
    } catch (e) {
      _isRecording = false;
      return NosmaiRecordingResult(
        success: false,
        duration: 0,
        fileSize: 0,
        error: e.toString(),
      );
    }
  }

  /// Capture photo with applied filters
  Future<NosmaiPhotoResult> capturePhoto() async {
    _checkInitialized();
    try {
      final result = await NosmaiFlutterPlatform.instance.capturePhoto();
      return NosmaiPhotoResult.fromMap(result);
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to capture photo',
        details: e.toString(),
        originalError: e,
      ));
      return NosmaiPhotoResult(
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Detach camera view (for navigation cleanup)
  Future<void> detachCameraView() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.detachCameraView();
  }

  /// Safely end one camera screen without deinitializing the SDK.
  ///
  /// Await this before removing [NosmaiCameraPreview] from the widget tree. The
  /// native visual graph is retired while its old render target is still valid,
  /// so the next camera screen starts with a fresh preview-bound pipeline.
  Future<bool> endCameraSession() {
    _checkInitialized();

    final activeOperation = _cameraSessionEndOperation;
    if (activeOperation != null) return activeOperation;

    late final Future<bool> operation;
    operation = NosmaiFlutterPlatform.instance.endCameraSession().then((value) {
      _isProcessing = false;
      _isRecording = false;
      return value;
    }).whenComplete(() {
      if (identical(_cameraSessionEndOperation, operation)) {
        _cameraSessionEndOperation = null;
      }
    });
    _cameraSessionEndOperation = operation;
    return operation;
  }

  /// Reinitialize the preview (useful for navigation recovery)
  Future<void> reinitializePreview() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.reinitializePreview();
  }

  /// Save image data to device gallery
  Future<Map<String, dynamic>> saveImageToGallery(List<int> imageData,
      {String? name}) async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance
        .saveImageToGallery(imageData, name: name);
  }

  /// Save video file to device gallery
  Future<Map<String, dynamic>> saveVideoToGallery(String videoPath,
      {String? name}) async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance
        .saveVideoToGallery(videoPath, name: name);
  }

  Future<void> applyContourAndHighlighter({
    double contour = 0,
    double highlighter = 0,
  }) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.applyContourAndHighlighter(
      contour: _beautyStrength(contour, 2),
      highlighter: _beautyStrength(highlighter, 2),
    );
  }

  Future<void> applyFreckles(double quantity) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.applyFreckles(
      _beautyStrength(quantity, 1),
    );
  }

  Future<void> applyFoundation({
    NosmaiFoundationShade shade = NosmaiFoundationShade.honey,
    Color? color,
    double coverage = 0.5,
  }) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.applyFoundation(
      shade: shade,
      color: color,
      coverage: _beautyStrength(coverage, 1),
    );
  }

  Future<void> removeFoundation() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.removeFoundation();
  }

  Future<bool> prepareBeautyFilters() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.prepareBeautyFilters();
  }

  Future<bool> isBeautyPrepared() async {
    if (!_isInitialized || _isDisposed) return false;
    return await NosmaiFlutterPlatform.instance.isBeautyPrepared();
  }

  Future<void> setBeautyVisible(bool visible) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.setBeautyVisible(visible);
  }

  Future<bool> isBeautyVisible() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.isBeautyVisible();
  }

  double _beautyStrength(double value, double maximum) =>
      value.isFinite ? value.clamp(0.0, maximum).toDouble() : 0.0;

  // Built-in Filter Methods
  // All beauty/effect strengths use 0.0 (off) to 1.0 (maximum) on Flutter,
  // Android and iOS. Values are clamped; 0..10/0..100 are not auto-detected.
  /// Apply skin smoothing. [level] is 0.0 (off) to 1.0 (maximum).
  Future<void> applySkinSmoothing(double level) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .applySkinSmoothing(level.clamp(0.0, 1.0).toDouble());
  }

  /// Apply skin whitening. [level] is 0.0 (off) to 1.0 (maximum).
  Future<void> applySkinWhitening(double level) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .applySkinWhitening(level.clamp(0.0, 1.0).toDouble());
  }

  /// Apply adaptive tonal contour and highlights while preserving skin detail.
  /// [level] is 0.0 (off) to 1.0 (maximum).
  Future<void> applyContourHighlighter(double level) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .applyContourHighlighter(level.clamp(0.0, 1.0).toDouble());
  }

  /// Correct under-eye darkness while preserving natural skin texture.
  /// [level] is 0.0 (off) to 1.0 (maximum).
  Future<void> applyDarkCircleCorrector(double level) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .applyDarkCircleCorrector(level.clamp(0.0, 1.0).toDouble());
  }

  /// Apply brightness filter
  Future<void> applyBrightnessFilter(double brightness) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.applyBrightnessFilter(brightness);
  }

  /// Apply contrast filter
  Future<void> applyContrastFilter(double contrast) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.applyContrastFilter(contrast);
  }

  /// Apply RGB filter
  Future<void> applyRGBFilter(
      {required double red,
      required double green,
      required double blue}) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .applyRGBFilter(red: red, green: green, blue: blue);
  }

  /// Apply sharpening. [level] is 0.0 (off) to 1.0 (maximum).
  Future<void> applySharpening(double level) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .applySharpening(level.clamp(0.0, 1.0).toDouble());
  }

  /// Apply teeth whitening filter.
  ///
  /// [intensity] ranges 0.0 (off) to 1.0 (full). Uses inner-lip landmarks.
  /// Pass 0.0 to remove the effect.
  Future<void> applyTeethWhitening(double intensity) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .applyTeethWhitening(intensity.clamp(0.0, 1.0).toDouble());
  }

  /// Enable or disable grayscale. Disabling removes only grayscale.
  Future<void> setGrayscaleEnabled(bool enabled) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.setGrayscaleEnabled(enabled);
  }

  /// Apply grayscale filter. Use [setGrayscaleEnabled] for on/off control.
  Future<void> applyGrayscaleFilter() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.applyGrayscaleFilter();
  }

  /// Apply hue filter
  Future<void> applyHue(double hueAngle) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.applyHue(hueAngle);
  }

  /// Apply white balance filter
  Future<void> applyWhiteBalance(
      {required double temperature, required double tint}) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .applyWhiteBalance(temperature: temperature, tint: tint);
  }

  /// Adjust HSB (Hue, Saturation, Brightness)
  Future<void> adjustHSB(
      {required double hue,
      required double saturation,
      required double brightness}) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance
        .adjustHSB(hue: hue, saturation: saturation, brightness: brightness);
  }

  /// Remove all built-in filters
  Future<void> removeBuiltInFilters() async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.removeBuiltInFilters();
  }

  /// Legacy name-based removal retained for compatibility.
  ///
  /// Prefer [setGrayscaleEnabled] for grayscale and the dedicated removal
  /// methods for makeup. Native filter names and fallback behavior differ
  /// between platforms.
  @Deprecated(
    'Use setGrayscaleEnabled(false) or the dedicated effect removal methods.',
  )
  Future<void> removeBuiltInFilterByName(String filterName) async {
    _checkInitialized();
    await NosmaiFlutterPlatform.instance.removeBuiltInFilterByName(filterName);
  }

  /// Check if beauty filters are enabled
  Future<bool> isBeautyFilterEnabled() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.isBeautyEffectEnabled();
  }

  /// Check if cloud filters are enabled/available
  Future<bool> isCloudFilterEnabled() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.isCloudFilterEnabled();
  }

  // Flash and Torch Methods
  Future<bool> hasFlash() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.hasFlash();
  }

  Future<bool> hasTorch() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.hasTorch();
  }

  /// Sets the active camera's capture zoom, including preview and streamed output.
  /// With [relative], multiplies the current zoom by [factor].
  /// Returns the applied factor, or null when capture is unavailable.
  /// An absolute factor of 1.0 restores normal framing.
  Future<double?> setCameraZoom(double factor, {bool relative = false}) {
    if (!factor.isFinite || factor <= 0) {
      throw ArgumentError.value(factor, 'factor', 'Must be finite and positive');
    }
    _checkInitialized();
    return NosmaiFlutterPlatform.instance.setCameraZoom(factor, relative: relative);
  }

  Future<bool> setFlashMode(NosmaiFlashMode flashMode) async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.setFlashMode(flashMode);
  }

  Future<bool> setTorchMode(NosmaiTorchMode torchMode) async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.setTorchMode(torchMode);
  }

  Future<NosmaiFlashMode> getFlashMode() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.getFlashMode();
  }

  Future<NosmaiTorchMode> getTorchMode() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.getTorchMode();
  }

  // Background Segmentation Methods

  /// Check if advanced filters (background segmentation) are enabled in the license
  ///
  /// Returns true if background segmentation features are available with the current license.
  /// Use this to check before calling any background segmentation methods.
  ///
  /// Example:
  /// ```dart
  /// if (await nosmai.isAdvancedFiltersEnabled()) {
  ///   await nosmai.setBackgroundSegmentation(
  ///     NosmaiBackgroundSegmentationConfig.color(Colors.green),
  ///   );
  /// }
  /// ```
  Future<bool> isAdvancedFiltersEnabled() async {
    _checkInitialized();
    return await NosmaiFlutterPlatform.instance.isAdvancedFiltersEnabled();
  }

  /// Apply background segmentation with the given configuration
  ///
  /// Replaces the background with a solid color, image, or video.
  /// Use [NosmaiBackgroundSegmentationConfig] factory constructors for easy setup.
  ///
  /// Returns true if successful, false otherwise.
  ///
  /// **Available modes:**
  /// - `NosmaiBackgroundSegmentationConfig.color(Color)` - Solid color background
  /// - `NosmaiBackgroundSegmentationConfig.image(Uint8List)` - Image background
  /// - `NosmaiBackgroundSegmentationConfig.video(String)` - Video background
  ///
  /// Example:
  /// ```dart
  /// // Color background
  /// await nosmai.setBackgroundSegmentation(
  ///   NosmaiBackgroundSegmentationConfig.color(Colors.green),
  /// );
  ///
  /// // Image background
  /// final imageBytes = await loadImageBytes();
  /// await nosmai.setBackgroundSegmentation(
  ///   NosmaiBackgroundSegmentationConfig.image(imageBytes),
  /// );
  ///
  /// // Video background
  /// await nosmai.setBackgroundSegmentation(
  ///   NosmaiBackgroundSegmentationConfig.video('/path/to/video.mp4'),
  /// );
  /// ```
  Future<bool> setBackgroundSegmentation(
      NosmaiBackgroundSegmentationConfig config) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance
          .setBackgroundSegmentation(config);
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set background segmentation',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to set background segmentation',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Clear/disable background segmentation
  Future<bool> clearBackgroundSegmentation() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.clearBackgroundSegmentation();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to clear background segmentation',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to clear background segmentation',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  // Face Sticker Methods

  /// Pin an image or an animated GIF to the tracked face.
  ///
  /// The sticker rides the same renderer as `.nosmai` AR face effects, so it
  /// follows head movement, roll and distance with no per-frame work from the
  /// caller. It shares the AR slot with `.nosmai` effects: applying a sticker
  /// replaces an active effect, and [applyEffect] replaces the sticker. Built-in
  /// beauty and makeup are cleared as well, exactly as when an effect is
  /// applied. Remove it with [clearFaceSticker].
  ///
  /// [imageData] - The raw bytes of a PNG, JPEG or GIF file. An animated GIF
  /// plays on the face at its own timing, looping; the SDK handles the frames.
  /// Transparent margins are trimmed automatically.
  /// [anchor] - Landmark the sticker is measured from.
  /// [offsetX] - Fraction of face width; positive toward the subject's other
  /// cheek.
  /// [offsetY] - Fraction of face height; positive toward the forehead.
  /// [scale] - Width as a multiple of face width; `0` (default) uses the
  /// anchor's [NosmaiFaceStickerAnchor.defaultScale].
  /// [rotationDeg] - Clockwise on screen.
  /// [opacity] - 0..1.
  ///
  /// Returns true if the sticker is on the face, false otherwise.
  ///
  /// Example:
  /// ```dart
  /// final bytes = await rootBundle.load('assets/stickers/heart.gif');
  /// await nosmai.setFaceSticker(
  ///   bytes.buffer.asUint8List(),
  ///   anchor: NosmaiFaceStickerAnchor.aboveHead,
  /// );
  /// ```
  Future<bool> setFaceSticker(
    Uint8List imageData, {
    NosmaiFaceStickerAnchor anchor = NosmaiFaceStickerAnchor.center,
    double offsetX = 0.0,
    double offsetY = 0.0,
    double scale = 0.0,
    double rotationDeg = 0.0,
    double opacity = 1.0,
  }) async {
    _checkInitialized();
    if (imageData.isEmpty) {
      throw NosmaiError.general(
        type: NosmaiErrorType.invalidParameter,
        message: 'Face sticker image data is empty',
      );
    }
    try {
      return await NosmaiFlutterPlatform.instance.setFaceSticker(
        imageData,
        anchor: anchor,
        offsetX: offsetX,
        offsetY: offsetY,
        scale: scale,
        rotationDeg: rotationDeg,
        opacity: opacity.clamp(0.0, 1.0),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to apply face sticker',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to apply face sticker',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// [setFaceSticker] from a bundled Flutter asset (PNG, JPEG or GIF).
  ///
  /// Example:
  /// ```dart
  /// await nosmai.setFaceStickerAsset(
  ///   'assets/stickers/heart.gif',
  ///   anchor: NosmaiFaceStickerAnchor.forehead,
  /// );
  /// ```
  Future<bool> setFaceStickerAsset(
    String assetPath, {
    NosmaiFaceStickerAnchor anchor = NosmaiFaceStickerAnchor.center,
    double offsetX = 0.0,
    double offsetY = 0.0,
    double scale = 0.0,
    double rotationDeg = 0.0,
    double opacity = 1.0,
  }) async {
    _checkInitialized();
    final data = await rootBundle.load(assetPath);
    return setFaceSticker(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      anchor: anchor,
      offsetX: offsetX,
      offsetY: offsetY,
      scale: scale,
      rotationDeg: rotationDeg,
      opacity: opacity,
    );
  }

  /// Move, resize, rotate or fade the live face sticker.
  ///
  /// Cheap enough to call continuously from a gesture or slider: the image is
  /// already uploaded and is never re-decoded, and an animated sticker keeps
  /// playing. No-op when no sticker is active, so it can never disturb an
  /// applied `.nosmai` effect.
  ///
  /// Pass the **same [anchor] the sticker was applied with**: the offset is
  /// measured from the anchor, so an eye sticker moved with `center` would
  /// jump back to the middle of the face.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.setFaceStickerPlacement(
  ///   anchor: NosmaiFaceStickerAnchor.nose,
  ///   offsetY: 0.05, // a little above the tip
  ///   scale: 0.4,
  /// );
  /// ```
  Future<void> setFaceStickerPlacement({
    required NosmaiFaceStickerAnchor anchor,
    double offsetX = 0.0,
    double offsetY = 0.0,
    double scale = 0.0,
    double rotationDeg = 0.0,
    double opacity = 1.0,
  }) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.setFaceStickerPlacement(
        anchor: anchor,
        offsetX: offsetX,
        offsetY: offsetY,
        scale: scale,
        rotationDeg: rotationDeg,
        opacity: opacity.clamp(0.0, 1.0),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to update face sticker placement',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove the face sticker. No-op when no sticker is active.
  ///
  /// [clearAREffect], [removeAllFilters] and [clearAll] remove it too.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.clearFaceSticker();
  /// ```
  Future<void> clearFaceSticker() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.clearFaceSticker();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to clear face sticker',
        details: e.details?.toString(),
      );
    }
  }

  /// True while a face sticker holds the AR slot.
  ///
  /// While it does, [NosmaiActiveEffects.activeEffectPath] is null even though
  /// the slot is occupied; use this, or
  /// [NosmaiActiveEffects.hasFaceSticker] from [onActiveEffectsChanged].
  Future<bool> isFaceStickerActive() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.isFaceStickerActive();
    } on PlatformException catch (_) {
      return false;
    }
  }

  // Lipstick Methods

  /// Apply lipstick with style and color index
  ///
  /// Applies lipstick effect with the specified style and color from
  /// Apply lipstick with specified style
  ///
  /// [style] - Lipstick texture style (classic, matte, natural)
  /// [intensity] - Opacity/intensity from 0.0 to 1.0 (default: 0.5)
  ///
  /// Returns true if successful, false otherwise.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.applyLipstick(
  ///   style: NosmaiLipstickStyle.matte,
  ///   intensity: 0.8,
  /// );
  /// ```
  Future<bool> applyLipstick({
    required NosmaiLipstickStyle style,
    double intensity = 0.5,
    Color? color,
  }) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.applyLipstick(
        style: style,
        intensity: _beautyStrength(intensity, 2.0),
        color: color,
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to apply lipstick',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(
        NosmaiError.general(
          type: NosmaiErrorType.platformError,
          message: 'Failed to apply lipstick',
          details: e.toString(),
          originalError: e,
        ),
      );
      rethrow;
    }
  }

  /// Set lipstick intensity/opacity
  ///
  /// Adjusts the intensity of currently applied lipstick.
  ///
  /// [intensity] - Value from 0.0 (invisible) to 1.0 (full)
  ///
  /// Example:
  /// ```dart
  /// await nosmai.setLipstickIntensity(0.5);
  /// ```
  Future<void> setLipstickIntensity(double intensity) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.setLipstickIntensity(
        _beautyStrength(intensity, 2.0),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set lipstick intensity',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove lipstick effect
  ///
  /// Removes the currently applied lipstick effect.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.removeLipstick();
  /// ```
  Future<void> removeLipstick() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeLipstick();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove lipstick',
        details: e.details?.toString(),
      );
    }
  }

  /// Check if lipstick is currently applied
  ///
  /// Returns true if lipstick effect is active.
  ///
  /// Example:
  /// ```dart
  /// if (await nosmai.hasLipstick()) {
  ///   print('Lipstick is applied');
  /// }
  /// ```
  Future<bool> hasLipstick() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.hasLipstick();
    } catch (_) {
      rethrow;
    }
  }

  /// Get available predefined lipstick colors (for reference only)
  ///
  /// Returns a list of available lipstick colors in the SDK.
  /// Note: The default color is automatically applied with [applyLipstick].
  ///
  /// Each color contains:
  /// - 'name': Color name (String)
  /// - 'r', 'g', 'b': RGB values (0.0 - 1.0)
  ///
  /// Example:
  /// ```dart
  /// final colors = await nosmai.getLipstickColors();
  /// for (var i = 0; i < colors.length; i++) {
  ///   print('Color $i: ${colors[i]['name']}');
  /// }
  /// ```
  Future<List<Map<String, dynamic>>> getLipstickColors() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.getLipstickColors();
    } catch (_) {
      rethrow;
    }
  }

  // Eyeshadow Methods

  /// Apply eyeshadow with specified style
  ///
  /// [style] - Eyeshadow style (smokey, shimmer, natural)
  /// [intensity] - Opacity/intensity from 0.0 to 1.0 (default: 0.5)
  ///
  /// Returns true if successful, false otherwise.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.applyEyeshadow(
  ///   style: NosmaiEyeshadowStyle.smokey,
  ///   intensity: 0.6,
  /// );
  /// ```
  Future<bool> applyEyeshadow({
    required NosmaiEyeshadowStyle style,
    double intensity = 0.5,
    Color? color,
  }) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.applyEyeshadow(
        style: style,
        intensity: _beautyStrength(intensity, 1.0),
        color: color,
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to apply eyeshadow',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(
        NosmaiError.general(
          type: NosmaiErrorType.platformError,
          message: 'Failed to apply eyeshadow',
          details: e.toString(),
          originalError: e,
        ),
      );
      rethrow;
    }
  }

  /// Set eyeshadow intensity
  ///
  /// [intensity] - Value from 0.0 (invisible) to 1.0 (full)
  Future<void> setEyeshadowIntensity(double intensity) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance
          .setEyeshadowIntensity(intensity.clamp(0.0, 1.0));
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set eyeshadow intensity',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove eyeshadow effect
  Future<void> removeEyeshadow() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeEyeshadow();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove eyeshadow',
        details: e.details?.toString(),
      );
    }
  }

  /// Check if eyeshadow is currently applied
  Future<bool> hasEyeshadow() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.hasEyeshadow();
    } catch (_) {
      rethrow;
    }
  }

  // Blusher Methods

  /// Apply blusher with specified style
  ///
  /// [style] - Blusher style (round, contour, natural)
  /// [intensity] - Opacity/intensity from 0.0 to 1.0 (default: 0.5)
  ///
  /// Returns true if successful, false otherwise.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.applyBlusher(
  ///   style: NosmaiBlusherStyle.natural,
  ///   intensity: 0.5,
  /// );
  /// ```
  Future<bool> applyBlusher({
    required NosmaiBlusherStyle style,
    double intensity = 0.5,
    Color? color,
  }) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.applyBlusher(
        style: style,
        intensity: _beautyStrength(intensity, 2.0),
        color: color,
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to apply blusher',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(
        NosmaiError.general(
          type: NosmaiErrorType.platformError,
          message: 'Failed to apply blusher',
          details: e.toString(),
          originalError: e,
        ),
      );
      rethrow;
    }
  }

  /// Set blusher intensity
  ///
  /// [intensity] - Value from 0.0 (invisible) to 1.0 (full)
  Future<void> setBlusherIntensity(double intensity) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.setBlusherIntensity(
        _beautyStrength(intensity, 2.0),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set blusher intensity',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove blusher effect
  Future<void> removeBlusher() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeBlusher();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove blusher',
        details: e.details?.toString(),
      );
    }
  }

  /// Check if blusher is currently applied
  Future<bool> hasBlusher() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.hasBlusher();
    } catch (_) {
      rethrow;
    }
  }

  // Eyelash Methods

  /// Apply eyelash with specified style
  ///
  /// [style] - Eyelash style (natural, dramatic, wispy)
  /// [intensity] - Opacity/intensity from 0.0 to 1.0 (default: 0.5)
  ///
  /// Returns true if successful, false otherwise.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.applyEyelash(
  ///   style: NosmaiEyelashStyle.dramatic,
  ///   intensity: 0.8,
  /// );
  /// ```
  Future<bool> applyEyelash({
    required NosmaiEyelashStyle style,
    double intensity = 0.5,
  }) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.applyEyelash(
        style: style,
        intensity: intensity.clamp(0.0, 1.0),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to apply eyelash',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to apply eyelash',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Set eyelash intensity
  ///
  /// [intensity] - Value from 0.0 (invisible) to 1.0 (full)
  Future<void> setEyelashIntensity(double intensity) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance
          .setEyelashIntensity(intensity.clamp(0.0, 1.0));
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set eyelash intensity',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove eyelash effect
  Future<void> removeEyelash() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeEyelash();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove eyelash',
        details: e.details?.toString(),
      );
    }
  }

  /// Check if eyelash is currently applied
  Future<bool> hasEyelash() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.hasEyelash();
    } catch (_) {
      rethrow;
    }
  }

  // Eyebrow Methods

  /// Apply eyebrow with specified style
  ///
  /// [style] - Eyebrow style (natural, bold, arched)
  /// [intensity] - Opacity/intensity from 0.0 to 1.0 (default: 0.5)
  ///
  /// Returns true if successful, false otherwise.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.applyEyebrow(
  ///   style: NosmaiEyebrowStyle.bold,
  ///   intensity: 0.7,
  /// );
  /// ```
  Future<bool> applyEyebrow({
    required NosmaiEyebrowStyle style,
    double intensity = 0.5,
    Color? color,
  }) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.applyEyebrow(
        style: style,
        intensity: _beautyStrength(intensity, 1.0),
        color: color,
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to apply eyebrow',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(
        NosmaiError.general(
          type: NosmaiErrorType.platformError,
          message: 'Failed to apply eyebrow',
          details: e.toString(),
          originalError: e,
        ),
      );
      rethrow;
    }
  }

  /// Set eyebrow intensity
  ///
  /// [intensity] - Value from 0.0 (invisible) to 1.0 (full)
  Future<void> setEyebrowIntensity(double intensity) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance
          .setEyebrowIntensity(intensity.clamp(0.0, 1.0));
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set eyebrow intensity',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove eyebrow effect
  Future<void> removeEyebrow() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeEyebrow();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove eyebrow',
        details: e.details?.toString(),
      );
    }
  }

  /// Check if eyebrow is currently applied
  Future<bool> hasEyebrow() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.hasEyebrow();
    } catch (_) {
      rethrow;
    }
  }

  // Face Morphing Methods

  /// Set face slim level
  ///
  /// [level] - 0.0 (none) to 1.0 (maximum slimming)
  ///
  /// Example:
  /// ```dart
  /// await nosmai.setFaceSlimLevel(0.3);
  /// ```
  Future<void> setFaceSlimLevel(double level) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance
          .setFaceSlimLevel(level.clamp(0.0, 1.0));
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set face slim level',
        details: e.details?.toString(),
      );
    }
  }

  /// Set eye size level
  ///
  /// [level] - 0.0 (normal) to 1.0 (maximum enlargement)
  ///
  /// Example:
  /// ```dart
  /// await nosmai.setEyeSizeLevel(0.4);
  /// ```
  Future<void> setEyeSizeLevel(double level) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance
          .setEyeSizeLevel(level.clamp(0.0, 1.0));
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set eye size level',
        details: e.details?.toString(),
      );
    }
  }

  /// Set nose slim level
  ///
  /// [level] - 0.0 (none) to 1.0 (maximum slimming)
  ///
  /// Example:
  /// ```dart
  /// await nosmai.setNoseSlimLevel(0.2);
  /// ```
  Future<void> setNoseSlimLevel(double level) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance
          .setNoseSlimLevel(level.clamp(0.0, 1.0));
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set nose slim level',
        details: e.details?.toString(),
      );
    }
  }

  /// Set any supported face reshape using the cross-platform signed contract.
  ///
  /// [value] is clamped to `-1.0...1.0`; `0.0` is neutral and negative values
  /// apply the opposite direction. The same type ids and values are used on
  /// Android, iOS, Flutter, and React Native.
  Future<void> setReshape({
    required NosmaiReshapeType type,
    required double value,
  }) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.setReshape(
        type: type,
        value: value.clamp(-1.0, 1.0).toDouble(),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set face reshape',
        details: e.details?.toString(),
      );
    }
  }

  /// Adjust lip size (`-1.0...1.0`, `0.0` is neutral).
  Future<void> setLipSizeLevel(double level) =>
      setReshape(type: NosmaiReshapeType.lip, value: level);

  /// Adjust chin size (`-1.0...1.0`, `0.0` is neutral).
  Future<void> setChinSizeLevel(double level) =>
      setReshape(type: NosmaiReshapeType.chin, value: level);

  /// Move eyebrows down/up (`-1.0...1.0`, `0.0` is neutral).
  Future<void> setEyebrowPositionLevel(double level) =>
      setReshape(type: NosmaiReshapeType.brow, value: level);

  /// Adjust eyebrow thickness (`-1.0...1.0`, `0.0` is neutral).
  Future<void> setEyebrowThicknessLevel(double level) =>
      setReshape(type: NosmaiReshapeType.browThickness, value: level);

  /// Adjust jawline shape (`-1.0...1.0`, `0.0` is neutral).
  Future<void> setJawlineLevel(double level) =>
      setReshape(type: NosmaiReshapeType.jaw, value: level);

  /// Adjust mouth width (`-1.0...1.0`, `0.0` is neutral).
  Future<void> setMouthWidthLevel(double level) =>
      setReshape(type: NosmaiReshapeType.mouthWidth, value: level);

  /// Adjust forehead size (`-1.0...1.0`, `0.0` is neutral).
  Future<void> setForeheadSizeLevel(double level) =>
      setReshape(type: NosmaiReshapeType.forehead, value: level);

  /// Remove all face morphing effects
  ///
  /// Resets face slim, eye size, nose slim, and all morphing to default.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.removeAllMorphing();
  /// ```
  Future<void> removeAllMorphing() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeAllMorphing();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove morphing',
        details: e.details?.toString(),
      );
    }
  }

  // Eye Coloring Methods

  /// Set eye color using Flutter Color
  ///
  /// [color] - Flutter Color (e.g., Colors.blue, Color(0xFF2196F3))
  /// [intensity] - 0.0 (none) to 1.0 (full), default 0.5
  ///
  /// Example:
  /// ```dart
  /// // Blue eyes
  /// await nosmai.setEyeColor(Colors.blue);
  ///
  /// // Green eyes with custom intensity
  /// await nosmai.setEyeColor(Colors.green, intensity: 0.7);
  ///
  /// // Custom color
  /// await nosmai.setEyeColor(Color(0xFF8B4513)); // Hazel
  /// ```
  Future<bool> setEyeColor(Color color, {double intensity = 0.5}) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.setEyeColor(
        r: color.r,
        g: color.g,
        b: color.b,
        intensity: intensity.clamp(0.0, 1.0),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set eye color',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to set eye color',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Set eye color intensity
  ///
  /// [intensity] - 0.0 (none) to 1.0 (full)
  ///
  /// Example:
  /// ```dart
  /// await nosmai.setEyeColorIntensity(0.6);
  /// ```
  Future<void> setEyeColorIntensity(double intensity) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance
          .setEyeColorIntensity(intensity.clamp(0.0, 1.0));
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set eye color intensity',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove eye coloring effect
  ///
  /// Example:
  /// ```dart
  /// await nosmai.removeEyeColoring();
  /// ```
  Future<void> removeEyeColoring() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeEyeColoring();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove eye coloring',
        details: e.details?.toString(),
      );
    }
  }

  // Hair Coloring Methods

  /// Enable hair colouring with the given [color] and [intensity].
  ///
  /// The hair matte comes from the SDK's hair segmentation model, which runs
  /// on its own thread; the first coloured frame appears once the model has
  /// warmed up. Calling this again only changes the colour / intensity.
  ///
  /// [intensity] - 0.0 (invisible) to 1.0 (full), default 0.6
  ///
  /// Example:
  /// ```dart
  /// await nosmai.setHairColor(const Color(0xFFB35933)); // auburn
  /// await nosmai.setHairColor(Colors.blue, intensity: 0.8);
  /// ```
  Future<bool> setHairColor(Color color, {double intensity = 0.6}) async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.setHairColor(
        r: color.r,
        g: color.g,
        b: color.b,
        intensity: intensity.clamp(0.0, 1.0),
      );
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set hair color',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to set hair color',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Set hair colour intensity
  ///
  /// [intensity] - 0.0 (invisible) to 1.0 (full)
  Future<void> setHairColorIntensity(double intensity) async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance
          .setHairColorIntensity(intensity.clamp(0.0, 1.0));
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set hair color intensity',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove the hair colouring effect. The segmentation model goes idle.
  Future<void> removeHairColoring() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeHairColoring();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove hair coloring',
        details: e.details?.toString(),
      );
    }
  }

  /// Whether hair colouring is currently enabled.
  ///
  /// Returns false on a native binary that predates the hair API.
  Future<bool> isHairColoringActive() async {
    _checkInitialized();
    try {
      return await NosmaiFlutterPlatform.instance.isHairColoringActive();
    } on PlatformException {
      return false;
    }
  }

  // Utility Methods

  /// Remove all makeup effects
  ///
  /// Removes lipstick, eyeshadow, blusher, eyelash, and eyebrow.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.removeAllMakeup();
  /// ```
  Future<void> removeAllMakeup() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeAllMakeup();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove all makeup',
        details: e.details?.toString(),
      );
    }
  }

  /// Remove all beauty effects
  ///
  /// Removes all makeup + face morphing + eye coloring.
  ///
  /// Example:
  /// ```dart
  /// await nosmai.removeAllBeautyEffects();
  /// ```
  Future<void> removeAllBeautyEffects() async {
    _checkInitialized();
    try {
      await NosmaiFlutterPlatform.instance.removeAllBeautyEffects();
    } on PlatformException catch (e) {
      throw NosmaiError.general(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to remove all beauty effects',
        details: e.details?.toString(),
      );
    }
  }

  // Effect Parameter Control Methods
  /// Get all available parameters for the currently loaded effect
  ///
  /// Returns a list of [FilterParameter] objects containing metadata about
  /// each adjustable parameter in the active .nosmai filter.
  ///
  /// Returns an empty list if:
  /// - No effect is currently active
  /// - The active effect has no adjustable parameters
  /// - An error occurs during retrieval
  ///
  /// Example:
  /// ```dart
  /// final params = await nosmai.getEffectParameters();
  /// for (var param in params) {
  ///   print('Parameter: ${param.name}, Type: ${param.type}, Default: ${param.defaultValue}');
  /// }
  /// ```
  Future<List<FilterParameter>> getEffectParameters() async {
    _checkInitialized();
    try {
      final List<dynamic> parameters =
          await NosmaiFlutterPlatform.instance.getEffectParameters();
      return parameters
          .map((param) =>
              FilterParameter.fromMap(Map<String, dynamic>.from(param)))
          .toList();
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get effect parameters',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to get effect parameters',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Get the current value of a specific parameter in the active effect
  ///
  /// Returns the current float value of the specified parameter.
  /// Throws [NosmaiError] if the parameter is not found or no effect is active.
  ///
  /// [parameterName] The name of the parameter to query
  ///
  /// Example:
  /// ```dart
  /// final intensity = await nosmai.getEffectParameterValue('intensity');
  /// print('Current intensity: $intensity');
  /// ```
  Future<double> getEffectParameterValue(String parameterName) async {
    _checkInitialized();
    try {
      final value = await NosmaiFlutterPlatform.instance
          .getEffectParameterValue(parameterName);
      return value;
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to get effect parameter value',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to get effect parameter value',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Set a float parameter value for the currently loaded effect
  ///
  /// Updates the specified parameter with a new value in real-time.
  /// The change is applied immediately to the active filter.
  ///
  /// Returns true if successful, false if:
  /// - Parameter is not found
  /// - No effect is currently active
  /// - Parameter type is not float
  /// - An error occurs during update
  ///
  /// [parameterName] The name of the parameter to set
  /// [value] The float value to set
  ///
  /// Example:
  /// ```dart
  /// // Set intensity to 0.8
  /// final success = await nosmai.setEffectParameter('intensity', 0.8);
  /// if (success) {
  ///   print('Parameter updated successfully');
  /// }
  /// ```
  Future<bool> setEffectParameter(String parameterName, double value) async {
    _checkInitialized();
    try {
      final success = await NosmaiFlutterPlatform.instance
          .setEffectParameter(parameterName, value);
      return success;
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set effect parameter',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to set effect parameter',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Set a string parameter value for the currently loaded effect
  ///
  /// Updates the specified string parameter with a new value in real-time.
  /// This is useful for text overlays, captions, and other string-based parameters.
  /// The change is applied immediately to the active filter.
  ///
  /// Returns true if successful, false if:
  /// - Parameter is not found
  /// - No effect is currently active
  /// - Parameter type is not string
  /// - An error occurs during update
  ///
  /// [parameterName] The name of the parameter to set
  /// [value] The string value to set
  ///
  /// Example:
  /// ```dart
  /// // Set header text to "Hello World"
  /// final success = await nosmai.setEffectParameterString('headerText', 'Hello World');
  /// if (success) {
  ///   print('Text updated successfully');
  /// }
  /// ```
  Future<bool> setEffectParameterString(
      String parameterName, String value) async {
    _checkInitialized();
    try {
      final success = await NosmaiFlutterPlatform.instance
          .setEffectParameterString(parameterName, value);
      return success;
    } on PlatformException catch (e) {
      throw NosmaiError.filter(
        type: _parseErrorType(e.code),
        message: e.message ?? 'Failed to set effect parameter string',
        details: e.details?.toString(),
      );
    } catch (e) {
      _errorController?.add(NosmaiError.general(
        type: NosmaiErrorType.platformError,
        message: 'Failed to set effect parameter string',
        details: e.toString(),
        originalError: e,
      ));
      rethrow;
    }
  }

  /// Dispose of stream controllers and clean up all resources
  void dispose() {
    // Also invalidate an initialize() queued between two dispose() calls.
    _disposeGeneration++;
    _cameraInitialization.value = null;
    _previewSession.value = null;
    if (_isDisposed) return;

    _isDisposed = true;

    unawaited(_queueLifecycle(_performAsyncCleanup));

    _errorController?.close();
    _downloadProgressController?.close();
    _recordingProgressController?.close();
    _licenseStatusController?.close();
    _activeEffectsController?.close();
    _gameEventController?.close();

    _errorController = null;
    _downloadProgressController = null;
    _recordingProgressController = null;
    _licenseStatusController = null;
    _activeEffectsController = null;
    _gameEventController = null;
  }

  /// Internal async cleanup
  Future<void> _performAsyncCleanup() async {
    final platform = NosmaiFlutterPlatform.instance;

    final endingSession = _cameraSessionEndOperation;
    if (endingSession != null) {
      try {
        await endingSession.timeout(const Duration(seconds: 6));
      } catch (_) {
        // Continue permanent cleanup if route teardown did not complete.
      }
    }

    if (_isRecording) {
      try {
        await platform.stopRecording().timeout(const Duration(seconds: 5));
      } catch (_) {
        // Continue cleanup even if recording shutdown fails.
      }
    }

    if (_isProcessing) {
      try {
        await platform.stopProcessing().timeout(const Duration(seconds: 3));
      } catch (_) {
        // Continue cleanup even if processing shutdown fails.
      }
    }

    if (_licenseScope != null || _isInitialized) {
      try {
        await platform.cleanup().timeout(const Duration(seconds: 5));
      } catch (_) {
        // Native cleanup is best-effort during dispose.
      }
    }

    _licenseScope = null;
    _lastLicenseStatus = null;
    _isInitialized = false;
    _isProcessing = false;
    _isRecording = false;
    _activeOperations.clear();
  }

  /// Check if SDK is initialized and not disposed
  void _checkInitialized() {
    if (_isDisposed) {
      throw NosmaiError.general(
        type: NosmaiErrorType.stateError,
        message: 'NosmaiFlutter instance has been disposed',
        details:
            'Call NosmaiFlutter.initialize() again to reinitialize the SDK',
      );
    }
    if (!_isInitialized) {
      throw NosmaiError.general(
        type: NosmaiErrorType.sdkNotInitialized,
        message: 'NosmaiFlutter must be initialized before use',
        details: 'Call NosmaiFlutter.initialize() first to initialize the SDK',
      );
    }
  }

  /// Internal helper to track async operations
  Future<T> _trackOperation<T>(Future<T> operation) {
    if (_isDisposed) {
      return Future.error(
          StateError('Cannot perform operation on disposed instance'));
    }

    _activeOperations.add(operation);

    return operation.whenComplete(() {
      _activeOperations.remove(operation);
    });
  }

  /// Helper function to parse error type from platform error code
  NosmaiErrorType _parseErrorType(String code) {
    switch (code.toUpperCase()) {
      case 'INVALID_LICENSE':
      case 'LICENSE_INVALID':
        return NosmaiErrorType.invalidLicense;
      case 'LICENSE_EXPIRED':
        return NosmaiErrorType.licenseExpired;
      case 'CAMERA_PERMISSION_DENIED':
        return NosmaiErrorType.cameraPermissionDenied;
      case 'CAMERA_UNAVAILABLE':
        return NosmaiErrorType.cameraUnavailable;
      case 'CAMERA_CONFIG_ERROR':
      case 'CAMERA_CONFIGURATION_FAILED':
        return NosmaiErrorType.cameraConfigurationFailed;
      case 'CAMERA_SWITCH_ERROR':
      case 'CAMERA_SWITCH_FAILED':
        return NosmaiErrorType.cameraSwitchFailed;
      case 'FILTER_NOT_FOUND':
        return NosmaiErrorType.filterNotFound;
      case 'FILTER_LOAD_ERROR':
        return NosmaiErrorType.filterLoadFailed;
      case 'FILTER_DOWNLOAD_ERROR':
      case 'DOWNLOAD_ERROR':
      case 'DOWNLOAD_PATH_ERROR':
      case 'DOWNLOAD_PATH_MISSING':
      case 'DOWNLOAD_UNKNOWN_ERROR':
        return NosmaiErrorType.filterDownloadFailed;
      case 'RECORDING_PERMISSION_DENIED':
        return NosmaiErrorType.recordingPermissionDenied;
      case 'RECORDING_STORAGE_FULL':
        return NosmaiErrorType.recordingStorageFull;
      case 'RECORDING_FAILED':
        return NosmaiErrorType.recordingWriteFailed;
      case 'RECORDING_IN_PROGRESS':
        return NosmaiErrorType.recordingInProgress;
      case 'NOT_INITIALIZED':
        return NosmaiErrorType.sdkNotInitialized;
      case 'OPERATION_TIMEOUT':
        return NosmaiErrorType.operationTimeout;
      case 'PLATFORM_ERROR':
        return NosmaiErrorType.platformError;
      case 'NETWORK_ERROR':
      case 'NETWORK_UNAVAILABLE':
        return NosmaiErrorType.networkError;
      case 'FILTER_DISCOVERY_FAILED':
      case 'FILTER_PROCESSING_FAILED':
      case 'CLOUD_FILTER_PROCESSING_FAILED':
      case 'CLOUD_FILTERS_NOT_AVAILABLE':
        return NosmaiErrorType.filterLoadFailed;
      case 'INVALID_FILTER_ID':
      case 'INVALID_EFFECT_PATH':
        return NosmaiErrorType.invalidParameter;
      case 'EFFECT_APPLY_FAILED':
      case 'REMOVE_FILTERS_ERROR':
        return NosmaiErrorType.filterLoadFailed;
      case 'INVALID_PARAMETER':
        return NosmaiErrorType.invalidParameter;
      default:
        return NosmaiErrorType.unknown;
    }
  }
}

/// Internal native-event delivery; not exported by nosmai_effects_sdk.dart.
///
/// Shares this Dart library with NosmaiFlutter to access its private state
/// without exposing event injection methods on the public singleton.
@internal
abstract final class NosmaiNativeEvents {
  static void error(NosmaiError error) {
    final inst = NosmaiFlutter.instance;
    if (inst._isDisposed) return;
    inst._errorController ??= StreamController<NosmaiError>.broadcast();
    inst._errorController!.add(error);
  }

  static void downloadProgress(NosmaiDownloadProgress progress) {
    final inst = NosmaiFlutter.instance;
    if (inst._isDisposed) return;
    inst._downloadProgressController ??=
        StreamController<NosmaiDownloadProgress>.broadcast();
    inst._downloadProgressController!.add(progress);
  }

  static void recordingProgress(double durationSeconds) {
    final inst = NosmaiFlutter.instance;
    if (inst._isDisposed) return;
    inst._recordingProgressController ??= StreamController<double>.broadcast();
    inst._recordingProgressController!.add(durationSeconds);
  }

  static void licenseStatus(NosmaiLicenseStatus status) {
    final inst = NosmaiFlutter.instance;
    if (inst._isDisposed) return;
    inst._lastLicenseStatus = status;
    if (status != NosmaiLicenseStatus.valid) {
      if (inst._isInitialized) _cameraInitialization.value = false;
      inst._isInitialized = false;
      _previewSession.value = null;
    }
    inst._licenseStatusController ??=
        StreamController<NosmaiLicenseStatus>.broadcast();
    inst._licenseStatusController!.add(status);
  }

  static void activeEffects(NosmaiActiveEffects state) {
    final inst = NosmaiFlutter.instance;
    if (inst._isDisposed) return;
    inst._activeEffectsController ??=
        StreamController<NosmaiActiveEffects>.broadcast();
    inst._activeEffectsController!.add(state);
  }

  static void gameEvent(NosmaiGameEvent event) {
    final inst = NosmaiFlutter.instance;
    if (inst._isDisposed || event.event.isEmpty) return;
    inst._gameEventController?.add(event);
  }

  /// Keep Dart lifecycle state aligned when the native preview owns teardown.
  static void processingStopped() {
    final inst = NosmaiFlutter.instance;
    if (inst._isDisposed) return;
    inst._isProcessing = false;
    inst._isRecording = false;
  }
}
