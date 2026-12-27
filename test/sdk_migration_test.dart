import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/dependency_versions.dart';
import 'package:vgv_cli/core/utils/material_ui.dart';
import 'package:vgv_cli/core/utils/sdk_migration.dart';
import 'package:yaml/yaml.dart';

final Map<String, String> _legacy = pinsForDart(3, 12);
final Map<String, String> _modern = pinsForDart(3, 13);

String _pubspec(Map<String, String> pins, {String sdk = '^3.12.2'}) => '''
name: shop
environment:
  sdk: $sdk

dependencies:
  flutter:
    sdk: flutter
  ${pubspecEntry(pins, 'go_router')}
  ${pubspecEntry(pins, 'drift')} # local db
  ${pubspecEntry(pins, 'talker_flutter')}
  http: ^1.2.0
dev_dependencies:
  ${pubspecEntry(pins, 'freezed')}
  ${pubspecEntry(pins, 'build_runner')}
''';

SdkMigration _plan(String pubspec, String from, String to,
        {bool vgv = true, String flutter = '3.47.5'}) =>
    SdkMigration.plan(pubspec,
        fromDart: from, toDart: to, toFlutter: flutter, vgvProject: vgv);

void main() {
  test('up and back down gives the verified set of each SDK', () {
    final up = _plan(_pubspec(_legacy), '3.12.2', '3.13.4');
    expect(up.pubspec, _pubspec(_modern, sdk: '^3.13.4'));
    expect(up.changes, contains('Dart SDK ^3.12.2 → ^3.13.4'));
    expect(up.changes, contains('freezed ${_legacy['freezed']} → ${_modern['freezed']}'));

    final down = _plan(up.pubspec, '3.13.4', '3.12.2', flutter: '3.44.8');
    expect(down.pubspec, _pubspec(_legacy));
  });

  test('changes nothing when both SDKs use the same versions', () {
    final pubspec = _pubspec(_modern, sdk: '^3.13.4');
    final plan = _plan(pubspec, '3.13.4', '3.13.7', flutter: '3.47.9');
    expect(plan.pubspec, pubspec);
    expect(plan.changes, isEmpty);
    expect(plan.materialUi, isNull);
  });

  group('Material as a package (Flutter 3.50)', () {
    final original = _pubspec(_modern, sdk: '^3.13.4');

    test('a vgv project moves with the packages that draw with it', () {
      final up = _plan(original, '3.13.4', '3.14.4', flutter: '3.50.4');
      expect(up.materialUi, isTrue);
      final deps = (loadYaml(up.pubspec) as YamlMap)['dependencies'] as YamlMap;
      expect(deps['material_ui'], kMaterialUiVersions['material_ui']);
      expect(deps['talker_flutter'], kMaterialUiVersions['talker_flutter']);
      expect(deps['cupertino_ui'], isNull);
      expect(up.pubspec, contains('  sdk: ^3.14.4'));

      // 3.47 can build it, so there is no need to undo it...
      final down = _plan(up.pubspec, '3.14.4', '3.13.4');
      expect(down.materialUi, isNull);
      expect(MaterialUi.usedIn(down.pubspec), isTrue);
      expect(down.pubspec, contains(pubspecEntry(kMaterialUiVersions, 'talker_flutter')));

      // ...3.44 cannot.
      final back = _plan(up.pubspec, '3.14.4', '3.12.2', flutter: '3.44.8');
      expect(back.materialUi, isFalse);
      expect(back.pubspec, _pubspec(_legacy));
    });

    test('takes Cupertino along when the code uses it', () {
      final plan = SdkMigration.plan(original,
          fromDart: '3.13.4',
          toDart: '3.14.4',
          toFlutter: '3.50.4',
          vgvProject: true,
          usesCupertino: true);
      expect(plan.pubspec, contains(pubspecEntry(kMaterialUiVersions, 'cupertino_ui')));
    });

    test('another project keeps its Material', () {
      final plan = _plan(original, '3.13.4', '3.14.4', vgv: false, flutter: '3.50.4');
      expect(plan.pubspec, original);
      expect(plan.materialUi, isNull);
    });
  });

  test("another project only gets what it cannot do without", () {
    final plan = _plan(_pubspec(_legacy), '3.12.2', '3.13.4', vgv: false);
    final deps = loadYaml(plan.pubspec) as YamlMap;
    expect((deps['dev_dependencies'] as YamlMap)['freezed'], _modern['freezed']);
    expect((deps['dependencies'] as YamlMap)['go_router'], _legacy['go_router']);
    expect((deps['dependencies'] as YamlMap)['http'], '^1.2.0');
  });

  test('respects versions the user chose', () {
    const pubspec = '''
environment:
  sdk: ">=3.5.0 <4.0.0"
dependencies:
  go_router: ^14.0.0
dev_dependencies:
  freezed: ^4.1.0
''';
    expect(_plan(pubspec, '3.12.2', '3.13.4').pubspec, pubspec);
  });

  test('going back lowers constraints the older SDK cannot meet', () {
    const pubspec = '''
environment:
  sdk: '>=3.13.0 <4.0.0'
  flutter: ">=3.47.0"
dependencies:
  flutter:
    sdk: flutter
''';
    final env = (loadYaml(_plan(pubspec, '3.13.4', '3.12.2', flutter: '3.44.8').pubspec)
        as YamlMap)['environment'] as YamlMap;
    expect(env, <String, String>{'sdk': '^3.12.2', 'flutter': '>=3.44.8'});
  });
}
