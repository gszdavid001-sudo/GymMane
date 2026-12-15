import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/apple_watch.dart';
import 'package:gymmane/services/apple_watch_plan.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('gymmane/apple_watch');
  final session = File('test/fixtures/apple_watch_session.json').readAsStringSync();
  late String bench;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.saveAndExit();
    fit.sessions.clear();
    fit.routines.clear();
    fit.weeklyPlan.clear();
    fit.setUnits('kg');
    fit.setRestSeconds(90);
    bench = fit.allExercises.firstWhere((e) => fit.modeOf(e.id).isEmpty && !fit.isRepsOnly(e.id)).id;
  });

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

  test('the plan opens each routine with the sets the phone would use', () {
    final r = Routine('r1', 'Push', [bench], sets: {bench: 4}, rest: {bench: 150});
    fit.routines.addAll([r, Routine('old', 'Old', [bench], archived: true)]);
    fit.weeklyPlan[fit.todayDate().weekday] = 'r1';
    fit.sessions.add(LoggedSession(DateTime.now().subtract(const Duration(days: 7)), 1800, [
      LoggedExercise(bench, 'x', 'chest', [LoggedSet(8, 80), LoggedSet(8, 80)]),
    ]));

    final plan = jsonDecode(jsonEncode(Store.finite(appleWatchPlan(got: ['k'])))) as Map<String, dynamic>;
    final routines = plan['routines'] as List;
    expect(routines.map((x) => x['id']), ['r1']);
    final ex = (routines.single['ex'] as List).single as Map;
    expect(ex['id'], bench);
    expect(ex['rest'], 150);

    fit.startRoutine(r);
    expect((ex['sets'] as List).map((s) => (s['r'], s['w'])),
        fit.session!.exercises.single.sets.map((s) => (s.reps, s.weight)));
    expect(ex['sets'], hasLength(4));
    fit.saveAndExit();

    expect((plan['days'] as Map).values.first, ['r1']);
    expect(plan['got'], ['k']);
    expect((plan['library'] as List).length, greaterThan(300));
  });

  test('the plan fits in one transfer to the watch', () {
    final ids = fit.allExercises.map((e) => e.id).take(120).toList();
    for (var i = 0; i < 15; i++) {
      fit.routines.add(Routine('r$i', 'Routine $i', ids.sublist(i * 8, i * 8 + 8)));
    }
    final bytes = zlib.encode(utf8.encode(jsonEncode(Store.finite(appleWatchPlan()))));
    expect(bytes.length, lessThan(60 * 1024));
  });

  test('previewing a routine leaves the app as it was', () {
    final r = Routine('r1', 'Push', [bench]);
    fit.routines.add(r);
    fit.previewRoutine(r);
    expect(fit.session, isNull);
    expect(fit.sessions, isEmpty);
  });

  test('a workout from the watch is filed once and cleared from the inbox', () async {
    final inbox = <String>[session, 'not json'];
    final cleared = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'inbox') return List.of(inbox);
      if (call.method == 'clear') cleared.addAll((call.arguments as List).cast<String>());
      return null;
    });

    await AppleWatch.instance.take();
    expect(fit.sessions, hasLength(1));
    final s = fit.sessions.single;
    expect(s.date, DateTime(2026, 6, 12, 18, 30, 5, 123));
    expect(s.durationSec, 1805);
    expect(s.routineId, 'r1');
    expect(s.exercises.first.sets.map((x) => (x.reps, x.weight, x.kind)),
        [(10, 40.0, SetKind.warmup), (8, 82.5, SetKind.normal), (7, 82.5, SetKind.normal)]);
    expect(s.exercises.last.sets.single.sec, 45);
    expect(cleared, ['2026-06-12T18:30:05.123']);

    await AppleWatch.instance.take();
    expect(fit.sessions, hasLength(1), reason: 'sent twice');

    fit.sessions.clear();
    await AppleWatch.instance.take();
    expect(fit.sessions, isEmpty, reason: 'deleted on the phone, must not come back');
  });

  test('a workout that arrives while training waits in the inbox', () async {
    final other = session.replaceFirst('2026-06-12', '2026-06-13');
    final cleared = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'inbox') return [other];
      if (call.method == 'clear') cleared.addAll((call.arguments as List).cast<String>());
      return null;
    });
    final r = Routine('r1', 'Push', [bench]);
    fit.routines.add(r);
    fit.startRoutine(r);
    await AppleWatch.instance.take();
    expect(cleared, isEmpty);
    fit.saveAndExit();
    await AppleWatch.instance.take();
    expect(cleared, hasLength(1));
    expect(fit.sessions.where((s) => s.date.day == 13), hasLength(1));
  });
}
