import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaino/core/services/haptic_service.dart';

class _RecordedPlatformCall {
  const _RecordedPlatformCall(this.method, this.arguments);

  final String method;
  final Object? arguments;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  final haptics = <String, Future<void> Function()>{
    'HapticFeedbackType.lightImpact': ZainoHaptics.lightImpact,
    'HapticFeedbackType.mediumImpact': ZainoHaptics.mediumImpact,
    'HapticFeedbackType.heavyImpact': ZainoHaptics.heavyImpact,
    'HapticFeedbackType.selectionClick': ZainoHaptics.selectionClick,
    'HapticFeedbackType.successNotification': ZainoHaptics.success,
    'HapticFeedbackType.warningNotification': ZainoHaptics.warning,
    'HapticFeedbackType.errorNotification': ZainoHaptics.error,
  };

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test(
      'uses Flutter system haptics for every operation on $platform',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final platformCalls = <_RecordedPlatformCall>[];
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          platformCalls.add(_RecordedPlatformCall(call.method, call.arguments));
          return null;
        });

        try {
          for (final callback in haptics.values) {
            await callback();
          }
        } finally {
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        }

        expect(
          platformCalls.map((call) => call.method),
          everyElement('HapticFeedback.vibrate'),
        );
        expect(platformCalls.map((call) => call.arguments), haptics.keys);
      },
    );
  }

  test(
    'does not invoke the platform channel on unsupported platforms',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final platformCalls = <MethodCall>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call);
        return null;
      });

      try {
        await ZainoHaptics.success();
        await ZainoHaptics.vibrate();
      } finally {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      }

      expect(platformCalls, isEmpty);
    },
  );
}
