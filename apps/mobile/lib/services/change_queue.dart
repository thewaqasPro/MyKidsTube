import 'dart:async';
import 'dart:convert';
import 'database_service.dart';

enum SyncState { saved, waiting, failed, signInNeeded }

/// Sends one change and returns the HTTP status, or null when the server can't be reached.
typedef ChangeSender = Future<int?> Function(String method, String path, Map<String, dynamic> body);

/// Parent changes that must reach the cloud. They survive restarts and are sent in order.
class ChangeQueue {
  ChangeQueue(this._db, this._send, this._onChanged);

  static const _storageKey = 'pending_changes';
  static const _backoff = [10, 30, 60, 300];

  final DatabaseService _db;
  final ChangeSender _send;
  final void Function() _onChanged;

  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _inFlight;
  Future<void>? _flushing;
  Timer? _retry;
  int _failures = 0;
  bool _signInNeeded = false;
  bool _isDisposed = false;

  SyncState get state {
    if (_signInNeeded) return SyncState.signInNeeded;
    if (_items.any((c) => c['failed'] == true)) return SyncState.failed;
    return _items.isEmpty ? SyncState.saved : SyncState.waiting;
  }

  Future<void> load() async {
    try {
      final raw = await _db.getSetting(_storageKey);
      if (raw == null || raw.isEmpty) return;
      _items = (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      _items = [];
    }
  }

  Future<void> _save() async {
    try {
      await _db.setSetting(_storageKey, jsonEncode(_items));
    } catch (_) {}
  }

  /// Adds a change. Changes with the same [mergeKey] collapse into one holding the latest value of each field.
  Future<void> add(String method, String path, Map<String, dynamic> body, {String? mergeKey}) async {
    final existing = mergeKey == null
        ? null
        : _items.where((c) => c['key'] == mergeKey && !identical(c, _inFlight)).firstOrNull;
    if (existing != null) {
      existing['body'] = {...existing['body'] as Map, ...body};
      existing.remove('failed');
    } else {
      _items.add({'method': method, 'path': path, 'body': body, if (mergeKey != null) 'key': mergeKey});
    }
    await _save();
    _onChanged();
  }

  /// Fields not yet confirmed by the server, so a refresh doesn't put old values back.
  Map<String, dynamic> pendingFields(String mergeKey) => {
        for (final change in _items)
          if (change['key'] == mergeKey) ...Map<String, dynamic>.from(change['body'] as Map),
      };

  /// Values of [field] in all unsent changes to [path].
  Iterable<dynamic> pendingValues(String method, String path, String field) sync* {
    for (final change in _items) {
      if (change['method'] == method && change['path'] == path) yield* (change['body'] as Map)[field] as List? ?? const [];
    }
  }

  Future<void> flush() => _flushing ??= _flush().whenComplete(() {
        _flushing = null;
        // Something added just as the last send finished
        final unsent = _items.any((c) => c['failed'] != true);
        if (unsent && !_isDisposed && !_signInNeeded && !(_retry?.isActive ?? false)) flush();
      });

  Future<void> _flush() async {
    _retry?.cancel();
    _signInNeeded = false;
    var delivered = false;
    while (true) {
      final change = _items.where((c) => c['failed'] != true).firstOrNull;
      if (change == null) break;
      _inFlight = change;
      int? status;
      try {
        status = await _send(
          change['method'] as String,
          change['path'] as String,
          Map<String, dynamic>.from(change['body'] as Map),
        );
      } catch (_) {
        status = null;
      }
      _inFlight = null;
      final done = status != null && (status < 300 || (status == 404 && change['method'] == 'DELETE'));
      if (done) {
        _items.remove(change);
        delivered = true;
      } else if (status == 401) {
        _signInNeeded = true;
        break;
      } else if (status == null || status == 408 || status == 429 || status >= 500) {
        if (_isDisposed) break;
        _retry = Timer(Duration(seconds: _backoff[_failures.clamp(0, _backoff.length - 1)]), flush);
        _failures += 1;
        break;
      } else {
        change['failed'] = true;
      }
      await _save();
      _onChanged();
    }
    if (delivered) _failures = 0;
    _onChanged();
  }

  Future<void> retryFailed() async {
    for (final change in _items) {
      change.remove('failed');
    }
    _failures = 0;
    await _save();
    await flush();
  }

  Future<void> clear() async {
    _retry?.cancel();
    _items = [];
    _signInNeeded = false;
    await _save();
  }

  void dispose() {
    _isDisposed = true;
    _retry?.cancel();
  }
}
