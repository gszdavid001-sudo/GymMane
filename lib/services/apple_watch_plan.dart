import 'package:intl/intl.dart';

import '../l10n/l10n.dart';
import '../models/exercise.dart';
import '../models/live_session.dart';
import '../models/workout.dart';
import '../state/fit_state.dart';

const _planDays = 14;

String _dayKey(DateTime d) => DateFormat('yyyy-MM-dd', 'en').format(d);

Map<String, dynamic> _exercise(String id, String name, String primary) {
  final mode = fit.modeOf(id);
  final unit = fit.unitsFor(id);
  final distance = fit.distanceUnitFor(id);
  return {
    'id': id,
    'n': t.catalogName(id, name),
    'p': primary,
    if (mode.isNotEmpty) 'm': mode,
    if (fit.isRepsOnly(id)) 'ro': true,
    if (fit.isSidedReps(id)) 'sd': true,
    if (unit != fit.units) 'unit': unit,
    if (distance != fit.distanceUnit) 'distance': distance,
    'step': fit.weightStepFor(id),
    'rest': fit.restFor(id),
  };
}

Map<String, dynamic> _set(SessionSet s) => {
      'r': s.reps,
      'w': s.weight,
      if (s.kind != SetKind.normal) 'k': s.kind.index,
      if (s.sec != null) 't': s.sec,
      if (s.km != null) 'km': s.km,
      if (s.goal != null) 'g': s.goal,
    };

Map<String, dynamic>? _routine(Routine r) {
  final s = fit.previewRoutine(r);
  if (s.exercises.isEmpty) return null;
  return {
    'id': r.id,
    'n': r.name,
    if (s.deload) 'dl': true,
    'ex': [
      for (final e in s.exercises)
        {
          ..._exercise(e.id, e.name, e.primary),
          'rest': fit.routineRest(r.id, e.routineSlot) ?? fit.restFor(e.id),
          if (e.linkedNext) 'linked': true,
          'sets': [for (final st in e.sets) _set(st)],
        },
    ],
  };
}

/// What the Apple Watch needs to train without the phone: every routine with
/// the sets the phone would open it with, the days they fall on and the names
/// of the exercises. Read by WatchPlan in ios/GymManeWatch/WatchModels.swift.
Map<String, dynamic> appleWatchPlan({Iterable<String> got = const []}) {
  final today = fit.todayDate();
  final routines = [
    for (final r in fit.routines)
      if (!r.archived) ?_routine(r),
  ];
  final days = <String, List<String>>{};
  for (var i = 0; i < _planDays; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    final ids = [for (final r in fit.routinesOn(day)) r.id];
    if (ids.isNotEmpty) days[_dayKey(day)] = ids;
  }
  final library = [
    for (final Exercise e in fit.allExercises)
      if (!fit.isArchived(e.id)) _exercise(e.id, e.name, e.primary),
  ]..sort((a, b) => '${a['n']}'.compareTo('${b['n']}'));
  return {
    'unit': fit.units,
    'cr': fit.changeRestSeconds,
    'days': days,
    'routines': routines,
    'library': library,
    'got': got.toList(),
  };
}
