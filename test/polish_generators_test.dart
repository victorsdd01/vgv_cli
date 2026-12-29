import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/polish_generators.dart';
import 'package:vgv_cli/domain/entities/project_config.dart';

void main() {
  test('icon config lists only the platforms the project has', () async {
    final tmp = Directory.systemTemp.createTempSync('vgv_icons_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final master = File(p.join(tmp.path, 'master.png'))..writeAsBytesSync([0]);
    final root = Directory(p.join(tmp.path, 'app'))..createSync();
    File(p.join(root.path, 'pubspec.yaml'))
        .writeAsStringSync('name: app\n\ndev_dependencies:\n  test: any\n');

    final original = Directory.current;
    Directory.current = tmp;
    try {
      await const IconSetGenerator().generate(ProjectConfig(
        projectName: 'app',
        organizationName: 'com.acme',
        stateManagement: StateManagementType.bloc,
        architecture: ArchitectureType.cleanArchitecture,
        platforms: const [
          PlatformType.mobile,
          PlatformType.web,
          PlatformType.desktop,
        ],
        desktopPlatform: DesktopPlatform.custom,
        customDesktopPlatforms: const CustomDesktopPlatforms(
            windows: false, macos: true, linux: false),
        iconMasterPath: master.path,
      ));
    } finally {
      Directory.current = original;
    }

    final yaml =
        File(p.join(root.path, 'flutter_launcher_icons.yaml')).readAsStringSync();
    expect(yaml, contains('android: true'));
    expect(yaml, contains('ios: true'));
    expect(yaml, contains('  web:'));
    expect(yaml, contains('  macos:'));
    expect(yaml, isNot(contains('windows')));
  });

  test('the Android icon extends the color of its corner', () async {
    Future<String> background(img.Image icon) async {
      final root = Directory.systemTemp.createTempSync('vgv_adaptive_');
      addTearDown(() => root.deleteSync(recursive: true));
      final master = File(p.join(root.path, 'master.png'))
        ..writeAsBytesSync(img.encodePng(icon));
      await const IconSetGenerator().generate(ProjectConfig(
        projectName: root.path,
        organizationName: 'com.acme',
        stateManagement: StateManagementType.bloc,
        architecture: ArchitectureType.cleanArchitecture,
        iconMasterPath: master.path,
      ));
      return RegExp('adaptive_icon_background: "(.*)"')
          .firstMatch(File(p.join(root.path, 'flutter_launcher_icons.yaml'))
              .readAsStringSync())![1]!;
    }

    final solid = img.Image(width: 8, height: 8)..clear(img.ColorRgb8(30, 60, 200));
    expect(await background(solid), '#1E3CC8');
    expect(await background(img.Image(width: 8, height: 8, numChannels: 4)), '#FFFFFF');
  });

  group('addPubspecDependency', () {
    String add(String pubspec, {bool dev = false}) {
      final tmp = Directory.systemTemp.createTempSync('vgv_pubspec_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final file = File(p.join(tmp.path, 'pubspec.yaml'))..writeAsStringSync(pubspec);
      addPubspecDependency(tmp.path, 'window_manager', '^0.4.3', dev: dev);
      return file.readAsStringSync();
    }

    test('does not take dev_dependencies for dependencies', () {
      expect(
        add('dev_dependencies:\n  test: any\ndependencies: # app\n  path: any\n'),
        'dev_dependencies:\n  test: any\n'
        'dependencies: # app\n  window_manager: ^0.4.3\n  path: any\n',
      );
    });

    test('creates the section when it is missing', () {
      expect(add('name: x\ndependencies:\n  path: any\n', dev: true),
          endsWith('\ndev_dependencies:\n  window_manager: ^0.4.3\n'));
    });
  });

  test('the window title is a valid Dart string', () async {
    final tmp = Directory.systemTemp.createTempSync('vgv_window_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    File(p.join(tmp.path, 'lib', 'main.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('void main() {\n  run();\n}\n');
    await const DesktopWindowGenerator().generate(ProjectConfig(
      projectName: tmp.path,
      organizationName: 'com.acme',
      appName: r"Victor's $App",
      stateManagement: StateManagementType.bloc,
      architecture: ArchitectureType.cleanArchitecture,
      platforms: const <PlatformType>[PlatformType.desktop],
      desktopWindow: true,
    ));
    expect(File(p.join(tmp.path, 'lib', 'main.dart')).readAsStringSync(),
        contains(r"title: 'Victor\'s \$App',"));
  });
}
