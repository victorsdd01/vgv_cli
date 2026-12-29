import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStorageUtils {
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    // flutter_secure_storage 10+ encrypts by default (AES-GCM + RSA OAEP key
    // wrapping), so the old `encryptedSharedPreferences` flag is gone.
    aOptions: AndroidOptions(),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    // Without a provisioning profile, the macOS data-protection keychain
    // rejects every write (-34018), so this uses the login keychain. Its
    // entries are shared by name between apps: accountName keeps them apart.
    // Until you set a signing team in Xcode, macOS asks for permission again
    // after each rebuild.
    mOptions: MacOsOptions(accountName: 'template_project', usesDataProtectionKeychain: false),
  );

  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  Future<String?> read(String key) => _storage.read(key: key);

  Future<void> delete(String key) => _storage.delete(key: key);

  Future<void> deleteAll() => _storage.deleteAll();

  Future<Map<String, String>> readAll() => _storage.readAll();
}

