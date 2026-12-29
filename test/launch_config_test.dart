import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/launch_config.dart';
import 'package:vgv_cli/domain/entities/project_config.dart';

void main() {
  late File file;
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('vgv_launch_');
    addTearDown(() => dir.deleteSync(recursive: true));
    file = File('${dir.path}/.vscode/launch.json');
  });

  List<String> programs(String json) => <String>[
        for (final c in (jsonDecode(json) as Map)['configurations'] as List)
          '${(c as Map)['program']} ${(c['args'] as List?)?.last ?? ''}'.trim(),
      ];

  test('creates the file with every flavor and mode', () {
    expect(const LaunchConfig().add(file, 'shop', <Flavor>[Flavor.dev]), isTrue);
    expect(programs(file.readAsStringSync()),
        List<String>.filled(3, 'lib/main_dev.dart dev'));
  });

  test('macOS has no flavors: it gets an entry without them', () {
    final json = const LaunchConfig()
        .render('shop', <Flavor>[Flavor.dev, Flavor.production], macos: true);
    final configs = ((jsonDecode(json) as Map)['configurations'] as List).cast<Map>();
    final macos = configs.where((c) => c['deviceId'] == 'macos').toList();
    expect(configs, hasLength(8));
    expect(macos.map((c) => c['program']),
        <String>['lib/main_dev.dart', 'lib/main_production.dart']);
    expect(macos.every((c) => !c.containsKey('args')), isTrue);
  });

  test('adds only the missing flavors and keeps the rest of the file', () {
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(const LaunchConfig()
          .render('shop', <Flavor>[Flavor.dev, Flavor.production]));
    final before = file.readAsStringSync();
    expect(const LaunchConfig().add(file, 'shop', Flavor.values), isTrue);
    final after = file.readAsStringSync();
    expect(programs(after), <String>[
      ...List<String>.filled(3, 'lib/main_staging.dart staging'),
      ...programs(before),
    ]);
    // A second run has nothing to add.
    const LaunchConfig().add(file, 'shop', Flavor.values);
    expect(file.readAsStringSync(), after);
  });

  test('works on a file with comments or without configurations', () {
    file
      ..createSync(recursive: true)
      ..writeAsStringSync('''{
  // "configurations": [ in a comment
  "configurations": [
    // mine
    {"program": "lib/main.dart"},
  ]
}''');
    const LaunchConfig().add(file, 'shop', <Flavor>[Flavor.dev]);
    expect(file.readAsStringSync(), contains('    },\n    // mine\n    {"program"'));

    file.writeAsStringSync('{"version": "0.2.0",\n"configurations": []}');
    const LaunchConfig().add(file, 'shop', <Flavor>[Flavor.dev]);
    expect(programs(file.readAsStringSync()), hasLength(3));

    file.writeAsStringSync('{}');
    expect(const LaunchConfig().add(file, 'shop', <Flavor>[Flavor.dev]), isFalse);
    expect(file.readAsStringSync(), '{}');
  });
}
