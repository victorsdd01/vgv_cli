import 'dart:io';

import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/dependency_versions.dart';
import 'package:vgv_cli/data/datasources/file_system_datasource.dart';
import 'package:vgv_cli/domain/entities/project_config.dart';
import 'package:yaml/yaml.dart';

/// What `flutter create` writes, without its comments.
String _created(String sdk, {String extra = ''}) => '''
name: shop
description: "A new Flutter project."
version: 1.0.0+1

environment:
  sdk: $sdk

dependencies:
  flutter:
    sdk: flutter
$extra  cupertino_icons: ^1.0.8

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0

flutter:
  uses-material-design: true
''';

void main() {
  Future<YamlMap> add(String pubspec) async {
    final dir = Directory.systemTemp.createTempSync('vgv_deps_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/pubspec.yaml')..writeAsStringSync(pubspec);
    await FileSystemDataSourceImpl().addDependencies(
        dir.path, StateManagementType.bloc, true, true, true);
    return loadYaml(file.readAsStringSync()) as YamlMap; // throws on repeated keys
  }

  test('keeps what flutter create wrote and adds ours', () async {
    final pubspec = await add(_created('^3.13.4'));
    final deps = pubspec['dependencies'] as YamlMap;
    expect(deps['flutter'], <String, String>{'sdk': 'flutter'});
    expect(deps['cupertino_icons'], '^1.0.8');
    expect(deps['flutter_bloc'], kDependencyVersions['flutter_bloc']);
    expect(deps, isNot(contains('material_ui')));
    final dev = pubspec['dev_dependencies'] as YamlMap;
    expect(dev['flutter_test'], <String, String>{'sdk': 'flutter'});
    expect(dev['freezed'], kDevDependencyVersions['freezed']);
    expect((pubspec['environment'] as YamlMap)['sdk'], '^3.13.4');
  });

  test('Flutter 3.50 already depends on material_ui', () async {
    final pubspec = await add(_created('^3.14.4', extra: '  material_ui: ^1.1.0\n'));
    expect((pubspec['dependencies'] as YamlMap)['material_ui'],
        kMaterialUiVersions['material_ui']);
  });
}
