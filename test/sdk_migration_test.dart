import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/dependency_versions.dart';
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
    final plan = _plan(pubspec, '3.13.4', '3.14.4', flutter: '3.50.4');
    expect(plan.pubspec, pubspec);
    expect(plan.changes, isEmpty);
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
