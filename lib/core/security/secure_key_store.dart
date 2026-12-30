import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract interface class SecureKeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class AndroidSecureKeyStore implements SecureKeyStore {
  static const _channel = MethodChannel('ceila/secure_storage');
  final Map<String, String> _memoryFallback = {};

  static bool get _useNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<String?> read(String key) async {
    if (!_useNative) return _memoryFallback[key];
    try {
      return await _channel.invokeMethod<String>('read', {'key': key});
    } on MissingPluginException {
      return _memoryFallback[key];
    }
  }

  @override
  Future<void> write(String key, String value) async {
    if (!_useNative) {
      _memoryFallback[key] = value;
      return;
    }
    try {
      await _channel.invokeMethod<void>('write', {'key': key, 'value': value});
    } on MissingPluginException {
      _memoryFallback[key] = value;
    }
  }

  @override
  Future<void> delete(String key) async {
    if (!_useNative) {
      _memoryFallback.remove(key);
      return;
    }
    try {
      await _channel.invokeMethod<void>('delete', {'key': key});
    } on MissingPluginException {
      _memoryFallback.remove(key);
    }
  }
}
