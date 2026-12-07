import 'package:flutter_test/flutter_test.dart';

import 'package:zaino/shared/utils/adaptive_glass.dart';

void main() {
  group('zainoSupportsNativeGlass', () {
    test('requires iOS 26 or newer', () {
      expect(
        zainoSupportsNativeGlass(isIOS: true, iosMajorVersion: 26),
        true,
      );
      expect(
        zainoSupportsNativeGlass(isIOS: true, iosMajorVersion: 27),
        true,
      );
      expect(
        zainoSupportsNativeGlass(isIOS: true, iosMajorVersion: 25),
        false,
      );
      expect(
        zainoSupportsNativeGlass(isIOS: true, iosMajorVersion: 0),
        false,
      );
    });

    test('is false outside iOS', () {
      expect(
        zainoSupportsNativeGlass(isIOS: false, iosMajorVersion: 26),
        false,
      );
    });
  });

  group('zainoUsesOpaqueGlassFallback', () {
    test('uses fallback on Android and older iOS', () {
      expect(zainoUsesOpaqueGlassFallback(isAndroid: true), true);
      expect(
        zainoUsesOpaqueGlassFallback(
          isAndroid: false,
          isIOS: true,
          iosMajorVersion: 18,
        ),
        true,
      );
    });

    test('does not use fallback on iOS 26 or non-mobile platforms', () {
      expect(
        zainoUsesOpaqueGlassFallback(
          isAndroid: false,
          isIOS: true,
          iosMajorVersion: 26,
        ),
        false,
      );
      expect(
        zainoUsesOpaqueGlassFallback(isAndroid: false, isIOS: false),
        false,
      );
    });
  });
}
