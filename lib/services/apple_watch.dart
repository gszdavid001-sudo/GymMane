import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../state/fit_state.dart';
import 'apple_watch_plan.dart';
import 'host.dart';
import 'local_store.dart';
import 'watch_phone.dart';

/// Keeps the Apple Watch app (ios/GymManeWatch) in step with the phone.
class AppleWatch extends ChangeNotifier {
  AppleWatch._();
  static final AppleWatch instance = AppleWatch._();

  static const _ch = MethodChannel('gymmane/apple_watch');
  static const _note = 'appleWatch';
  static const _remembered = 100;
  static const _settle = Duration(seconds: 3);

  bool paired = false;
  bool installed = false;
  bool busy = false;
  DateTime? sentAt;

  final List<String> _got = [];
  String _sent = '';
  Timer? _timer;
  bool _taking = false;

  Future<void> init() async {
    if (!onIOS) return;
    _load();
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'received') await _take();
      if (call.method == 'changed') {
        _sent = '';
        await refresh();
        _soon();
      }
      return null;
    });
    fit.addListener(_soon);
    await refresh();
    await _take();
    _soon();
  }

  void _load() {
    final raw = Store.instance.note(_note);
    if (raw == null || raw.isEmpty) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _got.addAll(((j['got'] as List?) ?? const []).whereType<String>());
      final at = (j['at'] as num?)?.toInt();
      sentAt = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
    } catch (_) {}
  }

  void _save() => Store.instance.setNote(
      _note, jsonEncode({'got': _got, if (sentAt != null) 'at': sentAt!.millisecondsSinceEpoch}));

  Future<void> refresh() async {
    try {
      final s = await _ch.invokeMapMethod<String, dynamic>('state');
      paired = s?['paired'] == true;
      installed = s?['installed'] == true;
    } catch (_) {
      paired = installed = false;
    }
    notifyListeners();
  }

  void _soon() {
    _timer?.cancel();
    _timer = Timer(_settle, () async {
      await _take();
      await publish();
    });
  }

  Future<void> syncNow() async {
    busy = true;
    notifyListeners();
    await refresh();
    await _take();
    await publish(force: true);
    busy = false;
    notifyListeners();
  }

  Future<void> publish({bool force = false}) async {
    if (!installed || fit.isSessionActive) return;
    final plan = appleWatchPlan(got: _got);
    final key = jsonEncode(Store.finite(plan));
    if (!force && key == _sent) return;
    final now = DateTime.now();
    try {
      final ok = await _ch.invokeMethod<bool>(
          'publish', jsonEncode(Store.finite({...plan, 'at': now.millisecondsSinceEpoch})));
      if (ok != true) return;
    } catch (e) {
      debugPrint('AppleWatch: $e');
      return;
    }
    _sent = key;
    sentAt = now;
    _save();
    notifyListeners();
  }

  @visibleForTesting
  Future<void> take() => _take();

  /// Files the workouts the watch has sent. They stay in the phone's inbox
  /// until they are in the history, for example while training on the phone.
  Future<void> _take() async {
    if (_taking) return;
    _taking = true;
    try {
      final raw = await _ch.invokeListMethod<String>('inbox') ?? const [];
      if (raw.isEmpty) return;
      final filed = await file(raw);
      if (filed.isEmpty) return;
      _got
        ..removeWhere(filed.contains)
        ..addAll(filed);
      if (_got.length > _remembered) _got.removeRange(0, _got.length - _remembered);
      _save();
      await _ch.invokeMethod<void>('clear', filed);
      _soon();
    } catch (e) {
      debugPrint('AppleWatch inbox: $e');
    } finally {
      _taking = false;
    }
  }

  /// Adds the workouts to the history and returns the keys that are now in it.
  @visibleForTesting
  Future<List<String>> file(List<String> raw) async {
    final sessions = <Map<String, dynamic>>[];
    for (final text in raw) {
      try {
        final s = jsonDecode(text);
        if (s is Map<String, dynamic> && s['d'] is String && s['ex'] is List) sessions.add(s);
      } catch (_) {}
    }
    // Deleted on the phone after it arrived: don't bring it back.
    final fresh = [for (final s in sessions) if (!_got.contains(s['d'])) s];
    if (fresh.isNotEmpty) await WatchPhone.fileSessions(fresh);
    final known = {for (final s in fit.sessions) s.date.toIso8601String(), ..._got};
    return [for (final s in sessions) if (known.contains(s['d'])) s['d'] as String];
  }
}
