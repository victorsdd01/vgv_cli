import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/screenshot_editor_html.dart';
import 'package:vgv_cli/core/templates/screenshot_script.dart';
import 'package:vgv_cli/core/utils/paths.dart';
import 'package:vgv_cli/core/utils/screenshot_runner.dart';

Future<String> packageRoot() async {
  final lib = await Isolate.resolvePackageUri(Uri.parse('package:vgv_cli/vgv_cli.dart'));
  return p.dirname(p.dirname(lib!.toFilePath()));
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('vgv_cli_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('vgv <unknown>', () {
    Future<ProcessResult> vgv(List<String> args) async {
      final root = await packageRoot();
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

  test('screenshots lists the images a manifest is missing', () {
    final manifest = File(p.join(tmp.path, 'manifest.json'))
      ..writeAsStringSync('[{"src": "raw/a.png"}, {"src": "raw/b.png", "src2": "raw/a.png"}]');
    File(p.join(tmp.path, 'raw', 'b.png')).createSync(recursive: true);
    expect(ScreenshotRunner.missingImages(manifest), <String>['raw/a.png']);
    manifest.writeAsStringSync('{"src": "x"}');
    expect(() => ScreenshotRunner.missingImages(manifest), throwsFormatException);
  });

  test('the embedded screenshot assets match their sources in tool/', () async {
    final tool = p.join(await packageRoot(), 'tool');
    String source(String name) => File(p.join(tool, name)).readAsStringSync();
    final script = utf8.decode(base64.decode(frameScreenshotsPyBase64));
    expect(script, source('frame_screenshots.py'),
        reason: 'run: dart run tool/generate_screenshot_script.dart');
    expect(utf8.decode(base64.decode(screenshotEditorHtmlBase64)),
        source('screenshot_editor.html'),
        reason: 'run: dart run tool/generate_editor_html.dart');
    // Every device is drawn with its own proportions (an iPad was a phone).
    expect(script, contains('spec["aspect"]'));
  });
}
