import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where API keys live (design §5.1): Android secure storage only. Never logged, never exported.
abstract class KeyStore {
  Future<String?> read(String name);

  /// A null [value] deletes the key.
  Future<void> write(String name, String? value);
}

class SecureKeyStore implements KeyStore {
  SecureKeyStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String name) => _s.read(key: 'key.$name');

  @override
  Future<void> write(String name, String? value) =>
      value == null || value.isEmpty ? _s.delete(key: 'key.$name') : _s.write(key: 'key.$name', value: value);
}

class MemoryKeyStore implements KeyStore {
  final _keys = <String, String>{};

  @override
  Future<String?> read(String name) async => _keys[name];

  @override
  Future<void> write(String name, String? value) async =>
      value == null || value.isEmpty ? _keys.remove(name) : _keys[name] = value;
}
