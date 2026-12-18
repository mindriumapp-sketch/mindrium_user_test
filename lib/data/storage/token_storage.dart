import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'auth_session_storage.dart';

class TokenStorage {
  static const _kAccess = 'access_token';
  static const _kRefresh = 'refresh_token';
  TokenStorage({FlutterSecureStorage storage = const FlutterSecureStorage()}) : _s = storage;
  final FlutterSecureStorage _s;
  static int _generation = 0;
  static int get generation => _generation;
  static Future<void> _pending = Future<void>.value();

  Future<T> _queue<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> _write(String access, String refresh) async {
    await _s.write(key: _kAccess, value: access);
    await _s.write(key: _kRefresh, value: refresh);
  }

  Future<void> save(String access, String refresh) => _queue(() async {
    _generation++;
    await _write(access, refresh);
  });

  Future<bool> rotate(String access, String refresh, int expectedGeneration) =>
      _queue(() async {
        if (_generation != expectedGeneration) return false;
        await _write(access, refresh);
        return true;
      });

  Future<String?> get access => _queue(() => _s.read(key: _kAccess));
  Future<String?> get refresh => _queue(() => _s.read(key: _kRefresh));

  Future<void> _delete() async {
    await _s.delete(key: _kAccess);
    await _s.delete(key: _kRefresh);
  }

  Future<void> clear() => _queue(() async {
    _generation++;
    await _delete();
  });

  Future<int?> clearSession({int? expectedGeneration}) => _queue(() async {
    if (expectedGeneration != null && expectedGeneration != _generation) return null;
    final ended = ++_generation;
    await _delete();
    await AuthSessionStorage().clear();
    return ended;
  });

  Future<void> saveIdentity({
    required int expectedGeneration,
    required String uid,
    required String patientId,
    required String email,
  }) => _queue(() async {
    if (expectedGeneration != _generation) return;
    await AuthSessionStorage().save(uid: uid, patientId: patientId, email: email);
  });
}
