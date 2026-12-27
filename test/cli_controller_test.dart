import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/flutter_versions.dart';
import 'package:vgv_cli/core/utils/vgv_config.dart';
import 'package:vgv_cli/domain/entities/project_config.dart';
import 'package:vgv_cli/domain/repositories/project_repository.dart';
import 'package:vgv_cli/presentation/controllers/cli_controller.dart';

class _FakeRepository implements ProjectRepository {
  _FakeRepository({this.flutterInstalled = true, this.fail = false});

  final bool flutterInstalled;
  final bool fail;
  ProjectConfig? created;

  @override
  Future<List<String>> createProject(ProjectConfig config) async {
    if (fail) throw StateError('boom');
    created = config;
    return const <String>[];
  }

  @override
  Future<bool> isFlutterInstalled() async => flutterInstalled;

  @override
  Future<void> addStateManagement(String p, StateManagementType s) async {}

  @override
  Future<void> addGoRouter(String p) async {}

  @override
  Future<void> addCleanArchitecture(String p) async {}
}

class _InstalledVersions extends FlutterVersions {
  @override
  Future<bool> isInstalled(String version) async => true;
}

void main() {
  CliController controller(ProjectRepository repo) =>
      CliController(repo, logger: Logger(level: Level.quiet));

  group('runWithFlags exit codes', () {
    test('invalid project name → 1, nothing created', () async {
      final repo = _FakeRepository();
      final code = await controller(
        repo,
      ).runWithFlags(projectName: 'Bad-Name', quickMode: true);
      expect(code, 1);
      expect(repo.created, isNull);
    });

    test('invalid organization → 1, nothing created', () async {
      final repo = _FakeRepository();
      final code = await controller(repo).runWithFlags(
        projectName: 'ok_app',
        organization: 'com..x',
        quickMode: true,
      );
      expect(code, 1);
      expect(repo.created, isNull);
    });

    test('valid flags → 0 and the config reaches the repository', () async {
      final repo = _FakeRepository();
      final code = await controller(repo).runWithFlags(
        projectName: 'ok_app',
        organization: 'com.acme',
        quickMode: true,
        flavors: const [Flavor.dev, Flavor.production],
      );
      expect(code, 0);
      expect(repo.created?.baseBundleId, 'com.acme.ok_app');
      expect(repo.created?.flavors, [Flavor.dev, Flavor.production]);
    });

    test('-n without a terminal proceeds instead of prompting', () async {
      final repo = _FakeRepository();
      final code = await controller(repo).runWithFlags(projectName: 'ok_app');
      expect(code, 0);
      expect(repo.created, isNotNull);
    }, skip: CliController.hasTerminal ? 'needs a non-TTY run' : false);

    test('--flutter creates the project with that version', () async {
      final current = _FakeRepository();
      final other = _FakeRepository();
      final asked = <String>[];
      final code = await CliController(
        current,
        logger: Logger(level: Level.quiet),
        versions: _InstalledVersions(),
        repositoryFor: (version) {
          asked.add(version);
          return other;
        },
      ).runWithFlags(
          projectName: 'ok_app', quickMode: true, flutterVersion: '3.44.8');
      expect(code, 0);
      expect(asked, <String>['3.44.8']);
      expect(current.created, isNull);
      expect(other.created?.flutterVersion, '3.44.8');
    });

    test('--fastlane reaches the config; off by default', () async {
      final withFlag = _FakeRepository();
      await controller(withFlag)
          .runWithFlags(projectName: 'ok_app', quickMode: true, fastlane: true);
      expect(withFlag.created?.includeFastlane, isTrue);

      final without = _FakeRepository();
      await controller(without)
          .runWithFlags(projectName: 'ok_app', quickMode: true);
      expect(without.created?.includeFastlane, isFalse);
    });

    test('--ci reaches the config; off by default', () async {
      final withFlag = _FakeRepository();
      await controller(withFlag)
          .runWithFlags(projectName: 'ok_app', quickMode: true, ci: true);
      expect(withFlag.created?.includeCi, isTrue);

      final without = _FakeRepository();
      await controller(without)
          .runWithFlags(projectName: 'ok_app', quickMode: true);
      expect(without.created?.includeCi, isFalse);
    });

    test('platforms and presets reach the config', () async {
      final repo = _FakeRepository();
      await controller(repo).runWithFlags(
        projectName: 'ok_app',
        quickMode: true,
        fastlane: true,
        platforms: PlatformSelection.parse(<String>['web', 'macos']),
        presets: VgvConfig.fromYamlString(
            'lefthook: true\nlinter: true\nwindow: true\nsplash: true\n'
            'agents: [cursor]\nseed: 4B60AA\nicon: icon.png\n'),
      );
      final config = repo.created!;
      expect(config.flutterPlatforms, <String>{'web', 'macos'});
      expect(config.includeFastlane, isFalse); // nothing to deploy to a store
      expect(config.includeLefthook, isTrue);
      expect(config.includeLinterRules, isTrue);
      expect(config.desktopWindow, isTrue);
      expect(config.includeSplash, isTrue);
      expect(config.aiAgents, <AiAgent>[AiAgent.cursor]);
      expect(config.seedColorHex, '4B60AA');
      // Resolved now: creating the project changes the working directory.
      expect(p.isAbsolute(config.iconMasterPath!), isTrue);
    });

    test('without them, the defaults are Android, iOS and web', () async {
      final repo = _FakeRepository();
      await controller(repo).runWithFlags(projectName: 'ok_app', quickMode: true);
      expect(repo.created!.flutterPlatforms, <String>{'android', 'ios', 'web'});
      expect(repo.created!.desktopWindow, isFalse);
    });

    test('Flutter missing → 1', () async {
      final code = await controller(
        _FakeRepository(flutterInstalled: false),
      ).runWithFlags(projectName: 'ok_app', quickMode: true);
      expect(code, 1);
    });

    test('generation failure → 1', () async {
      final code = await controller(
        _FakeRepository(fail: true),
      ).runWithFlags(projectName: 'ok_app', quickMode: true);
      expect(code, 1);
    });
  });
}
