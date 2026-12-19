import 'package:flutter/foundation.dart';

/// Wo die Wartezeit im Loop hingeht.
///
/// Jede Phase, auf die der Nutzer wartet, schreibt eine Zeile: auf die
/// Konsole (Android: `adb logcat | grep grasp/t`, Web: Browser-Konsole) und
/// in einen kleinen Ringpuffer, den man in der App zeigen kann. Ohne diese
/// Zahlen optimiert man auf Verdacht.
class Timing {
  Timing._();

  static const int _keep = 200;
  static final List<String> _recent = [];

  /// Die letzten Messungen, älteste zuerst.
  static List<String> get recent => List.unmodifiable(_recent);

  /// Abschaltbar für Tests, damit die Ausgabe nicht zumüllt.
  static bool enabled = true;

  static void log(String what, Duration took, {String? detail}) {
    if (!enabled) return;
    final line =
        '${_clock()} $what ${took.inMilliseconds} ms'
        '${detail == null ? '' : ' · $detail'}';
    _recent.add(line);
    if (_recent.length > _keep) _recent.removeAt(0);
    debugPrint('[grasp/t] $line');
  }

  /// Misst [run] und loggt die Dauer – auch wenn es wirft.
  static Future<T> measure<T>(
    String what,
    Future<T> Function() run, {
    String? Function(T result)? detail,
  }) async {
    final watch = Stopwatch()..start();
    try {
      final result = await run();
      log(what, watch.elapsed, detail: detail?.call(result));
      return result;
    } on Object catch (e) {
      log(what, watch.elapsed, detail: 'Fehler: ${e.runtimeType}');
      rethrow;
    }
  }

  static String _clock() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }
}
