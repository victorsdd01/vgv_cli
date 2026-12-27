import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/template_contents.dart';
import 'package:vgv_cli/core/utils/material_ui.dart';

void main() {
  const framework = '''
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../generated/l10n.dart';

final delegates = <LocalizationsDelegate<dynamic>>[
  S.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];
''';

  test('imports and localizations move together', () {
    expect(MaterialUi.toPackageSource(framework), '''
import 'package:material_ui/material_ui.dart';
import '../generated/l10n.dart';

final delegates = <LocalizationsDelegate<dynamic>>[
  S.delegate,
  ...GlobalMaterialLocalizations.delegates,
];
''');
  });

  test('works on a list in one line and in any order', () {
    final result = MaterialUi.toPackageSource('''
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
const a = [GlobalWidgetsLocalizations.delegate, GlobalMaterialLocalizations.delegate, S.delegate];
const b = [S.delegate, GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate];
''');
    expect(result, contains("import 'package:material_ui/material_ui.dart';"));
    expect(result, contains('a = [...GlobalMaterialLocalizations.delegates, S.delegate];'));
    expect(result, contains('b = [S.delegate, ...GlobalMaterialLocalizations.delegates, ];'));
  });

  test('applying it twice changes nothing more', () {
    final once = MaterialUi.toPackageSource(framework);
    expect(MaterialUi.toPackageSource(once), once);
  });

  test('goes back to the framework, which has the same `delegates`', () {
    expect(MaterialUi.toFrameworkSource(MaterialUi.toPackageSource(framework)), '''
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../generated/l10n.dart';

final delegates = <LocalizationsDelegate<dynamic>>[
  S.delegate,
  ...GlobalMaterialLocalizations.delegates,
];
''');
    const other = "import 'package:flutter/widgets.dart';\n";
    expect(MaterialUi.toFrameworkSource(other), other);
  });

  test('no template is left on the framework', () {
    final root = Directory.systemTemp.createTempSync('vgv_material_');
    addTearDown(() => root.deleteSync(recursive: true));
    final templates = <String, String>{
      ...TemplateContents.templates,
      ...TemplateContents.testTemplates,
    };
    templates.forEach((path, content) {
      if (!path.endsWith('.dart')) return;
      File(p.join(root.path, 'lib', path))
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
    });
    expect(const MaterialUi().rewrite(root.path, toPackage: true), greaterThan(10));
    for (final file in root.listSync(recursive: true).whereType<File>()) {
      expect(file.readAsStringSync(),
          isNot(matches(r'package:(flutter/(material|cupertino)|flutter_localizations)')),
          reason: file.path);
    }
  });
}
