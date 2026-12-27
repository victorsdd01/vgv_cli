import 'dart:io';
import 'dart:isolate';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/paths.dart';
import 'package:vgv_cli/core/utils/screenshot_runner.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('vgv_cli_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('vgv <unknown>', () {
    Future<ProcessResult> vgv(List<String> args) async {
      final lib = await Isolate.resolvePackageUri(Uri.parse('package:vgv_cli/vgv_cli.dart'));
      final root = p.dirname(p.dirname(lib!.toFilePath()));
      return Process.run(
        Platform.resolvedExecutable,
        <String>['--packages=${p.join(root, '.dart_tool', 'package_config.json')}',
          p.join(root, 'bin', 'vgv.dart'), ...args],
        workingDirectory: tmp.path,
      );
    }

    test('fails with a suggestion instead of starting the wizard', () async {
      final typo = await vgv(<String>['genn', 'feature', 'x']);
      expect(typo.exitCode, 64);
      expect(typo.stdout, contains('Did you mean `vgv gen`?'));
    });
  });

  test('expandHome', () {
    expect(expandHome('~/projects', home: '/Users/ana'), '/Users/ana/projects');
    expect(expandHome('~', home: '/Users/ana'), '/Users/ana');
    expect(expandHome('a/~/b', home: '/Users/ana'), 'a/~/b');
    expect(expandHome('~other/x', home: '/Users/ana'), '~other/x');
  });

  test('screenshots --init never overwrites an edited manifest', () async {
    final runner = ScreenshotRunner(logger: Logger(level: Level.quiet));
    final dir = p.join(tmp.path, 'shots');
    expect(await runner.run(<String>['--init', dir]), 0);
    final manifest = File(p.join(dir, 'manifest.json'))..writeAsStringSync('[]');
    expect(await runner.run(<String>['--init', dir]), 1);
    expect(manifest.readAsStringSync(), '[]');
    expect(await runner.run(<String>['--init', dir, '--force']), 0);
    expect(manifest.readAsStringSync(), contains('headline'));
  });
}
