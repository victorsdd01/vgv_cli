import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/template_contents.dart';
import 'package:vgv_cli/core/utils/agent_rules_generator.dart';
import 'package:vgv_cli/core/utils/analysis_options_generator.dart';
import 'package:vgv_cli/core/utils/lefthook_generator.dart';
import 'package:vgv_cli/domain/entities/project_config.dart';

ProjectConfig _config(String root, {bool lefthook = false}) => ProjectConfig(
      projectName: root,
      organizationName: 'com.acme',
      stateManagement: StateManagementType.bloc,
      architecture: ArchitectureType.cleanArchitecture,
      includeLefthook: lefthook,
      aiAgents: const <AiAgent>[AiAgent.claude],
    );

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('vgv_quality_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('analysis_options.yaml', () {
    // What `flutter create` writes on 3.44 (no analyzer section) and 3.47.
    const flutter344 = 'include: package:flutter_lints/flutter.yaml\n\n'
        'linter:\n  rules:\n';
    const flutter347 = 'include: package:flutter_lints/flutter.yaml\n\n'
        'analyzer:\n  exclude:\n    - build/**\n    - android/**\n\n'
        'linter:\n  rules:\n';

    test('formats at the width the editor uses', () async {
      for (final source in <String>[flutter344, flutter347]) {
        expect(AnalysisOptionsGenerator.tune(source),
            contains('formatter:\n  page_width: 120\n'));
      }
      // Same number as the generated .vscode/settings.json.
      final source = await Isolate.resolvePackageUri(Uri.parse(
          'package:vgv_cli/data/datasources/file_system_datasource.dart'));
      expect(
        File.fromUri(source!).readAsStringSync(),
        contains('"dart.lineLength": ${AnalysisOptionsGenerator.pageWidth}'),
      );
    });

    test('excludes the intl_utils output, keeping the other exclusions', () {
      expect(
        AnalysisOptionsGenerator.tune(flutter347),
        contains('analyzer:\n  exclude:\n    - lib/application/generated/**\n'
            '    - build/**\n    - android/**\n'),
      );
      expect(
        AnalysisOptionsGenerator.tune(flutter344),
        contains('analyzer:\n  exclude:\n    - lib/application/generated/**\n'),
      );
      // An analyzer section without `exclude`.
      expect(
        AnalysisOptionsGenerator.tune('analyzer:\n  errors:\n    todo: ignore\n'),
        startsWith('analyzer:\n  exclude:\n    - lib/application/generated/**\n'
            '  errors:\n    todo: ignore\n'),
      );
    });

    test('is idempotent and respects a width already set', () {
      final once = AnalysisOptionsGenerator.tune(flutter347);
      expect(AnalysisOptionsGenerator.tune(once), once);
      expect(
        AnalysisOptionsGenerator.tune('formatter:\n  page_width: 80\n'),
        isNot(contains('page_width: 120')),
      );
    });
  });

  group('lefthook.yml', () {
    Future<String> generate({String prefix = ''}) async {
      final root = p.join(tmp.path, 'app');
      await const LefthookGenerator()
          .generate(_config(root, lefthook: true), commandPrefix: prefix);
      return File(p.join(root, 'lefthook.yml')).readAsStringSync();
    }

    test('runs the hooks through FVM in a pinned project', () async {
      final yml = await generate(prefix: 'fvm ');
      expect(yml, contains('run: fvm dart format --set-exit-if-changed'));
      expect(yml, contains('run: fvm dart analyze --fatal-infos'));
      expect(yml, contains('run: fvm flutter test'));
    });

    test('uses the global SDK otherwise', () async {
      expect(await generate(), isNot(contains('fvm')));
    });
  });

  group('templates', () {
    final templates = TemplateContents.templates;

    test('pass the lints the pre-commit hook treats as fatal', () {
      final all = templates.values.join('\n');
      // constant_identifier_names
      expect(all, isNot(contains('conection_refused')));
      expect(all, contains('// ignore: constant_identifier_names\nenum RequestType'));
      // avoid_types_as_parameter_names: flutter_bloc exports a `Bloc` type.
      expect(all, isNot(contains('Bloc extends BlocBase<dynamic>?')));
      // prefer_initializing_formals: `: _x = x` in an initializer list.
      expect(RegExp(r'[:,]\s*_(\w+) = \1\b').hasMatch(all), isFalse);
    });

    test('the HTTP client uses the base URL of the flavor', () {
      expect(templates['application/injector.dart'],
          contains('HttpClient(AppConfiguration.baseUrl)'));
    });

    test('uncaught async errors are reported, not swallowed', () {
      final main = templates['main.dart']!;
      expect(main, isNot(contains('StackTrace stack) => true')));
      expect(main, contains('FlutterError.reportError('));
    });
  });

  test('the agent rules name classes that exist in the project', () async {
    final root = p.join(tmp.path, 'app');
    await const AgentRulesGenerator().generate(_config(root));
    final rules = File(p.join(root, 'CLAUDE.md')).readAsStringSync();
    expect(rules, isNot(contains('TStatefull`')));
    expect(rules, contains('extends TStateless<ProfileBloc>'));
    expect(TemplateContents.templates['core/states/tstatefull.dart'],
        contains('abstract class TStateful<'));
  });
}
