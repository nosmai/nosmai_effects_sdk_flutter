import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nosmai_effects_sdk/src/platform/method_channel.dart';
import 'package:nosmai_effects_sdk/src/types/enums.dart';
import 'package:nosmai_effects_sdk/src/types/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('nosmai_camera_sdk');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late MethodChannelNosmaiFlutter platform;

  setUp(() {
    platform = MethodChannelNosmaiFlutter();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
      'camera zoom forwards absolute and relative factors and returns the applied zoom',
      () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return calls.length == 1 ? 2.0 : null;
    });
    expect(await platform.setCameraZoom(2.5), 2.0);
    expect(await platform.setCameraZoom(1.25, relative: true), isNull);
    expect(
        calls.map((call) => call.method), ['setCameraZoom', 'setCameraZoom']);
    expect(calls.map((call) => call.arguments), [
      {'factor': 2.5, 'relative': false},
      {'factor': 1.25, 'relative': true},
    ]);
  });

  test('initialization propagates a native platform error', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'INVALID_LICENSE');
    });

    await expectLater(
      platform.initWithLicense('invalid'),
      throwsA(
        isA<PlatformException>()
            .having((error) => error.code, 'code', 'INVALID_LICENSE'),
      ),
    );
  });

  test('built-in strengths cross the channel as normalized values', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });

    await platform.applySkinSmoothing(0.75);
    await platform.applySkinWhitening(0.4);
    await platform.applyContourHighlighter(0.55);
    await platform.applyDarkCircleCorrector(0.35);
    await platform.applySharpening(0.6);
    await platform.applyTeethWhitening(0.8);

    expect(calls[0].arguments, {'level': 0.75});
    expect(calls[1].arguments, {'level': 0.4});
    expect(calls[2].arguments, {'level': 0.55});
    expect(calls[3].arguments, {'level': 0.35});
    expect(calls[4].arguments, {'level': 0.6});
    expect(calls[5].arguments, {'intensity': 0.8});
  });

  test('signed reshape uses stable cross-platform ids and values', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });

    await platform.setReshape(
      type: NosmaiReshapeType.lip,
      value: 0.4,
    );
    await platform.setReshape(
      type: NosmaiReshapeType.jaw,
      value: -0.35,
    );
    await platform.setReshape(
      type: NosmaiReshapeType.forehead,
      value: 0.2,
    );

    expect(calls[0].method, 'setReshape');
    expect(calls[0].arguments, {'type': 0, 'value': 0.4});
    expect(calls[1].arguments, {'type': 7, 'value': -0.35});
    expect(calls[2].arguments, {'type': 9, 'value': 0.2});
    expect(
      NosmaiReshapeType.values.map((type) => type.value),
      orderedEquals(List<int>.generate(10, (index) => index)),
    );
  });

  test('cloud filters propagate network errors', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'NETWORK_UNAVAILABLE');
    });

    await expectLater(
      platform.getCloudFiltersWithOptions(
        filterType: NosmaiCloudFilterType.effects,
        page: 1,
        limit: 20,
        fetchAllPages: false,
      ),
      throwsA(
        isA<PlatformException>()
            .having((error) => error.code, 'code', 'NETWORK_UNAVAILABLE'),
      ),
    );
  });

  test('cloud filters send the default catalog version', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getCloudFilters');
      expect(call.arguments['version'], '2.0.0');
      return <String, dynamic>{'filters': <dynamic>[], 'pagination': null};
    });

    await platform.getCloudFiltersWithOptions();
  });

  test('beauty cloud filters use the canonical API bucket', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getCloudFilters');
      expect(call.arguments['filterType'], 'beauty_effect');
      return <String, dynamic>{'filters': <dynamic>[], 'pagination': null};
    });

    await platform.getCloudFiltersWithOptions(
      filterType: NosmaiCloudFilterType.beautyEffect,
      page: 1,
      fetchAllPages: false,
    );
  });

  test('game cloud filters use the games API bucket', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getCloudFilters');
      expect(call.arguments['filterType'], 'games');
      return <String, dynamic>{'filters': <dynamic>[], 'pagination': null};
    });

    await platform.getCloudFiltersWithOptions(
      filterType: NosmaiCloudFilterType.games,
      page: 1,
      fetchAllPages: false,
    );
  });

  test('avatar queries use one category and preserve paging', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return <String, dynamic>{'filters': <dynamic>[], 'pagination': null};
    });

    await platform.getCloudFiltersWithOptions(
      filterType: NosmaiCloudFilterType.avatars,
      page: 2,
      limit: 12,
      fetchAllPages: false,
    );
    expect(calls.single.method, 'getCloudFilters');
    expect(calls.single.arguments, {
      'filterType': 'avatars',
      'version': '2.0.0',
      'page': 2,
      'limit': 12,
      'fetchAllPages': false,
    });
  });

  test('avatar metadata keeps its package type and AR slot', () {
    for (final fields in [
      {'filterType': 'avatars'},
      {'filterType': 'avatar'},
      {'filterCategory': 'avatars'},
    ]) {
      final avatar = NosmaiFilter.fromMap({
        'id': 'catalog-record',
        'filterId': 'avatar-package',
        'type': 'cloud',
        ...fields,
      });
      expect(avatar.cloudIdentifier, 'avatar-package');
      expect(avatar.isAvatar, isTrue);
      expect(avatar.isEffect, isFalse);
      expect(avatar.sourceType, NosmaiFilterSourceType.avatar);
      expect(avatar.localFilterType, NosmaiLocalFilterType.avatar);
      expect(avatar.toMap()['filterType'], 'avatar');
      final state = NosmaiActiveEffects.fromMap({
        'activeEffectPath': '/avatars/demo.nosmai',
        'activeEffectInfo': avatar.toMap(),
      });
      expect(state.hasActiveAvatar, isTrue);
      expect(state.hasEffect, isFalse);
      expect(state.isArSlotOccupied, isTrue);
    }
  });

  test('game model keeps the game package type', () {
    final game = NosmaiFilter.fromMap({
      'id': 'fruit-catcher',
      'name': 'Fruit Catcher',
      'type': 'cloud',
      'filterType': 'games',
    });

    expect(game.isGame, isTrue);
    expect(game.sourceType, NosmaiFilterSourceType.game);
    expect(game.localFilterType, NosmaiLocalFilterType.game);
  });

  test('game events require a complete JSON-safe envelope', () {
    final event = NosmaiGameEvent.fromMap({
      'event': 'scoreChanged',
      'game': 'fruit-catcher',
      'sequence': 7,
      'data': {'score': 42},
    });

    expect(event.event, 'scoreChanged');
    expect(event.sequence, 7);
    expect(event.data, {'score': 42});
    expect(
      () => NosmaiGameEvent.fromMap({
        'event': '',
        'game': 'fruit-catcher',
        'sequence': 8,
        'data': <String, dynamic>{},
      }),
      throwsFormatException,
    );
  });

  test('active game is not reported as a normal effect', () {
    final game = NosmaiFilter.fromMap({
      'id': 'fruit-catcher',
      'type': 'local',
      'filterType': 'game',
    });
    final state = NosmaiActiveEffects(
      mode: 1,
      modeName: 'effectsFilters',
      activeMode: NosmaiActiveEffectsMode.effectsFilters,
      activeEffectPath: '/filters/fruit-catcher.nosmai',
      hasBackground: false,
      backgroundSource: 0,
      backgroundSourceName: 'none',
      activeBackgroundSource: NosmaiActiveBackgroundSource.none,
      hasBeautyEffect: false,
      hasManualBackground: false,
      activeEffect: game,
    );

    expect(state.hasActiveGame, isTrue);
    expect(state.hasEffect, isFalse);
    expect(state.hasArPackage, isTrue);
  });

  test('game input uses normalized method-channel arguments', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'sendGameInput');
      expect(call.arguments, {
        'name': 'flap',
        'x': 0.25,
        'y': 0.75,
        'value': 1.0,
      });
      return true;
    });

    await expectLater(
      platform.sendGameInput('flap', 0.25, 0.75, 1.0),
      completion(isTrue),
    );
  });

  test('cloud model exposes the downloadable filter id, not the record uuid',
      () {
    final filter = NosmaiFilter.fromMap({
      'id': 'backend-record-uuid',
      'filterId': 'special-effects_void_eyes_2039',
      'name': 'Void Eyes',
      'type': 'cloud',
      'filterType': 'effect',
    });

    expect(filter.id, 'special-effects_void_eyes_2039');
    expect(filter.filterId, 'special-effects_void_eyes_2039');
    expect(filter.cloudIdentifier, 'special-effects_void_eyes_2039');
    expect(filter.toMap().containsKey('backendId'), isFalse);
  });

  test(
      'a filter map without filterId keeps its id instead of falling back to '
      'the name', () {
    // Local filters carry an id but no filterId; that id must survive,
    // otherwise every identifier would collapse to the display name.
    final filter = NosmaiFilter.fromMap({
      'id': 'glitter_face',
      'name': 'Glitter Face',
      'type': 'local',
      'filterType': 'effect',
    });

    expect(filter.id, 'glitter_face');
    expect(filter.filterId, isNull);
    expect(filter.cloudIdentifier, 'glitter_face');
  });

  test('applyEffect propagates native apply failures', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'EFFECT_LOAD_ERROR');
    });

    await expectLater(
      platform.applyEffect('/tmp/filter.nosmai'),
      throwsA(
        isA<PlatformException>()
            .having((error) => error.code, 'code', 'EFFECT_LOAD_ERROR'),
      ),
    );
  });

  test('endCameraSession uses the dedicated native lifecycle method', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'endCameraSession');
      expect(call.arguments, isNull);
      return true;
    });

    await expectLater(platform.endCameraSession(), completion(isTrue));
  });

  test('filter parameter preserves current, default, range, and options', () {
    final parameter = FilterParameter.fromMap({
      'name': 'preset',
      'type': 'string',
      'displayName': 'Preset',
      'description': 'Select a packaged preset',
      'currentValue': 'soft',
      'defaultValue': 'natural',
      'hasRange': false,
      'minValue': 0,
      'maxValue': 1,
      'options': ['natural', 'soft'],
      'passId': 0,
    });

    expect(parameter.name, 'preset');
    expect(parameter.displayName, 'Preset');
    expect(parameter.currentValue, 'soft');
    expect(parameter.defaultValue, 'natural');
    expect(parameter.options, ['natural', 'soft']);
    expect(parameter.minValue, 0.0);
    expect(parameter.maxValue, 1.0);
  });

  test('face sticker sends encoded bytes and the native anchor ordinal',
      () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });

    // "GIF89a": the bytes travel untouched so an animated GIF keeps its frames.
    final bytes = Uint8List.fromList(<int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);

    await expectLater(
      platform.setFaceSticker(
        bytes,
        anchor: NosmaiFaceStickerAnchor.forehead,
        offsetY: 0.05,
        scale: 0.6,
      ),
      completion(isTrue),
    );

    expect(calls.single.method, 'setFaceSticker');
    expect(calls.single.arguments['imageData'], bytes);
    expect(calls.single.arguments['anchor'], 1);
    expect(calls.single.arguments['offsetX'], 0.0);
    expect(calls.single.arguments['offsetY'], 0.05);
    expect(calls.single.arguments['scale'], 0.6);
    expect(calls.single.arguments['rotationDeg'], 0.0);
    expect(calls.single.arguments['opacity'], 1.0);
  });

  test('face sticker anchors keep stable cross-platform ids', () {
    expect(
      NosmaiFaceStickerAnchor.values.map((anchor) => anchor.value),
      orderedEquals(List<int>.generate(9, (index) => index)),
    );
    expect(NosmaiFaceStickerAnchor.fromValue(5), NosmaiFaceStickerAnchor.eyes);
    expect(
      NosmaiFaceStickerAnchor.fromValue(99),
      NosmaiFaceStickerAnchor.center,
    );
  });

  test('face sticker placement and clear use the expected channel calls',
      () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });

    await platform.setFaceStickerPlacement(
      anchor: NosmaiFaceStickerAnchor.nose,
      offsetY: 0.05,
      scale: 0.4,
    );
    await platform.clearFaceSticker();

    expect(calls[0].method, 'setFaceStickerPlacement');
    expect(calls[0].arguments['anchor'], 6);
    expect(calls[0].arguments['offsetY'], 0.05);
    expect(calls[0].arguments['scale'], 0.4);
    expect(calls[1].method, 'clearFaceSticker');
    expect(calls[1].arguments, isNull);
  });

  test('active effects report a sticker-owned AR slot', () {
    final state = NosmaiActiveEffects.fromMap({
      'mode': 1,
      'modeName': 'effectsFilters',
      'activeEffectPath': null,
      'isFaceStickerActive': true,
      'hasBackground': false,
      'backgroundSourceName': 'none',
    });

    expect(state.hasFaceSticker, isTrue);
    expect(state.hasArPackage, isFalse);
    expect(state.isArSlotOccupied, isTrue);
    expect(state.toMap()['isFaceStickerActive'], isTrue);
    expect(NosmaiActiveEffects.idle().hasFaceSticker, isFalse);
  });

  test('hair color enables with normalized rgb and intensity', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'setHairColor' ? true : null;
    });

    final enabled = await platform.setHairColor(
      r: 0.7,
      g: 0.35,
      b: 0.2,
      intensity: 0.6,
    );
    await platform.setHairColorIntensity(0.8);
    await platform.removeHairColoring();

    expect(enabled, isTrue);
    expect(calls[0].method, 'setHairColor');
    expect(calls[0].arguments['r'], 0.7);
    expect(calls[0].arguments['g'], 0.35);
    expect(calls[0].arguments['b'], 0.2);
    expect(calls[0].arguments['intensity'], 0.6);
    expect(calls[1].method, 'setHairColorIntensity');
    expect(calls[1].arguments['intensity'], 0.8);
    expect(calls[2].method, 'removeHairColoring');
    expect(calls[2].arguments, isNull);
  });

  test('active effects report hair coloring as built-in beauty', () async {
    final effects = NosmaiActiveEffects.fromMap({
      'mode': 0,
      'modeName': 'idle',
      'hasBackground': false,
      'backgroundSource': 0,
      'backgroundSourceName': 'none',
      'hasBeautyEffect': false,
      'hasBuiltInBeauty': true,
      'hasManualBackground': false,
      'isHairColoringActive': true,
    });

    expect(effects.hasHairColoring, isTrue);
    expect(effects.hasArPackage, isFalse);
    expect(effects.isArSlotOccupied, isFalse);
    expect(effects.toMap()['isHairColoringActive'], isTrue);
    expect(NosmaiActiveEffects.idle().hasHairColoring, isFalse);
  });
}
