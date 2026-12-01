import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kitchenowl/platform/dart_html/dart_html.dart';

class CookingTimer {
  final String key;
  final String name;
  final Duration duration;
  final DateTime end;

  const CookingTimer({
    required this.key,
    required this.name,
    required this.duration,
    required this.end,
  });

  Duration remaining(DateTime now) {
    final remaining = end.difference(now);

    return remaining.isNegative ? Duration.zero : remaining;
  }
}

/// The sound and vibration of a finished timer
class TimerAlertPlayer {
  static const MethodChannel _channel =
      MethodChannel('com.tombursch.kitchenowl/timer');

  const TimerAlertPlayer();

  // Android and iOS loop a sound natively, Flutter has none for them
  bool get _native => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Called once when the alert begins
  void start() {
    if (_native) _invoke('startAlert');
  }

  /// Called when the alert begins and then repeatedly until it ends
  void pulse() {
    if (kIsWeb) {
      playAlertSound();
    } else if (_native) {
      HapticFeedback.vibrate();
    } else {
      SystemSound.play(SystemSoundType.alert);
    }
  }

  /// Called once when the alert ends
  void stop() {
    if (_native) _invoke('stopAlert');
  }

  Future<void> _invoke(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } on PlatformException {
      // A missing sound is not worth failing for
    } on MissingPluginException {
      // See above
    }
  }
}

/// Timers started from a recipe.
///
/// The timers run inside the app: listeners are notified once per second while
/// a timer is running and [finished] fires when one is done.
class CookingTimerService extends ChangeNotifier {
  static CookingTimerService? _instance;

  static const alertInterval = Duration(seconds: 2);
  static const alertTimeout = Duration(minutes: 1);

  final DateTime Function() _now;
  final Map<String, CookingTimer> _timers = {};
  final StreamController<CookingTimer> _finished = StreamController.broadcast();
  final TimerAlertPlayer _alertPlayer;
  Timer? _ticker;
  Timer? _alertRepeater;
  Timer? _alertTimeout;
  int _alerts = 0;

  CookingTimerService._internal()
      : _now = DateTime.now,
        _alertPlayer = const TimerAlertPlayer();

  @visibleForTesting
  CookingTimerService.forTesting(
    this._now, [
    this._alertPlayer = const TimerAlertPlayer(),
  ]);

  static CookingTimerService getInstance() =>
      _instance ??= CookingTimerService._internal();

  Stream<CookingTimer> get finished => _finished.stream;

  DateTime get now => _now();

  CookingTimer? operator [](String key) => _timers[key];

  /// Rings until [stopAlert] was called as often as [startAlert], but not
  /// longer than [alertTimeout].
  void startAlert() {
    _alertTimeout?.cancel();
    _alertTimeout = Timer(alertTimeout, _silenceAlert);
    if (_alerts++ > 0 && _alertRepeater != null) return;
    _alertPlayer.start();
    _alertPlayer.pulse();
    _alertRepeater = Timer.periodic(alertInterval, (_) => _alertPlayer.pulse());
  }

  void stopAlert() {
    if (_alerts == 0) return;
    if (--_alerts == 0) _silenceAlert();
  }

  void _silenceAlert() {
    _alertTimeout?.cancel();
    _alertTimeout = null;
    if (_alertRepeater == null) return;
    _alertRepeater?.cancel();
    _alertRepeater = null;
    _alertPlayer.stop();
  }

  void start(String key, String name, Duration duration) {
    _timers[key] = CookingTimer(
      key: key,
      name: name,
      duration: duration,
      end: _now().add(duration),
    );
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    notifyListeners();
  }

  void cancel(String key) {
    if (_timers.remove(key) == null) return;
    _stopTickerIfIdle();
    notifyListeners();
  }

  void _tick() {
    final now = _now();
    final done = _timers.values.where((e) => !e.end.isAfter(now)).toList();
    for (final timer in done) {
      _timers.remove(timer.key);
      _finished.add(timer);
    }
    _stopTickerIfIdle();
    notifyListeners();
  }

  void _stopTickerIfIdle() {
    if (_timers.isNotEmpty) return;
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _alerts = 0;
    _silenceAlert();
    _finished.close();
    super.dispose();
  }
}
