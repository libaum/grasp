import 'dart:async';

import 'package:deepgram_speech_to_text/deepgram_speech_to_text.dart';
// Das Paket exportiert seinen eigenen Ergebnistyp nicht (Stand 4.2.0).
// ignore: implementation_imports
import 'package:deepgram_speech_to_text/src/listen/deepgram_listen_result.dart';
import 'package:record/record.dart';

import 'stt_service.dart';
import 'timing.dart';

/// Live-Transkription über Deepgram: PCM vom Mikrofon direkt in den Websocket.
///
/// Bewusst nicht Androids eigene Spracherkennung – die bricht nach wenigen
/// Sekunden Stille ab, und beim freien Erklären denkt man nun mal nach.
class DeepgramSttService implements SttService {
  DeepgramSttService({required String apiKey, AudioRecorder? recorder})
      // ignore: prefer_initializing_formals
      : _apiKey = apiKey,
        _recorder = recorder ?? AudioRecorder();

  final String _apiKey;

  static const int _sampleRate = 16000;

  /// Wie lange nach dem Stopp noch auf nachlaufende Segmente gewartet wird.
  static const Duration _flushTimeout = Duration(milliseconds: 1500);

  final AudioRecorder _recorder;

  final _updates = StreamController<SttUpdate>.broadcast();
  final _levels = StreamController<double>.broadcast();

  DeepgramLiveListener? _listener;
  StreamSubscription<DeepgramListenResult>? _resultSub;
  StreamSubscription<Amplitude>? _amplitudeSub;

  final List<String> _settled = [];
  String _interim = '';
  bool _isRecording = false;
  Completer<void>? _flushed;

  /// Das Abbauen der letzten Aufnahme (Recorder, Websocket). Läuft nach dem
  /// Stopp im Hintergrund – das Transkript wartet nicht darauf, der nächste
  /// Start schon.
  Future<void>? _teardown;

  /// Ob Ergebnisse noch ins Transkript gehören. Nach dem Stopp kann der
  /// Websocket bis zum Abbau noch nachliefern – das ist dann zu spät.
  bool _collecting = false;

  @override
  Stream<SttUpdate> get updates => _updates.stream;

  @override
  Stream<double> get levels => _levels.stream;

  @override
  bool get isRecording => _isRecording;

  @override
  Future<void> start() async {
    if (_isRecording) return;
    await _teardown;
    if (_apiKey.isEmpty) {
      throw SttException(
          'Kein Deepgram-Schlüssel hinterlegt. Trag ihn unter Schlüssel ein.');
    }
    if (!await _recorder.hasPermission()) {
      throw SttException('Ohne Mikrofon-Erlaubnis kann ich nicht zuhören.');
    }

    _settled.clear();
    _interim = '';
    _flushed = null;
    _collecting = true;

    final Stream<List<int>> audio = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _sampleRate,
        numChannels: 1,
      ),
    );

    final listener = Deepgram(_apiKey).listen.liveListener(
      audio,
      queryParams: const {
        'model': 'nova-3',
        'language': 'de',
        'encoding': 'linear16',
        'sample_rate': _sampleRate,
        'channels': 1,
        'punctuate': true,
        'smart_format': true,
        'interim_results': true,
      },
    );
    _listener = listener;

    _resultSub = listener.stream.listen(_onResult, onError: (Object e) {
      _updates.addError(SttException('Verbindung zur Spracherkennung '
          'unterbrochen: $e'));
    });

    _amplitudeSub =
        _recorder.onAmplitudeChanged(const Duration(milliseconds: 120)).listen(
      (amp) {
        // dBFS (ca. -45..0) auf 0..1 abbilden.
        _levels.add(((amp.current + 45) / 45).clamp(0.0, 1.0));
      },
    );

    await listener.start();
    _isRecording = true;
  }

  void _onResult(DeepgramListenResult result) {
    if (!_collecting || !result.isResults) return;
    final text = result.transcript?.trim() ?? '';

    if (result.isFinal) {
      if (text.isNotEmpty) _settled.add(text);
      _interim = '';
      // Nach dem Finalize kommt das letzte Segment – dann darf geschlossen werden.
      if (result.fromFinalize && !(_flushed?.isCompleted ?? true)) {
        _flushed!.complete();
      }
    } else {
      _interim = text;
    }

    _updates.add(SttUpdate(settled: _settled.join(' '), interim: _interim));
  }

  @override
  Future<String> stop() async {
    if (!_isRecording) return _settled.join(' ');
    _isRecording = false;

    // Deepgram anstoßen, das gepufferte Audio noch auszuwerten, damit der
    // letzte Satz nicht verloren geht.
    final watch = Stopwatch()..start();
    final flushed = _flushed = Completer<void>();
    _listener?.finalize();
    var timedOut = false;
    await flushed.future.timeout(_flushTimeout, onTimeout: () {
      timedOut = true;
    });
    Timing.log('stt flush', watch.elapsed,
        detail: timedOut ? 'Timeout' : 'letztes Segment da');

    final transcript = [..._settled, _interim]
        .where((s) => s.trim().isNotEmpty)
        .join(' ')
        .trim();
    _interim = '';
    _collecting = false;

    // Das Transkript steht – Recorder und Websocket zu schließen dauert
    // spürbar und muss niemand abwarten.
    final listener = _listener;
    final resultSub = _resultSub;
    final amplitudeSub = _amplitudeSub;
    _listener = null;
    _resultSub = null;
    _amplitudeSub = null;
    _teardown = () async {
      try {
        await amplitudeSub?.cancel();
        await _recorder.stop();
        await listener?.close();
        await resultSub?.cancel();
      } on Object {
        // Beim Aufräumen ist nichts mehr zu retten – das Transkript ist raus.
      }
    }();

    return transcript;
  }

  @override
  Future<void> dispose() async {
    if (_isRecording) await stop();
    await _teardown;
    await _updates.close();
    await _levels.close();
    await _recorder.dispose();
  }
}
