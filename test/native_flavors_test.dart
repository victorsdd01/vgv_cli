import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/flavor_icon_generator.dart';
import 'package:vgv_cli/data/datasources/file_system_datasource.dart';
import 'package:vgv_cli/domain/entities/project_config.dart';

/// The parts of a `flutter create` pbxproj the flavor generator edits.
String _pbxproj() {
  String config(String id, String name, String settings) => '\t\t$id /* $name */ = {\n'
      '\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {\n$settings\t\t\t};\n'
      '\t\t\tname = $name;\n\t\t};';
  String list(String comment, List<(String, String)> members) =>
      '\t\t${'A' * 24} /* $comment */ = {\n\t\t\tisa = XCConfigurationList;\n'
      '\t\t\tbuildConfigurations = (\n'
      '${members.map((m) => '\t\t\t\t${m.$1} /* ${m.$2} */,\n').join()}\t\t\t);\n\t\t};';
  String id(int n) => '97C147$n'.padRight(24, '0');
  const runner = '\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;\n'
      '\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.acme.shopApp;\n';
  const names = <String>['Debug', 'Release', 'Profile'];
  return <String>[
    '/* Begin PBXFileReference section */',
    '/* End PBXFileReference section */',
    '\t\t\tchildren = (',
    '\t\t\t\t9740EEB31CF90195004384FC /* Generated.xcconfig */,',
    '\t\t\t);',
    '/* Begin XCBuildConfiguration section */',
    for (var i = 0; i < 3; i++) config(id(10 + i), names[i], ''),
    for (var i = 0; i < 3; i++) config(id(20 + i), names[i], runner),
    '/* End XCBuildConfiguration section */',
    list('Build configuration list for PBXProject "Runner"',
        <(String, String)>[for (var i = 0; i < 3; i++) (id(10 + i), names[i])]),
    list('Build configuration list for PBXNativeTarget "Runner"',
        <(String, String)>[for (var i = 0; i < 3; i++) (id(20 + i), names[i])]),
    '',
  ].join('\n');
}

void main() {
  late String root;
  setUp(() {
    final tmp = Directory.systemTemp.createTempSync('vgv_native_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    root = p.join(tmp.path, 'shop_app');
  });

  File file(String path) => File(p.join(root, path));

  Future<void> addFlavors(List<Flavor> flavors) =>
      FileSystemDataSourceImpl().configureFlavors(ProjectConfig(
        projectName: root,
        organizationName: 'com.acme',
        appName: 'Shop',
        stateManagement: StateManagementType.bloc,
        architecture: ArchitectureType.cleanArchitecture,
        flavors: flavors,
      ));

  test('iOS: a flavor added later does not duplicate the existing ones', () async {
    file('ios/Runner.xcodeproj/project.pbxproj')
      ..createSync(recursive: true)
      ..writeAsStringSync(_pbxproj());
    Directory(p.join(root, 'ios', 'Flutter')).createSync();

    String pbx() => file('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    int count(String name) => 'name = "$name";'.allMatches(pbx()).length;

    await addFlavors(const <Flavor>[Flavor.dev, Flavor.production]);
    final before = pbx();
    // Project + Runner target.
    expect(count('Debug-dev'), 2);

    // Same set again: nothing to do.
    await addFlavors(const <Flavor>[Flavor.dev, Flavor.production]);
    expect(pbx(), before);

    await addFlavors(Flavor.values);
    for (final name in <String>['Debug-dev', 'Debug-staging', 'Release-prod']) {
      expect(count(name), 2, reason: name);
    }
    expect(pbx(), contains('PRODUCT_BUNDLE_IDENTIFIER = "com.acme.shopApp.stage";'));
    expect(file('ios/Runner.xcodeproj/xcshareddata/xcschemes/staging.xcscheme').existsSync(),
        isTrue);
    // Every object keeps a unique id.
    final ids = RegExp(r'^\t\t(FF[0-9A-F]{22}) /\*', multiLine: true)
        .allMatches(pbx())
        .map((m) => m.group(1)!)
        .toList();
    expect(ids.toSet().length, ids.length);
    expect(ids, isNotEmpty);
  });

  test('icons: supports the single-size icon set of Xcode 14+', () async {
    const set = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    file('$set/icon.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(img.encodePng(img.Image(width: 1024, height: 1024)));
    // No `scale`, and a slot without an image.
    file('$set/Contents.json').writeAsStringSync(jsonEncode(<String, dynamic>{
      'images': <dynamic>[
        <String, String>{
          'filename': 'icon.png', 'idiom': 'universal', 'platform': 'ios',
          'size': '1024x1024',
        },
        <String, dynamic>{'idiom': 'universal', 'size': '1024x1024'},
      ],
    }));

    await const FlavorIconGenerator()
        .generate(projectName: root, flavors: const <Flavor>[Flavor.dev]);

    final dev = file('ios/Runner/Assets.xcassets/AppIcon-dev.appiconset/icon.png');
    expect(img.decodePng(dev.readAsBytesSync())!.width, 1024);
  });
}
