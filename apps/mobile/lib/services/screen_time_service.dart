import 'dart:math';
import 'database_service.dart';

enum WatchBlock { dailyLimit, bedtime }

/// Counts the seconds actually played per child per day, and says when watching has to stop.
class ScreenTimeService {
  ScreenTimeService(this._db);

  static const _saveEverySeconds = 10;

  final DatabaseService _db;

  /// Replaceable in tests.
  DateTime Function() clock = DateTime.now;

  int limitMinutes = 60;
  String? bedtimeStart;
  String? bedtimeEnd;

  String _profileId = '';
  String _day = '';
  int _played = 0;
  int _extra = 0;
  DateTime? _bedtimeOverrideUntil;

  int get playedSeconds {
    _rollOver();
    return _played;
  }

  String get _today {
    final now = clock();
    return '${now.year}-${now.month}-${now.day}';
  }

  void _rollOver() {
    if (_day == _today) return;
    _day = _today;
    _played = 0;
    _extra = 0;
  }

  /// Loads today's counter for a child. [alreadyWatched] covers time recorded before this counter existed.
  Future<void> load(String? profileId, {int alreadyWatched = 0}) async {
    final id = profileId ?? '';
    if (id != _profileId || _day.isEmpty) {
      _profileId = id;
      _day = _today;
      _played = 0;
      _extra = 0;
      try {
        final saved = (await _db.getSetting('screen_time:$id'))?.split('|');
        if (saved != null && saved.length == 3 && saved[0] == _day) {
          _played = int.tryParse(saved[1]) ?? 0;
          _extra = int.tryParse(saved[2]) ?? 0;
        }
        final until = int.tryParse(await _db.getSetting('bedtime_override_until') ?? '');
        if (until != null) _bedtimeOverrideUntil = DateTime.fromMillisecondsSinceEpoch(until);
      } catch (_) {}
    }
    _rollOver();
    _played = max(_played, alreadyWatched);
  }

  Future<void> save() async {
    try {
      await _db.setSetting('screen_time:$_profileId', '$_day|$_played|$_extra');
    } catch (_) {}
  }

  /// One second of video was played.
  void tick() {
    _rollOver();
    _played += 1;
    if (_played % _saveEverySeconds == 0) save();
  }

  bool get isBedtime {
    final start = _minutes(bedtimeStart), end = _minutes(bedtimeEnd);
    if (start == null || end == null || start == end) return false;
    final now = clock();
    final override = _bedtimeOverrideUntil;
    if (override != null && now.isBefore(override)) return false;
    final minute = now.hour * 60 + now.minute;
    return start < end ? minute >= start && minute < end : minute >= start || minute < end;
  }

  /// Seconds left today, or null when unlimited.
  int? get secondsLeft {
    if (limitMinutes <= 0) return null;
    _rollOver();
    return max(0, limitMinutes * 60 + _extra - _played);
  }

  WatchBlock? get block {
    if (isBedtime) return WatchBlock.bedtime;
    return secondsLeft == 0 ? WatchBlock.dailyLimit : null;
  }

  /// A grown-up allowed more time from now on.
  Future<void> allow(Duration time) async {
    if (isBedtime) {
      final until = clock().add(time);
      _bedtimeOverrideUntil = until;
      try {
        await _db.setSetting('bedtime_override_until', '${until.millisecondsSinceEpoch}');
      } catch (_) {}
    }
    final left = secondsLeft;
    if (left != null && left < time.inSeconds) {
      _extra += time.inSeconds - left;
      await save();
    }
  }

  static int? _minutes(String? value) {
    final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(value ?? '');
    return match == null ? null : int.parse(match[1]!) * 60 + int.parse(match[2]!);
  }
}
