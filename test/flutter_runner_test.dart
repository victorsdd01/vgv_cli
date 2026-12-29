import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/flutter_runner.dart';
import 'package:vgv_cli/core/utils/flutter_versions.dart';

const String _releases = '''
{"releases": [
  {"version": "3.50.4", "channel": "stable", "dart_sdk_version": "3.14.4", "release_date": "2026-12-21"},
  {"version": "3.47.5", "channel": "stable", "dart_sdk_version": "3.13.4", "release_date": "2026-09-18"},
  {"version": "3.44.8", "channel": "stable", "dart_sdk_version": "3.12.2", "release_date": "2026-07-23"}
]}''';

const String _pubspec = '''
name: shop
environment:
  sdk: ^3.12.2
dependencies:
  flutter:
    sdk: flutter
dev_dependencies:
  freezed: ^3.2.5
  build_runner: ^2.15.1
''';

class _Tools {
  final List<String> calls = <String>[];

  /// Commands that fail, by the text they contain.
  final Set<String> failing = <String>{};
  String gitStatus = '';
  String fixes = '';
  bool fvm = true;

  Future<ProcessResult> run(String executable, List<String> args) async {
    final call = '$executable ${args.join(' ')}';
    calls.add(call);
    if (failing.any(call.contains)) {
      return ProcessResult(0, 1, '  error • Broken • lib/a.dart:1:1 • x', 'because');
    }
    if (call.contains('--version --machine')) {
      return ProcessResult(0, 0,
          '{"frameworkVersion": "3.44.8", "dartSdkVersion": "3.12.2"}', '');
    }
    if (call == 'fvm api list') {
      return ProcessResult(0, 0,
          '{"versions": [{"name": "3.44.8", "isSetup": true}, {"name": "3.47.5", "isSetup": true}, {"name": "3.50.4", "isSetup": true}]}', '');
    }
    if (call.contains('fix --dry-run')) return ProcessResult(0, 0, fixes, '');
    if (call.startsWith('git status')) return ProcessResult(0, 0, gitStatus, '');
    if (call.startsWith('fvm use')) Directory('.fvm').createSync();
    return ProcessResult(0, 0, '', '');
  }
}

void main() {
  late Directory dir;
  late _Tools tools;

  setUp(() {
    dir = Directory(p.join(
        Directory.systemTemp.createTempSync('vgv_flutter_').path, 'shop'))
      ..createSync();
    tools = _Tools();
    File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync(_pubspec);
    File(p.join(dir.path, 'lib', 'main.dart')).createSync(recursive: true);
    File(p.join(dir.path, '.github', 'workflows', 'ci.yml'))
      ..createSync(recursive: true)
      ..writeAsStringSync('  flutter-version: "3.44.8" # keep\n  node-version: "20"\n');
  });
  tearDown(() => dir.parent.deleteSync(recursive: true));

  Future<int> run(List<String> args) async {
    final original = Directory.current;
    Directory.current = dir;
    try {
      return await FlutterRunner(
        logger: Logger(level: Level.quiet),
        interactive: false,
        runProcess: tools.run,
        webAssets: (_) async => true,
        versions: FlutterVersions(
          client: MockClient((_) async => http.Response(_releases, 200)),
          runProcess: tools.run,
          fvmAvailable: () async => tools.fvm,
        ),
      ).run(args);
    } finally {
      Directory.current = original;
    }
  }

  String read(String path) => File(p.join(dir.path, path)).readAsStringSync();
  bool exists(String path) => File(p.join(dir.path, path)).existsSync();

  test('moves the project: pin, dependencies, code, CI', () async {
    expect(await run(<String>['3.47.5']), 0);
    expect(read('.fvmrc'), contains('"flutter": "3.47.5"'));
    expect(read('pubspec.yaml'), contains('  sdk: ^3.13.4'));
    expect(read('pubspec.yaml'), contains('  freezed: ^4.'));
    expect(read('.github/workflows/ci.yml'),
        '  flutter-version: "3.47.5" # keep\n  node-version: "20"\n');
    // The old SDK is the global one; from the pin on, everything uses FVM.
    expect(tools.calls, containsAllInOrder(<String>[
      'dart format --output=none --set-exit-if-changed lib',
      'fvm use 3.47.5 --force --skip-pub-get',
      'fvm flutter pub get',
      'fvm dart run build_runner build',
      'fvm dart fix --apply',
      'fvm dart format lib',
      'fvm flutter analyze --no-fatal-infos --no-fatal-warnings',
    ]));
  });

  test('leaves the project as it was when the dependencies do not resolve', () async {
    tools.failing.add('pub get');
    final ci = read('.github/workflows/ci.yml');
    expect(await run(<String>['3.47.5']), 1);
    expect(read('pubspec.yaml'), _pubspec);
    expect(read('.github/workflows/ci.yml'), ci);
    expect(exists('.fvmrc'), isFalse);
    expect(exists('.vscode/settings.json'), isFalse);
    expect(Directory(p.join(dir.path, '.fvm')).existsSync(), isFalse);
    // With the SDK it had, so the editor keeps working.
    expect(tools.calls.last, 'flutter pub get');
  });

  test('keeps the migration but fails when the code needs work', () async {
    tools.failing.add('analyze');
    expect(await run(<String>['3.47.5']), 1);
    expect(read('.fvmrc'), contains('3.47.5'));
  });

  test('does not format a project that was not formatted, nor fix with --no-fix', () async {
    tools.failing.add('--set-exit-if-changed');
    expect(await run(<String>['3.47.5', '--no-fix']), 0);
    expect(tools.calls, isNot(contains('fvm dart format lib')));
    expect(tools.calls, isNot(contains('fvm dart fix --apply')));
  });

  test('3.50 moves the code of a vgv project to material_ui', () async {
    final page = File(p.join(dir.path, 'lib', 'page.dart'))
      ..writeAsStringSync("import 'package:flutter/material.dart';\n");
    File(p.join(dir.path, 'lib', 'application', 'injector.dart'))
        .createSync(recursive: true);
    expect(await run(<String>['3.50.4']), 0);
    expect(page.readAsStringSync(), contains('package:material_ui/material_ui.dart'));
    expect(read('pubspec.yaml'), contains('  material_ui: ^'));
  });

  test('3.50 leaves the Material of another project alone', () async {
    final page = File(p.join(dir.path, 'lib', 'page.dart'))
      ..writeAsStringSync("import 'package:flutter/material.dart';\n");
    tools.fixes = '''
lib/page.dart
  deprecated_member_use - 1 fix
  unused_import - 2 fixes

pubspec.yaml
  missing_dependency - 1 fix
''';
    expect(await run(<String>['3.50.4']), 0);
    expect(page.readAsStringSync(), contains('package:flutter/material.dart'));
    expect(read('pubspec.yaml'), isNot(contains('material_ui')));
    // Only the fixes that do not move it.
    expect(tools.calls, contains('fvm dart fix --apply --code=unused_import'));
    expect(tools.calls, isNot(contains('fvm dart fix --apply')));
  });

  test('asks for a commit first, unless --force', () async {
    tools.gitStatus = ' M lib/main.dart\n';
    expect(await run(<String>['3.47.5']), 1);
    expect(read('pubspec.yaml'), _pubspec);
    expect(await run(<String>['3.47.5', '--force']), 0);
  });

  test('changes nothing with --dry-run or without a reason to', () async {
    expect(await run(<String>['3.47.5', '--dry-run']), 0);
    File(p.join(dir.path, '.fvmrc')).writeAsStringSync('{"flutter": "3.44.8"}');
    expect(await run(<String>['3.44.8']), 0);
    expect(read('pubspec.yaml'), _pubspec);
    expect(tools.calls.where((c) => c.startsWith('fvm use')), isEmpty);
  });

  test('without FVM it cannot switch, and says so', () async {
    tools.fvm = false;
    expect(await run(<String>['3.47.5']), 1);
    expect(read('pubspec.yaml'), _pubspec);
  });

  test('rejects bad input', () async {
    expect(await run(<String>['9.9.9']), 1);
    expect(await run(<String>['--nope']), 64);
    File(p.join(dir.path, 'pubspec.yaml')).deleteSync();
    expect(await run(<String>['3.47.5']), 1);
  });
}
