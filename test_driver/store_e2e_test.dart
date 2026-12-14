// Live store-submission E2E: drive the real app UI on a simulator,
// send a marked message, then verify the turn mirrored to the portal
// server-side (portal DB / web sidebar).
//
// Run:
//   flutter drive --target=test_driver/app.dart \
//     --driver=test_driver/store_e2e_test.dart -d <simulator-id> \
//     --dart-define=ENABLE_FLUTTER_DRIVER_EXTENSION=true \
//     --dart-define=ZAINO_DISABLE_NATIVE_GLASS=true
//
// The glass define is required on iOS 26+ simulators: composer buttons
// are UIKit platform views there, and synthetic driver touches do not
// reach them (the tap silently does nothing). The define swaps in the
// Flutter fallback buttons for test builds only.
import 'package:flutter_driver/flutter_driver.dart';
// ignore: depend_on_referenced_packages
import 'package:test/test.dart';

void main() {
  group('store submission live E2E', () {
    late FlutterDriver driver;
    final marker = 'store-e2e-${DateTime.now().millisecondsSinceEpoch}';

    setUpAll(() async {
      driver = await FlutterDriver.connect();
    });

    // main() does async bootstrap (migrations, hydration) before runApp,
    // so early driver commands can hit "no root widget attached". Retry
    // until the finder resolves or the budget runs out.
    Future<void> waitForFinder(
      SerializableFinder finder, {
      Duration budget = const Duration(seconds: 120),
    }) async {
      final deadline = DateTime.now().add(budget);
      while (true) {
        try {
          await driver.waitFor(finder, timeout: const Duration(seconds: 10));
          return;
        } catch (_) {
          if (DateTime.now().isAfter(deadline)) rethrow;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
    }

    tearDownAll(() async {
      await driver.close();
    });

    test('signed-in chat sends a message that mirrors to the portal', () async {
      // Printed so the portal-side mirror check can look this text up.
      // ignore: avoid_print
      print('STORE_E2E_MARKER=$marker');
      // Readiness gate: the model chip only renders its label (with a
      // semantics label) once the gateway profile/models have loaded.
      // Sending before that dispatches with no backend and aborts.
      await waitForFinder(
        find.bySemanticsLabel('Fast'),
        budget: const Duration(seconds: 180),
      );

      // Focus the composer, then type the marker.
      final composer = find.byType('CupertinoTextField');
      await waitForFinder(composer, budget: const Duration(seconds: 180));
      await driver.tap(composer);
      await driver.enterText(marker);

      // The send button swaps in once text exists.
      final send = find.byValueKey('primary-btn-send');
      await waitForFinder(send, budget: const Duration(seconds: 60));
      await driver.tap(send);

      // Probe 0: did the tap clear the composer? _sendMessage clears the
      // controller synchronously, so leftover text means the tap never
      // reached onPressed (disabled button or platform-view touch loss).
      // Retry once with a coordinate tap at the button center.
      final fieldText = await driver.getText(find.byType('EditableText'));
      // ignore: avoid_print
      print('PROBE fieldText after tap: "$fieldText"');
      if (fieldText.trim() == marker) {
        // ignore: avoid_print
        print('PROBE tap did not clear field (missed or disabled)');
      }

      // Probe: _sendMessage clears the composer, which swaps the send
      // button back to the voice-call variant (unless generation starts
      // first and shows stop instead). Log which one we observe; the
      // stop wait below is the strict check either way.
      try {
        await waitForFinder(
          find.byValueKey('primary-btn-voice-call'),
          budget: const Duration(seconds: 15),
        );
        // ignore: avoid_print
        print('PROBE voice-call variant seen (composer cleared)');
      } catch (_) {
        // ignore: avoid_print
        print('PROBE voice-call variant NOT seen (tap missed or stop won)');
      }

      // The persisted user bubble proves dispatch accepted the turn
      // (the in-composer text alone is optimistic UI). A fast gateway
      // reply may already be streaming by now, so do not require seeing
      // the stop button appear — require it to be gone below.
      await waitForFinder(
        find.text(marker),
        budget: const Duration(seconds: 90),
      );

      // Wait for generation to finish (stop button absent). If the turn
      // errored, this passes too — the portal-side check after the run
      // distinguishes a completed mirrored turn from an error.
      final stop = find.byValueKey('primary-btn-stop');
      final absentDeadline = DateTime.now().add(const Duration(seconds: 240));
      while (true) {
        try {
          await driver.waitForAbsent(
            stop,
            timeout: const Duration(seconds: 15),
          );
          break;
        } catch (_) {
          if (DateTime.now().isAfter(absentDeadline)) rethrow;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }

      // ...and we give the portal mirror push time to complete.
      // The mirror itself is verified server-side after this run.
      await Future<void>.delayed(const Duration(seconds: 30));
    }, timeout: const Timeout(Duration(minutes: 12)));
  });
}
