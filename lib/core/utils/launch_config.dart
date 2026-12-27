import 'dart:io';

import '../../domain/entities/project_config.dart';

/// The entries of `.vscode/launch.json`: every flavor in every mode, and once
/// more for macOS, whose Xcode project has no flavors and fails with
/// `--flavor`.
class LaunchConfig {
  const LaunchConfig();

  /// The whole file for a new project.
  String render(String name, List<Flavor> flavors,
          {bool nativeFlavors = true, bool macos = false}) =>
      '''{
  "version": "0.2.0",
  "configurations": [
${_entries(name, flavors, nativeFlavors, macos)}
  ]
}
''';

  /// Adds [flavors] to a project's [file], or creates it. The rest of the file
  /// is not touched: it is the user's, and may have comments. Returns whether
  /// the flavors can be launched from it.
  bool add(File file, String name, List<Flavor> flavors, {bool macos = false}) {
    if (!file.existsSync()) {
      file
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(render(name, flavors, macos: macos));
      return true;
    }
    final content = file.readAsStringSync();
    final missing = flavors
        .where((f) => !content.contains('lib/main_${f.entryPoint}.dart'))
        .toList();
    if (missing.isEmpty) return true;
    final list = RegExp(r'^\s*"configurations"\s*:\s*\[', multiLine: true)
        .firstMatch(content);
    if (list == null) return false;
    final rest = content.substring(list.end);
    final separator = rest.trimLeft().startsWith(']') ? '\n  ' : ',';
    file.writeAsStringSync('${content.substring(0, list.end)}\n'
        '${_entries(name, missing, true, macos)}$separator$rest');
    return true;
  }

  String _entries(
          String name, List<Flavor> flavors, bool nativeFlavors, bool macos) =>
      <String>[
        for (final flavor in flavors) ...<String>[
          for (final mode in const <String>['debug', 'profile', 'release'])
            _entry(name, flavor, mode, nativeFlavors),
          if (nativeFlavors && macos) '''    {
      "name": "$name (${flavor.displayName}) - macOS",
      "request": "launch",
      "type": "dart",
      "program": "lib/main_${flavor.entryPoint}.dart",
      "deviceId": "macos"
    }''',
        ],
      ].join(',\n');

  String _entry(String name, Flavor flavor, String mode, bool nativeFlavors) {
    final suffix = mode == 'debug'
        ? ''
        : ' - ${mode[0].toUpperCase()}${mode.substring(1)}';
    // `--flavor` only applies to native mobile targets; web and
    // Windows/Linux desktop reject it, so omit the arg there.
    final args = nativeFlavors
        ? '\n      "args": ["--flavor", "${flavor.flavorName}"],'
        : '';
    return '''    {
      "name": "$name (${flavor.displayName})$suffix",
      "request": "launch",
      "type": "dart",
      "program": "lib/main_${flavor.entryPoint}.dart",$args
      "flutterMode": "$mode"
    }''';
  }
}
