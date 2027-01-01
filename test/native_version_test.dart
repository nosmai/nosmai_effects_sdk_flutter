import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// An update of the native SDK changes its version in three files. iOS builds fail for every app when one is missed.
void main() {
  String read(String path, String pattern) =>
      RegExp(pattern, multiLine: true).firstMatch(File(path).readAsStringSync())!.group(1)!;

  test('the native SDK has one version on both platforms', () {
    final android = read('android/build.gradle', r'^def nosmaiSdkVersion = "([^"]+)"');
    const pod = 'ios/NosmaiCameraSDK.podspec';
    expect(read(pod, r"s\.version\s*=\s*'([^']+)'"), android);
    expect(read(pod, r'/releases/download/v([^/]+)/'), android);
    expect(read('ios/nosmai_effects_sdk.podspec', r"s\.dependency 'NosmaiCameraSDK', '([^']+)'"), android);
  });

  test('the podspec has the version of the package', () {
    expect(read('ios/nosmai_effects_sdk.podspec', r"s\.version\s*=\s*'([^']+)'"),
        read('pubspec.yaml', r'^version:\s*(\S+)'));
  });
}
