import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/services/cooking_timer_service.dart';

void main() {
  test('timer counts down and finishes', () {
    fakeAsync((async) {
      final service = CookingTimerService.forTesting(
        () => DateTime(2026).add(async.elapsed),
      );
      final finished = <CookingTimer>[];
      service.finished.listen(finished.add);
      int notifications = 0;
      service.addListener(() => notifications++);

      service.start('a', 'Pasta', const Duration(seconds: 10));
      expect(service['a']!.remaining(service.now), const Duration(seconds: 10));

      async.elapse(const Duration(seconds: 4));
      expect(service['a']!.remaining(service.now), const Duration(seconds: 6));
      expect(notifications, 5);
      expect(finished, isEmpty);

      async.elapse(const Duration(seconds: 6));
      expect(service['a'], isNull);
      expect(finished.single.name, 'Pasta');

      // Nothing is running anymore
      final before = notifications;
      async.elapse(const Duration(minutes: 1));
      expect(notifications, before);
      service.dispose();
    });
  });

  test('cancelled timer does not finish', () {
    fakeAsync((async) {
      final service = CookingTimerService.forTesting(
        () => DateTime(2026).add(async.elapsed),
      );
      final finished = <CookingTimer>[];
      service.finished.listen(finished.add);

      service.start('a', 'Pasta', const Duration(seconds: 10));
      service.start('b', 'Sauce', const Duration(seconds: 20));
      service.cancel('a');
      async.elapse(const Duration(seconds: 30));

      expect(finished.map((e) => e.key), ['b']);
      service.dispose();
    });
  });

  group('alert', () {
    test('rings until it is stopped', () {
      fakeAsync((async) {
        final player = _FakeAlertPlayer();
        final service = CookingTimerService.forTesting(DateTime.now, player);

        service.startAlert();
        expect(player.calls, ['start', 'pulse']);
        async.elapse(const Duration(seconds: 5));
        expect(player.calls, ['start', 'pulse', 'pulse', 'pulse']);

        service.stopAlert();
        async.elapse(const Duration(seconds: 10));
        expect(player.calls, ['start', 'pulse', 'pulse', 'pulse', 'stop']);
        service.dispose();
      });
    });

    test('rings until every alert is stopped', () {
      fakeAsync((async) {
        final player = _FakeAlertPlayer();
        final service = CookingTimerService.forTesting(DateTime.now, player);

        service.startAlert();
        service.startAlert();
        service.stopAlert();
        expect(player.calls, ['start', 'pulse']);
        async.elapse(const Duration(seconds: 2));
        expect(player.calls.last, 'pulse');

        service.stopAlert();
        expect(player.calls.last, 'stop');
        // Stopping more often than starting does nothing
        service.stopAlert();
        expect(player.calls.where((e) => e == 'stop').length, 1);
        service.dispose();
      });
    });

    test('falls silent on its own', () {
      fakeAsync((async) {
        final player = _FakeAlertPlayer();
        final service = CookingTimerService.forTesting(DateTime.now, player);

        service.startAlert();
        async.elapse(CookingTimerService.alertTimeout);
        expect(player.calls.last, 'stop');
        final calls = player.calls.length;
        async.elapse(const Duration(minutes: 1));
        expect(player.calls.length, calls);

        // The still open alert does not prevent the next one from ringing
        service.startAlert();
        expect(player.calls.sublist(calls), ['start', 'pulse']);
        service.stopAlert();
        expect(player.calls.last, 'pulse');
        service.stopAlert();
        expect(player.calls.last, 'stop');
        service.dispose();
      });
    });
  });
}

class _FakeAlertPlayer extends TimerAlertPlayer {
  final List<String> calls = [];

  @override
  void start() => calls.add('start');

  @override
  void pulse() => calls.add('pulse');

  @override
  void stop() => calls.add('stop');
}
