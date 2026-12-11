import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class YtmCredentials {
  final String cookieHeader;
  final String? accountName;
  final String? accountHandle;
  final String? avatarUrl;

  const YtmCredentials({
    required this.cookieHeader,
    this.accountName,
    this.accountHandle,
    this.avatarUrl,
  });

  bool get isValid =>
      cookieHeader.contains('SAPISID') ||
      cookieHeader.contains('__Secure-3PAPISID');
}

/// Hardware-backed encrypted store (Keystore, Keychain, DPAPI, Secret Service).
class CredentialStore {
  static const _keyYtmCookie = 'aetheria_ytm_cookie';
  static const _keyYtmAccountName = 'aetheria_ytm_account_name';
  static const _keyYtmAccountHandle = 'aetheria_ytm_account_handle';
  static const _keyYtmAvatarUrl = 'aetheria_ytm_avatar';
  static const _keyGemini = 'aetheria_byok_gemini';
  static const _keyOpenAi = 'aetheria_byok_openai';
  static const _keyDeepL = 'aetheria_byok_deepl';

  final FlutterSecureStorage _storage;

  CredentialStore()
      : _storage = const FlutterSecureStorage(
          aOptions: AndroidOptions(),
        );

  Future<YtmCredentials?> loadYtmCredentials() async {
    try {
      final cookie = await _storage.read(key: _keyYtmCookie);
      if (cookie == null || cookie.trim().isEmpty) return null;
      return YtmCredentials(
        cookieHeader: cookie,
        accountName: await _storage.read(key: _keyYtmAccountName),
        accountHandle: await _storage.read(key: _keyYtmAccountHandle),
        avatarUrl: await _storage.read(key: _keyYtmAvatarUrl),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveYtmCredentials(YtmCredentials creds) async {
    await _storage.write(key: _keyYtmCookie, value: creds.cookieHeader);
    if (creds.accountName != null) {
      await _storage.write(key: _keyYtmAccountName, value: creds.accountName);
    }
    if (creds.accountHandle != null) {
      await _storage.write(
          key: _keyYtmAccountHandle, value: creds.accountHandle);
    }
    if (creds.avatarUrl != null) {
      await _storage.write(key: _keyYtmAvatarUrl, value: creds.avatarUrl);
    }
  }

  Future<void> clearYtmCredentials() async {
    await _storage.delete(key: _keyYtmCookie);
    await _storage.delete(key: _keyYtmAccountName);
    await _storage.delete(key: _keyYtmAccountHandle);
    await _storage.delete(key: _keyYtmAvatarUrl);
  }

  Future<String?> loadApiKey(String provider) async {
    try {
      return await _storage.read(key: _providerKey(provider));
    } catch (_) {
      return null;
    }
  }

  Future<void> saveApiKey(String provider, String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: _providerKey(provider));
    } else {
      await _storage.write(key: _providerKey(provider), value: trimmed);
    }
  }

  String _providerKey(String provider) => switch (provider) {
        'gemini' => _keyGemini,
        'openai' => _keyOpenAi,
        'deepl' => _keyDeepL,
        _ => 'aetheria_byok_$provider',
      };
}
