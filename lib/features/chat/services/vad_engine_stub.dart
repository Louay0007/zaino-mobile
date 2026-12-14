/// Pure-Dart energy voice-activity detector for dictation endpointing.
///
/// Replaces the vendored Silero ONNX handler (`package:vad`), which cannot
/// be linked in this build: every `vad` release pins `onnxruntime-objc
/// 1.22.0`, and Microsoft's pod CDN no longer serves it
/// (`download.onnxruntime.ai` 404s every version). Rather than ship
/// without server-STT dictation, this handler keeps the exact surface
/// `VoiceInputService` drives — same streams, same startListening
/// parameters — with an RMS-energy segmenter instead of a neural one.
///
/// It is built for push-to-talk dictation, not wake-word duty: a frame is
/// speech when its level clears the caller's positive threshold for
/// enough consecutive frames, and an utterance ends after the configured
/// redemption of quieter-than-negative-threshold frames. The thresholds
/// the service passes (0.6 / 0.35) map onto the energy score
/// `rms / (rms + 0.015)`, so hysteresis behaves like the Silero handler's.
///
/// Device (on-device) STT never touches this class — it is only the
/// segmenter for server transcription. If Microsoft republishes the pod,
/// restoring `package:vad` is still a one-import change at the factory.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

/// One scored audio frame, mirroring the real handler's record shape.
typedef VadFrameProcessed = ({
  double isSpeech,
  double notSpeech,
  List<double> frame,
});

/// A speech chunk emitted while a listen is running.
typedef VadEmittedChunk = ({List<double> samples, bool isFinal});

/// Energy-based replacement for `package:vad`'s `VadHandler`.
///
/// Consumes PCM16LE bytes from `startListening(audioStream:)`, scores
/// 512-sample frames by RMS energy, and emits each completed utterance
/// (with pre/post speech padding) on [onSpeechEnd]. `stopListening`
/// flushes the in-progress utterance when created with
/// `submitUserSpeechOnPause`, matching the Silero handler's contract with
/// `VoiceInputService` (#752, #853).
class VadHandler {
  VadHandler._();

  static VadHandler create({
    bool isDebug = false,
    void Function(String)? onLog,
  }) {
    return VadHandler._();
  }

  final StreamController<List<double>> _speechEndCtrl =
      StreamController<List<double>>.broadcast();
  final StreamController<VadFrameProcessed> _frameCtrl =
      StreamController<VadFrameProcessed>.broadcast();
  final StreamController<void> _speechStartCtrl =
      StreamController<void>.broadcast();
  final StreamController<void> _realSpeechStartCtrl =
      StreamController<void>.broadcast();
  final StreamController<void> _misfireCtrl =
      StreamController<void>.broadcast();
  final StreamController<String> _errorCtrl =
      StreamController<String>.broadcast();
  final StreamController<VadEmittedChunk> _chunkCtrl =
      StreamController<VadEmittedChunk>.broadcast();

  Stream<List<double>> get onSpeechEnd => _speechEndCtrl.stream;
  Stream<VadFrameProcessed> get onFrameProcessed => _frameCtrl.stream;
  Stream<void> get onSpeechStart => _speechStartCtrl.stream;
  Stream<void> get onRealSpeechStart => _realSpeechStartCtrl.stream;
  Stream<void> get onVADMisfire => _misfireCtrl.stream;
  Stream<String> get onError => _errorCtrl.stream;
  Stream<VadEmittedChunk> get onEmitChunk => _chunkCtrl.stream;

  StreamSubscription<Uint8List>? _subscription;
  final List<int> _pendingBytes = <int>[];

  bool _listening = false;
  bool _inSpeech = false;
  bool _submitOnPause = false;
  int _frameSamples = 512;
  int _minSpeechFrames = 3;
  int _preSpeechPadFrames = 1;
  int _redemptionFrames = 8;
  int _endSpeechPadFrames = 1;
  double _positiveThreshold = 0.5;
  double _negativeThreshold = 0.35;

  int _speechRun = 0;
  int _silenceRun = 0;
  final List<Float64List> _preBuffer = <Float64List>[];
  final List<double> _utterance = <double>[];
  int _utteranceFrames = 0;
  int _lastSpeechFrame = -1;

  Future<void> startListening({
    double positiveSpeechThreshold = 0.5,
    double negativeSpeechThreshold = 0.35,
    int preSpeechPadFrames = 1,
    int redemptionFrames = 8,
    int frameSamples = 1536,
    int minSpeechFrames = 3,
    bool submitUserSpeechOnPause = false,
    String model = 'v4',
    String baseAssetPath = '',
    String onnxWASMBasePath = '',
    int endSpeechPadFrames = 1,
    int numFramesToEmit = 0,
    Stream<Uint8List>? audioStream,
  }) async {
    await _resetSegmentation();
    _positiveThreshold = positiveSpeechThreshold.clamp(0.0, 1.0);
    _negativeThreshold = negativeSpeechThreshold.clamp(0.0, 1.0);
    _preSpeechPadFrames = preSpeechPadFrames < 0 ? 0 : preSpeechPadFrames;
    _redemptionFrames = redemptionFrames < 1 ? 1 : redemptionFrames;
    _frameSamples = frameSamples < 1 ? 512 : frameSamples;
    _minSpeechFrames = minSpeechFrames < 1 ? 1 : minSpeechFrames;
    _endSpeechPadFrames = endSpeechPadFrames < 0 ? 0 : endSpeechPadFrames;
    _submitOnPause = submitUserSpeechOnPause;
    _listening = true;
    _subscription = audioStream?.listen(
      _onBytes,
      onError: (Object error) {
        if (!_errorCtrl.isClosed) _errorCtrl.add(error.toString());
      },
    );
  }

  Future<void> stopListening() async {
    await _subscription?.cancel();
    _subscription = null;
    if (_listening && _submitOnPause && _inSpeech) {
      _finishUtterance();
    }
    _listening = false;
    await _resetSegmentation();
  }

  Future<void> dispose() async {
    await stopListening();
    await _speechEndCtrl.close();
    await _frameCtrl.close();
    await _speechStartCtrl.close();
    await _realSpeechStartCtrl.close();
    await _misfireCtrl.close();
    await _errorCtrl.close();
    await _chunkCtrl.close();
  }

  Future<void> _resetSegmentation() async {
    await _subscription?.cancel();
    _subscription = null;
    _pendingBytes.clear();
    _preBuffer.clear();
    _utterance.clear();
    _inSpeech = false;
    _speechRun = 0;
    _silenceRun = 0;
    _utteranceFrames = 0;
    _lastSpeechFrame = -1;
  }

  void _onBytes(Uint8List chunk) {
    if (!_listening) return;
    _pendingBytes.addAll(chunk);
    final frameBytes = _frameSamples * 2;
    while (_pendingBytes.length >= frameBytes) {
      final frame = Float64List(_frameSamples);
      for (var i = 0; i < _frameSamples; i++) {
        final lo = _pendingBytes[i * 2];
        final hi = _pendingBytes[i * 2 + 1];
        var value = lo | (hi << 8);
        if (value >= 32768) value -= 65536;
        frame[i] = value / 32768.0;
      }
      _pendingBytes.removeRange(0, frameBytes);
      _processFrame(frame);
      if (!_listening) return;
    }
  }

  void _processFrame(Float64List frame) {
    var sumSquares = 0.0;
    for (final sample in frame) {
      sumSquares += sample * sample;
    }
    final rms = math.sqrt(sumSquares / frame.length);
    // Energy score in (0, 1): 0.35 ≈ -42 dBFS RMS, 0.6 ≈ -33 dBFS RMS —
    // the thresholds the service passes land on ordinary speech levels.
    final score = (rms / (rms + 0.015)).clamp(0.0, 1.0);
    if (!_frameCtrl.isClosed) {
      _frameCtrl.add((isSpeech: score, notSpeech: 1 - score, frame: frame));
    }

    if (!_inSpeech) {
      _preBuffer.add(frame);
      while (_preBuffer.length > _preSpeechPadFrames) {
        _preBuffer.removeAt(0);
      }
      if (score >= _positiveThreshold) {
        _speechRun++;
        if (_speechRun >= _minSpeechFrames) {
          _inSpeech = true;
          _speechRun = 0;
          _silenceRun = 0;
          _utterance
            ..clear()
            ..addAll(_preBuffer.expand((f) => f));
          _utteranceFrames = _preBuffer.length;
          _lastSpeechFrame = _utteranceFrames - 1;
          _preBuffer.clear();
          if (!_speechStartCtrl.isClosed) _speechStartCtrl.add(null);
          if (!_realSpeechStartCtrl.isClosed) {
            _realSpeechStartCtrl.add(null);
          }
          if (!_chunkCtrl.isClosed) {
            _chunkCtrl.add((
              samples: List<double>.of(_utterance),
              isFinal: false,
            ));
          }
        }
      } else {
        _speechRun = 0;
      }
      return;
    }

    _utterance.addAll(frame);
    _utteranceFrames++;
    if (score >= _negativeThreshold) {
      _silenceRun = 0;
      _lastSpeechFrame = _utteranceFrames - 1;
    } else if (++_silenceRun >= _redemptionFrames) {
      _finishUtterance();
    }
  }

  void _finishUtterance() {
    final keepFrames = math.min(
      _utteranceFrames,
      _lastSpeechFrame + 1 + _endSpeechPadFrames,
    );
    final keepSamples = keepFrames * _frameSamples;
    final samples = keepSamples >= _utterance.length
        ? List<double>.of(_utterance)
        : _utterance.sublist(0, keepSamples < 0 ? 0 : keepSamples);
    final heardSpeech =
        _utteranceFrames >= _minSpeechFrames && _lastSpeechFrame >= 0;
    _inSpeech = false;
    _speechRun = 0;
    _silenceRun = 0;
    _utterance.clear();
    _preBuffer.clear();
    _utteranceFrames = 0;
    _lastSpeechFrame = -1;
    if (heardSpeech && samples.isNotEmpty && !_speechEndCtrl.isClosed) {
      _speechEndCtrl.add(samples);
    }
  }
}
