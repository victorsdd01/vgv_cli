import 'dart:io';

import 'package:path/path.dart' as p;

/// Flutter 3.50 moved Material out of the framework, to the `material_ui`
/// package, and deprecated `package:flutter/material.dart`.
///
/// Both have the same names but are different types: a `material_ui` text
/// field does not take Flutter's `InputDecoration`, and a `material_ui` screen
/// does not find Flutter's `MaterialLocalizations` when it opens. So a project
/// moves completely, together with the packages it draws with
/// (`flutter_form_builder`, `talker_flutter`), or not at all.
class MaterialUi {
  const MaterialUi();

  /// Whether the project in [root] depends on `material_ui`.
  static bool usedBy(String root) {
    final pubspec = File(p.join(root, 'pubspec.yaml'));
    return pubspec.existsSync() && usedIn(pubspec.readAsStringSync());
  }

  static bool usedIn(String pubspec) =>
      RegExp(r'^  material_ui:', multiLine: true).hasMatch(pubspec);

  /// Moves the code of the project in [root] to the packages, or back to the
  /// framework. Returns how many files changed.
  int rewrite(String root, {required bool toPackage}) {
    var changed = 0;
    for (final dir in const <String>['lib', 'test', 'integration_test']) {
      final directory = Directory(p.join(root, dir));
      if (!directory.existsSync()) continue;
      for (final file in directory.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final source = file.readAsStringSync();
        final result = toPackage ? toPackageSource(source) : toFrameworkSource(source);
        if (result == source) continue;
        file.writeAsStringSync(result);
        changed++;
      }
    }
    return changed;
  }

  /// Whether any code of the project in [root] uses Cupertino, which moved to
  /// a package of its own.
  static bool usesCupertino(String root) {
    final lib = Directory(p.join(root, 'lib'));
    return lib.existsSync() &&
        lib.listSync(recursive: true).whereType<File>().any((f) =>
            f.path.endsWith('.dart') && f.readAsStringSync().contains(_cupertino));
  }

  static const String _material = 'package:flutter/material.dart';
  static const String _cupertino = 'package:flutter/cupertino.dart';
  static const String _materialUi = 'package:material_ui/material_ui.dart';
  static const String _cupertinoUi = 'package:cupertino_ui/cupertino_ui.dart';
  static const String _localizations =
      'package:flutter_localizations/flutter_localizations.dart';

  static const String _otherDelegate =
      r'Global(?:Widgets|Cupertino)Localizations\.delegate\b[ \t]*,?';

  /// [source] with the imports of the packages. The localizations of Material
  /// and Cupertino moved with them; `delegates` has all of them.
  static String toPackageSource(String source) {
    var s = source;
    if (s.contains(_localizations) && s.contains('GlobalMaterialLocalizations')) {
      s = s
          .replaceAll(RegExp('^[ \\t]*$_otherDelegate[ \\t]*\\n', multiLine: true), '')
          .replaceAll(RegExp('$_otherDelegate[ \\t]*'), '')
          .replaceAll(RegExp(r'(?<!\.)GlobalMaterialLocalizations\.delegate\b'),
              '...GlobalMaterialLocalizations.delegates')
          .replaceAll(_localizations, _materialUi);
    }
    return _withoutRepeatedImports(
        s.replaceAll(_material, _materialUi).replaceAll(_cupertino, _cupertinoUi));
  }

  /// The opposite of [toPackageSource].
  static String toFrameworkSource(String source) {
    var s = source
        .replaceAll(_materialUi, _material)
        .replaceAll(_cupertinoUi, _cupertino);
    if (s != source && s.contains('GlobalMaterialLocalizations')) {
      s = s.replaceFirst("import '$_material';",
          "import '$_material';\nimport '$_localizations';");
    }
    return _withoutRepeatedImports(s);
  }

  static String _withoutRepeatedImports(String source) {
    final seen = <String>{};
    return source
        .split('\n')
        .where((line) => !line.startsWith('import ') || seen.add(line.trim()))
        .join('\n');
  }
}
