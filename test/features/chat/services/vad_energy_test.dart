import 'dart:async';
import 'dart:typed_data';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaino/features/chat/services/vad_engine_stub.dart';

/// The energy VAD that replaced the Silero ONNX handler: dictation
/// endpointing by RMS level, with the same stream contract the service
/// drives (speech-end utterances, per-frame scores, pause flush).
void main() {
  /// PCM16LE chunk of [seconds] at 16 kHz with the given peak amplitude.
  Uint8List pcm(double amplitude, double seconds) {
    final frames = (seconds * 16000).round();
    final bytes = BytesBuilder(copy: false);
    for (var i = 0; i < frames; i++) {
      final sample = (amplitude * 32767 * (i.isEven ? 1 : -1)).round();
      bytes.addByte(sample & 0xFF);
      bytes.addByte((sample >> 8) & 0xFF);
    }
    return bytes.takeBytes();
  }

  Future<VadHandler> started(StreamController<Uint8List> source) async {
    final vad = VadHandler.create();
    await vad.startListening(
      frameSamples: 512,
      model: 'v5',
      minSpeechFrames: 4,
      preSpeechPadFrames: 4,
      redemptionFrames: 10,
      endSpeechPadFrames: 2,
      positiveSpeechThreshold: 0.6,
      negativeSpeechThreshold: 0.35,
      submitUserSpeechOnPause: true,
      audioStream: source.stream,
    );
    return vad;
  }

  test('silence then speech then silence emits one utterance', () async {
    final source = StreamController<Uint8List>();
    final vad = await started(source);
    final utterances = <List<double>>[];
    final sub = vad.onSpeechEnd.listen(utterances.add);
    final frames = <VadFrameProcessed>[];
    final frameSub = vad.onFrameProcessed.listen(frames.add);
    addTearDown(() async {
      await sub.cancel();
      await frameSub.cancel();
      await vad.dispose();
      await source.close();
    });

    source.add(pcm(0.0, 0.2)); // silence
    source.add(pcm(0.4, 0.3)); // speech
    source.add(pcm(0.0, 0.6)); // redemption silence (10+ frames)
    await pumpEventQueue();

    check(utterances).has((u) => u.length, 'length').equals(1);
    // Pre-pad + speech + end pad, at 512 samples/frame.
    check(utterances.single.length).isGreaterThan(512 * 4);
    check(frames).isNotEmpty();
    check(frames.any((f) => f.isSpeech >= 0.6)).isTrue();
    check(frames.any((f) => f.isSpeech < 0.35)).isTrue();
  });

  test('stop flushes in-progress speech (submit on pause)', () async {
    final source = StreamController<Uint8List>();
    final vad = await started(source);
    final utterances = <List<double>>[];
    final sub = vad.onSpeechEnd.listen(utterances.add);
    addTearDown(() async {
      await sub.cancel();
      await vad.dispose();
      await source.close();
    });

    source.add(pcm(0.4, 0.3));
    await pumpEventQueue();
    await vad.stopListening();
    await pumpEventQueue();

    check(utterances).has((u) => u.length, 'length').equals(1);
    check(utterances.single).isNotEmpty();
  });

  test('pure silence never emits an utterance', () async {
    final source = StreamController<Uint8List>();
    final vad = await started(source);
    final utterances = <List<double>>[];
    final sub = vad.onSpeechEnd.listen(utterances.add);
    addTearDown(() async {
      await sub.cancel();
      await vad.dispose();
      await source.close();
    });

    source.add(pcm(0.0, 2.0));
    await pumpEventQueue();
    await vad.stopListening();
    await pumpEventQueue();

    check(utterances).isEmpty();
  });
}
