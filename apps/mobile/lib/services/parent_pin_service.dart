import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum PinCheck { ok, wrong, locked }

/// The parent PIN on this device: salted hash in secure storage, with a growing lockout after wrong tries.
class ParentPinService {
  ParentPinService(this._storage, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const defaultPin = '1234';
  static const freeTries = 5;
  static const _maxLockMinutes = 15;
  static const _saltKey = 'parent_pin_salt';
  static const _hashKey = 'parent_pin_hash';
  static const _failuresKey = 'parent_pin_failures';

  final FlutterSecureStorage _storage;
  final DateTime Function() _clock;

  Future<String> _salt() async {
    var salt = await _storage.read(key: _saltKey);
    if (salt == null || salt.isEmpty) {
      final random = Random.secure();
      salt = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await _storage.write(key: _saltKey, value: salt);
    }
    return salt;
  }

  Future<String> _hash(String pin) async => sha256.convert(utf8.encode('${await _salt()}:$pin')).toString();

  /// Creates the stored hash on first start, taking over a PIN from very old versions if there is one.
  Future<void> init({String? legacyPin}) async {
    final stored = await _storage.read(key: _hashKey);
    if (stored != null && stored.isNotEmpty) return;
    final pin = (legacyPin != null && legacyPin.isNotEmpty) ? legacyPin : defaultPin;
    await _storage.write(key: _hashKey, value: await _hash(pin));
  }

  Future<bool> isDefault() async {
    final stored = await _storage.read(key: _hashKey);
    return stored == null || stored.isEmpty || stored == await _hash(defaultPin);
  }

  Future<(int, DateTime?)> _failures() async {
    final parts = (await _storage.read(key: _failuresKey) ?? '').split('|');
    final until = parts.length > 1 ? int.tryParse(parts[1]) : null;
    return (int.tryParse(parts[0]) ?? 0, until == null ? null : DateTime.fromMillisecondsSinceEpoch(until));
  }

  /// Time left until another try is allowed; zero when not locked.
  Future<Duration> lockRemaining() async {
    final (_, until) = await _failures();
    if (until == null) return Duration.zero;
    final left = until.difference(_clock());
    if (left.isNegative) return Duration.zero;
    // A clock that was moved back must not turn a short lock into a long one
    const longest = Duration(minutes: _maxLockMinutes);
    return left > longest ? longest : left;
  }

  /// Checks a PIN. [otherwiseCorrect] is for the grown-up question, which shares the same tries.
  Future<PinCheck> check(String pin, {bool otherwiseCorrect = false}) async {
    if (await lockRemaining() > Duration.zero) return PinCheck.locked;
    final stored = await _storage.read(key: _hashKey);
    final matches = stored == null || stored.isEmpty ? pin == defaultPin : stored == await _hash(pin);
    if (matches || otherwiseCorrect) {
      await _storage.delete(key: _failuresKey);
      return PinCheck.ok;
    }
    final count = (await _failures()).$1 + 1;
    if (count < freeTries) {
      await _storage.write(key: _failuresKey, value: '$count');
      return PinCheck.wrong;
    }
    final minutes = min(_maxLockMinutes, 1 << min(count - freeTries, 4));
    final until = _clock().add(Duration(minutes: minutes));
    await _storage.write(key: _failuresKey, value: '$count|${until.millisecondsSinceEpoch}');
    return PinCheck.locked;
  }

  /// Returns false for PINs that are too short, not digits, or the well-known default.
  Future<bool> set(String pin) async {
    if (pin == defaultPin || !RegExp(r'^\d{4,}$').hasMatch(pin)) return false;
    await _storage.write(key: _hashKey, value: await _hash(pin));
    await _storage.delete(key: _failuresKey);
    return true;
  }

  Future<void> resetToDefault() async {
    await _storage.write(key: _hashKey, value: await _hash(defaultPin));
    await _storage.delete(key: _failuresKey);
  }
}
