import 'dart:io';

import 'package:path/path.dart' as p;

/// What [AndroidSigning.configure] did.
enum AndroidSigningResult {
  /// The release build now reads `android/key.properties`.
  configured,

  /// The project already declares its own `signingConfigs`; left untouched.
  alreadyConfigured,

  /// No Gradle file, or one this cannot edit safely.
  unsupported,
}

/// Makes the Android **release** build sign with the keystore described in
/// `android/key.properties`, falling back to the debug key when that file is
/// not there (so `flutter run --release` keeps working on any machine).
///
/// `flutter create` signs release builds with the debug key, which the Play
/// Store rejects, so neither Fastlane nor CI could ever deploy without this.
class AndroidSigning {
  const AndroidSigning();

  AndroidSigningResult configure(String projectRoot) {
    final app = p.join(projectRoot, 'android', 'app');
    final kts = File(p.join(app, 'build.gradle.kts'));
    final groovy = File(p.join(app, 'build.gradle'));
    final kotlin = kts.existsSync();
    final file = kotlin ? kts : groovy;
    if (!file.existsSync()) return AndroidSigningResult.unsupported;

    final source = file.readAsStringSync();
    if (RegExp(r'^\s*signingConfigs\s*\{', multiLine: true).hasMatch(source)) {
      return AndroidSigningResult.alreadyConfigured;
    }
    final updated = kotlin ? _kotlin(source) : _groovy(source);
    if (updated == null) return AndroidSigningResult.unsupported;
    file.writeAsStringSync(updated);
    return AndroidSigningResult.configured;
  }

  static final RegExp _android = RegExp(r'^android\s*\{', multiLine: true);
  static final RegExp _buildTypes = RegExp(r'^([ \t]*)buildTypes\s*\{', multiLine: true);

  /// The two TODO lines `flutter create` leaves above the debug signing.
  static final RegExp _todo = RegExp(
    r'^[ \t]*// TODO: Add your own signing config for the release build\.\n'
    r'(?:[ \t]*// Signing with the debug keys for now.*\n)?',
    multiLine: true,
  );

  String? _kotlin(String source) {
    final debug = RegExp(r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)');
    if (!_android.hasMatch(source) ||
        !_buildTypes.hasMatch(source) ||
        !debug.hasMatch(source)) {
      return null;
    }
    var s = source
        .replaceFirst(_todo, '')
        .replaceFirst(
          debug,
          'signingConfig = signingConfigs.findByName("release") '
          '?: signingConfigs.getByName("debug")',
        )
        .replaceFirst(_android, '''
// Release signing: android/key.properties (git-ignored). Without it, release
// builds fall back to the debug key and cannot be uploaded to the Play Store.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {''')
        .replaceFirst(_buildTypes, '''
    signingConfigs {
        if (!keystoreProperties.isEmpty) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {''');
    // Kotlin imports must come before anything else in the script.
    if (!s.contains('import java.util.Properties')) {
      s = 'import java.util.Properties\n\n$s';
    }
    return s;
  }

  String? _groovy(String source) {
    final debug = RegExp(r'signingConfig\s*=?\s*signingConfigs\.debug');
    if (!_android.hasMatch(source) ||
        !_buildTypes.hasMatch(source) ||
        !debug.hasMatch(source)) {
      return null;
    }
    return source
        .replaceFirst(_todo, '')
        .replaceFirst(
          debug,
          'signingConfig = signingConfigs.findByName("release") ?: signingConfigs.debug',
        )
        .replaceFirst(_android, '''
// Release signing: android/key.properties (git-ignored). Without it, release
// builds fall back to the debug key and cannot be uploaded to the Play Store.
def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.withInputStream { keystoreProperties.load(it) }
}

android {''')
        .replaceFirst(_buildTypes, '''
    signingConfigs {
        if (!keystoreProperties.isEmpty()) {
            release {
                keyAlias keystoreProperties["keyAlias"]
                keyPassword keystoreProperties["keyPassword"]
                storeFile file(keystoreProperties["storeFile"])
                storePassword keystoreProperties["storePassword"]
            }
        }
    }

    buildTypes {''');
  }
}
