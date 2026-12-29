// ignore_for_file: unnecessary_brace_in_string_interps

import 'dart:io';
import 'dart:isolate';
import 'package:args/args.dart';
import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'core/di/dependency_injection.dart';
import 'core/utils/ansi_colors.dart';
import 'core/utils/add_runner.dart';
import 'core/utils/deps_runner.dart';
import 'core/utils/doctor_runner.dart';
import 'core/utils/flutter_runner.dart';
import 'core/utils/flutter_versions.dart';
import 'core/utils/gen_runner.dart';
import 'core/utils/paths.dart';
import 'core/utils/screenshot_runner.dart';
import 'core/utils/version_checker.dart';
import 'core/utils/flutter_toolchain.dart';
import 'core/utils/vgv_config.dart';
import 'domain/entities/project_config.dart';
import 'presentation/controllers/cli_controller.dart';

/// The selectors hide the cursor while they are open, and Ctrl+C would leave
/// the user's shell without one. This runs in its own isolate because the main one
/// is blocked reading the keyboard, so it could not handle the signal.
void _restoreCursorOnInterrupt(Object? _) {
  ProcessSignal.sigint.watch().listen((_) {
    // They also turn echo and line mode off. A shell only undoes that itself
    // for a process killed by the signal, not for one that exits.
    stdin
      ..lineMode = true
      ..echoMode = true;
    stdout.write('\x1B[?25h\n');
    exit(130); // 128 + SIGINT
  });
}

// Short alias for AnsiColors to keep print statements readable
/// Main CLI class for VGV
class VgvCli {
  static const String _appName = 'vgv';
  static const String _description = 'A Flutter CLI tool for creating projects with interactive prompts.';

  /// Get current version from pubspec.yaml
  static String get _version => VersionChecker.getCurrentVersion();

  late ArgParser _argParser;
  late ArgResults _argResults;
  late CliController _cliController;

  VgvCli() {
    _setupArgParser();
    _setupDependencies();
  }

  void _setupArgParser() {
    _argParser = ArgParser()
      ..addFlag(
        'help',
        abbr: 'h',
        help: 'Show this help message',
        negatable: false,
      )
      ..addFlag(
        'version',
        abbr: 'v',
        help: 'Show version information',
        negatable: false,
      )
      ..addFlag(
        'update',
        abbr: 'u',
        help: 'Update VGV CLI to the latest version',
        negatable: false,
      )
      ..addFlag(
        'quick',
        abbr: 'q',
        help: 'Quick mode: create project with sensible defaults',
        negatable: false,
      )
      ..addOption(
        'name',
        abbr: 'n',
        help: 'Project name (e.g., my_awesome_app)',
      )
      ..addOption(
        'org',
        help: 'Organization identifier (e.g., com.example)',
      )
      ..addOption(
        'output',
        abbr: 'o',
        help: 'Output directory (defaults to current directory)',
      )
      ..addOption(
        'flavors',
        help: 'Comma-separated flavors to generate: dev,staging,prod (default: all)',
      )
      ..addOption(
        'platforms',
        help: 'Comma-separated platforms: android,ios,web,windows,macos,linux '
            '(or mobile, desktop, all)',
      )
      ..addFlag(
        'no-git',
        help: 'Skip git initialization',
        negatable: false,
      )
      ..addFlag(
        'fastlane',
        help: 'Configure Fastlane (Play Store / App Store lanes per flavor)',
      )
      ..addFlag(
        'ci',
        help: 'Add GitHub Actions (CI, plus deploy when used with --fastlane)',
      )
      ..addFlag(
        'dry-run',
        help: 'Show what would be created without creating files',
        negatable: false,
      )
      ..addFlag(
        'fvm',
        help: 'Run Flutter/Dart through FVM (auto-detected when the project '
            'is FVM-pinned; use --no-fvm to force the global SDK)',
      )
      ..addOption(
        'flutter',
        help: 'Flutter version to create the project with and pin it to, '
            'through FVM: 3.47.5, 3.47 or stable',
      );
  }

  void _setupDependencies() {
    DependencyInjection.initialize();
    _cliController = DependencyInjection.instance.cliController;
  }

  Future<void> run(List<String> arguments) async {
    try {
      // Subcommands (positional) are handled before flag parsing.
      if (arguments.isNotEmpty && arguments.first == 'screenshots') {
        final code = await ScreenshotRunner().run(arguments.sublist(1));
        exit(code);
      }
      if (arguments.isNotEmpty && arguments.first == 'gen') {
        final code = await GenRunner().run(arguments.sublist(1));
        exit(code);
      }
      if (arguments.isNotEmpty && arguments.first == 'add') {
        exit(await AddRunner().run(arguments.sublist(1)));
      }
      if (arguments.isNotEmpty && arguments.first == 'deps') {
        exit(await DepsRunner().run(arguments.sublist(1)));
      }
      if (arguments.isNotEmpty && arguments.first == 'flutter') {
        exit(await FlutterRunner().run(arguments.sublist(1)));
      }
      if (arguments.isNotEmpty && arguments.first == 'config') {
        exit(_runConfig(arguments.sublist(1)));
      }
      if ((arguments.isNotEmpty && arguments.first == 'doctor') ||
          arguments.contains('--doctor')) {
        exit(await DoctorRunner().run());
      }

      _argResults = _argParser.parse(arguments);

      if (_argResults['help']) {
        _printUsage();
        return;
      }

      if (_argResults['version']) {
        await _printVersion();
        return;
      }

      if (_argResults['update']) {
        await _updateCLI();
        return;
      }

      if (_argResults.rest.isNotEmpty) {
        exit(_unknownCommand(_argResults.rest.first));
      }

      // Check for updates when running normally
      await _checkForUpdates();

      // Presets (vgv.yaml / ~/.vgvrc) fill in anything not passed as a flag.
      final config = VgvConfig.load();
      for (final warning in config.warnings) {
        print('${AnsiColors.brightYellow}Warning:${AnsiColors.reset} $warning');
      }

      // Resolve the toolchain (global SDK vs FVM) and rebuild the graph with
      // it, so every flutter/dart invocation honors the project's pinned SDK.
      final toolchain = await FlutterToolchain.resolve(
        explicit: _argResults.wasParsed('fvm')
            ? _argResults['fvm'] as bool
            : config.fvm,
      );
      DependencyInjection.initialize(toolchain: toolchain);
      _cliController = DependencyInjection.instance.cliController;

      // Handle quick mode or flags
      final projectName = _argResults['name'] as String?;
      final organization = (_argResults['org'] as String?) ?? config.organization;
      final output = (_argResults['output'] as String?) ?? config.output;
      final outputDir = output == null ? null : expandHome(output);
      var noGit = _argResults['no-git'] as bool;
      if (!_argResults.wasParsed('no-git') && config.git == false) {
        noGit = true;
      }
      final dryRun = _argResults['dry-run'] as bool;
      final quickMode = _argResults['quick'] as bool;
      // Null when neither the flag nor the presets say anything.
      bool? flagOr(String name, bool? preset) =>
          _argResults.wasParsed(name) ? _argResults[name] as bool : preset;
      final fastlane = flagOr('fastlane', config.fastlane);
      final ci = flagOr('ci', config.ci);
      final flavors =
          _parseFlavors(_argResults['flavors'] as String?) ?? config.flavors;
      final platformsArg = _argResults['platforms'] as String?;
      final platforms = platformsArg != null
          ? PlatformSelection.parse(platformsArg.split(','))
          : config.platforms;
      if (config.icon != null && !File(expandHome(config.icon!)).existsSync()) {
        _printError('The icon in your presets does not exist: ${config.icon}');
        exit(1);
      }

      final noFvm =
          _argResults.wasParsed('fvm') && !(_argResults['fvm'] as bool);
      final flutterFlag = _argResults['flutter'] as String?;
      if (noFvm && flutterFlag != null) {
        throw const FormatException('--flutter picks the version through FVM, '
            'so it cannot be used with --no-fvm.');
      }
      final flutterVersion =
          await _flutterVersion(flutterFlag ?? (noFvm ? null : config.flutter));

      if (dryRun) {
        exit(_runDryRun(
          flutterVersion: flutterVersion,
          projectName: projectName,
          organization: organization,
          outputDir: outputDir,
          noGit: noGit,
          flavors: flavors,
          fastlane: fastlane ?? false,
          ci: ci ?? false,
          platforms: platforms,
          presets: config,
        ));
      }

      // Anything without a name needs prompts; fail clearly instead of letting
      // mason_logger throw "No terminal attached" from deep inside a prompt.
      if (projectName == null && !CliController.hasTerminal) {
        _printError('No terminal attached, so the interactive prompts cannot run.');
        print('${AnsiColors.dim}   Pass a name to run non-interactively: '
            '$_appName -q -n my_app${AnsiColors.reset}');
        exit(1);
      }

      if (quickMode || projectName != null) {
        exit(await _runWithFlags(
          projectName: projectName,
          organization: organization,
          outputDir: outputDir,
          noGit: noGit,
          quickMode: quickMode,
          flavors: flavors,
          fastlane: fastlane ?? false,
          ci: ci ?? false,
          platforms: platforms,
          flutterVersion: flutterVersion,
          presets: config,
        ));
      }

      // Run in interactive mode, honoring any flags the user did pass
      // (org / output / no-git / flavors) instead of silently ignoring them.
      exit(await _runInteractiveMode(
        organization: organization,
        outputDir: outputDir,
        noGit: noGit,
        flavors: flavors,
        fastlane: fastlane,
        ci: ci,
        platforms: platforms,
        flutterVersion: flutterVersion,
        presets: config,
      ));
    } on FlutterVersionException catch (e) {
      _printError(e.message);
      if (e.hint != null) {
        print('${AnsiColors.dim}   ${e.hint}${AnsiColors.reset}');
      }
      exit(1);
    } on FormatException catch (e) {
      // Unknown flag / missing option value (ArgParserException).
      _printError(e.message);
      print('${AnsiColors.dim}   Run `$_appName -h` for usage.${AnsiColors.reset}');
      exit(64); // EX_USAGE
    } catch (e) {
      _printError('$e');
      exit(1);
    }
  }

  static const List<String> _commands = <String>[
    'gen', 'add', 'flutter', 'screenshots', 'config', 'deps', 'doctor',
  ];

  /// The release to create a project with, for what `--flutter` or the presets
  /// say. Null when they say nothing, or when it is the global SDK of a machine
  /// without FVM.
  Future<String?> _flutterVersion(String? wanted) async {
    if (wanted == null) return null;
    final versions = FlutterVersions();
    final release = await versions.resolve(wanted);
    if (await versions.hasFvm) return release.version;
    final global = await const FlutterToolchain.global().flutterVersion();
    if (global == release.version) return null;
    throw FlutterVersionException(
      'Flutter ${release.version} needs FVM: '
          '${global == null ? 'there is no global Flutter' : 'your global Flutter is $global'}.',
      'Install it with `dart pub global activate fvm` and try again.',
    );
  }

  /// `vgv <something>` that is no command. Falling through to the interactive
  /// mode would ignore what was typed.
  int _unknownCommand(String command) {
    _printError('Unknown command "$command".');
    final similar = _commands.where((c) =>
        c.startsWith(command) || command.startsWith(c) || _isTypo(command, c));
    final hint = similar.isNotEmpty
        ? 'Did you mean `$_appName ${similar.first}`?'
        : 'To create a project: $_appName -n '
            '${ProjectConfig.isValidProjectName(command) && command != 'create' && command != 'new' ? command : 'my_app'}';
    print('${AnsiColors.dim}   $hint${AnsiColors.reset}');
    print('${AnsiColors.dim}   Commands: ${_commands.join(', ')}. '
        'Run `$_appName -h` for usage.${AnsiColors.reset}');
    return 64; // EX_USAGE
  }

  /// One letter changed, missing, extra, or two swapped.
  static bool _isTypo(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    var start = 0;
    while (start < a.length && start < b.length && a[start] == b[start]) {
      start++;
    }
    var end = 0;
    while (end < a.length - start &&
        end < b.length - start &&
        a[a.length - 1 - end] == b[b.length - 1 - end]) {
      end++;
    }
    final restA = a.substring(start, a.length - end);
    final restB = b.substring(start, b.length - end);
    return restA.length <= 1 && restB.length <= 1 ||
        restA.length == 2 && restA == restB.split('').reversed.join();
  }

  void _printError(String message) {
    print('${AnsiColors.brightRed}${AnsiColors.bold}Error:${AnsiColors.reset} $message');
  }

  Future<void> _checkForUpdates() async {
    try {
      final currentVersion = _version;
      final latestVersion = await VersionChecker.getLatestCLIVersionAny();

      if (latestVersion != null) {
        final isUpdateAvailable = VersionChecker.compareVersions(currentVersion, latestVersion) < 0;

        if (isUpdateAvailable) {
          print('');
          print('${AnsiColors.brightYellow}${AnsiColors.bold}Update Available${AnsiColors.reset}');
          print('${AnsiColors.dim}   Current: $currentVersion${AnsiColors.reset}');
          print('${AnsiColors.dim}   Latest:  $latestVersion${AnsiColors.reset}');
          print('${AnsiColors.dim}   Run: vgv -u to update${AnsiColors.reset}');
          print('');
        }
      }
    } catch (e) {
      // Update check failure is not critical
    }
  }

  /// Parses `--flavors dev,staging,prod` into a canonical, de-duplicated list.
  /// Returns null when the flag is absent (callers then use the default set).
  /// Exits with code 1 on an unknown token.
  List<Flavor>? _parseFlavors(String? arg) {
    if (arg == null || arg.trim().isEmpty) return null;
    final selected = <Flavor>{};
    for (final token in arg.split(',')) {
      if (token.trim().isEmpty) continue;
      final flavor = Flavor.tryParse(token);
      if (flavor == null) {
        print('${AnsiColors.brightRed}${AnsiColors.bold}Error:${AnsiColors.reset} '
            'unknown flavor "${token.trim()}". Valid values: dev, staging, prod.');
        exit(1);
      }
      selected.add(flavor);
    }
    if (selected.isEmpty) return null;
    // Preserve canonical order (dev, staging, production).
    return Flavor.values.where(selected.contains).toList();
  }

  Future<int> _runInteractiveMode({
    String? organization,
    String? outputDir,
    bool noGit = false,
    List<Flavor>? flavors,
    bool? fastlane,
    bool? ci,
    PlatformSelection? platforms,
    String? flutterVersion,
    VgvConfig presets = const VgvConfig(),
  }) async {
    await Isolate.spawn(_restoreCursorOnInterrupt, null);
    return _cliController.runInteractiveMode(
      organization: organization,
      outputDir: outputDir,
      noGit: noGit,
      flavors: flavors,
      fastlane: fastlane,
      ci: ci,
      platforms: platforms,
      flutterVersion: flutterVersion,
      presets: presets,
    );
  }

  /// Previews what `vgv` would create with the same inputs, validating them
  /// the same way. Returns the exit code.
  int _runDryRun({
    String? projectName,
    String? organization,
    String? outputDir,
    bool noGit = false,
    List<Flavor>? flavors,
    bool fastlane = false,
    bool ci = false,
    PlatformSelection? platforms,
    String? flutterVersion,
    VgvConfig presets = const VgvConfig(),
  }) {
    final nameProblem =
        projectName == null ? null : ProjectConfig.projectNameProblem(projectName);
    if (nameProblem != null) {
      _printError('Invalid project name: $projectName. $nameProblem');
      return 1;
    }
    final orgProblem =
        organization == null ? null : ProjectConfig.organizationProblem(organization);
    if (orgProblem != null) {
      _printError('Invalid organization: $organization. $orgProblem');
      return 1;
    }
    if (projectName != null &&
        Directory(p.join(outputDir ?? '.', projectName)).existsSync()) {
      _printError('${p.join(outputDir ?? '.', projectName)} already exists.');
      return 1;
    }

    final selection = platforms ?? PlatformSelection.defaults;
    final org = organization ??
        (projectName != null ? 'com.$projectName' : '<interactive>');
    final selected =
        flavors ?? const [Flavor.dev, Flavor.staging, Flavor.production];

    print('');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}DRY RUN - No files will be created${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Configuration:${AnsiColors.reset}');
    print('${AnsiColors.dim}   Project Name:  ${AnsiColors.reset}${AnsiColors.brightYellow}${projectName ?? "<interactive>"}${AnsiColors.reset}');
    print('${AnsiColors.dim}   Organization:  ${AnsiColors.reset}${AnsiColors.brightYellow}$org${AnsiColors.reset}');
    print('${AnsiColors.dim}   Platforms:     ${AnsiColors.reset}${AnsiColors.brightYellow}${projectName == null && platforms == null ? '<interactive>' : selection}${AnsiColors.reset}');
    if (flutterVersion != null) {
      print('${AnsiColors.dim}   Flutter:       ${AnsiColors.reset}${AnsiColors.brightYellow}$flutterVersion (pinned with FVM)${AnsiColors.reset}');
    }
    print('${AnsiColors.dim}   Output:        ${AnsiColors.reset}${AnsiColors.brightYellow}${outputDir ?? Directory.current.path}${AnsiColors.reset}');
    print('${AnsiColors.dim}   Git:           ${AnsiColors.reset}${AnsiColors.brightYellow}${noGit ? 'skipped (--no-git)' : 'git init'}${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Flavors:${AnsiColors.reset}');
    if (projectName != null) {
      final preview = ProjectConfig(
        projectName: projectName,
        organizationName: org,
        platforms: selection.types,
        mobilePlatform: selection.mobilePlatform,
        stateManagement: StateManagementType.bloc,
        architecture: ArchitectureType.cleanArchitecture,
      );
      final baseId = preview.baseBundleId;
      final appleId = preview.appleBaseBundleId;
      for (final f in selected) {
        final ids = <String>[
          if (selection.names.contains('android') || appleId == baseId) f.bundleId(baseId),
          if (preview.includesIos && appleId != baseId)
            '${AnsiColors.dim}iOS:${AnsiColors.reset} ${f.bundleId(appleId)}',
        ];
        // Without a mobile target a flavor is only an entry point.
        final id = preview.usesNativeFlavors ? '${ids.join('  ')}  ' : '';
        print('${AnsiColors.dim}   - ${f.displayName.padRight(12)}${AnsiColors.reset}'
            '$id${AnsiColors.dim}lib/main_${f.entryPoint}.dart${AnsiColors.reset}');
      }
    } else {
      print('${AnsiColors.dim}   - ${selected.map((f) => f.displayName).join(', ')}${AnsiColors.reset}');
    }
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Would create:${AnsiColors.reset}');
    print('${AnsiColors.dim}   - Flutter project with Clean Architecture${AnsiColors.reset}');
    print('${AnsiColors.dim}   - BLoC state management with Freezed${AnsiColors.reset}');
    print('${AnsiColors.dim}   - GoRouter navigation${AnsiColors.reset}');
    print('${AnsiColors.dim}   - Internationalization (en, es)${AnsiColors.reset}');
    print('${AnsiColors.dim}   - ${selection.types.contains(PlatformType.mobile) ? 'Native flavors + entry' : 'Entry'} points (${selected.map((f) => f.flavorName).join(', ')})${AnsiColors.reset}');
    print('${AnsiColors.dim}   - VS Code launch configurations${AnsiColors.reset}');
    if (fastlane) {
      print('${AnsiColors.dim}   - Fastlane (Gemfile, android/ios lanes per flavor, fastlane-config.md)${AnsiColors.reset}');
    }
    if (ci) {
      print('${AnsiColors.dim}   - GitHub Actions (ci.yml${fastlane ? ' + deploy.yml' : ''}, ci-config.md)${AnsiColors.reset}');
    }
    for (final extra in <String>[
      if (presets.lefthook ?? false) 'lefthook git hooks',
      if (presets.linter ?? false) 'Custom linter rules',
      if (presets.agents != null)
        'AI agent rules (${presets.agents!.map((a) => a.rulesFilePath).join(', ')})',
      if (presets.seedColorHex != null) 'Brand color #${presets.seedColorHex}',
      if (presets.icon != null) 'App icons from ${presets.icon}',
      if (presets.splash ?? false) 'Native splash screen',
      if ((presets.window ?? false) && selection.types.contains(PlatformType.desktop))
        'Desktop window min size + title',
    ]) {
      print('${AnsiColors.dim}   - $extra${AnsiColors.reset}');
    }
    print('${AnsiColors.dim}   - Auth feature (login, register)${AnsiColors.reset}');
    print('${AnsiColors.dim}   - Home feature${AnsiColors.reset}');
    print('${AnsiColors.dim}   - Settings feature (theme, language)${AnsiColors.reset}');
    print('');
    return 0;
  }

  Future<int> _runWithFlags({
    String? projectName,
    String? organization,
    String? outputDir,
    bool noGit = false,
    bool quickMode = false,
    List<Flavor>? flavors,
    bool fastlane = false,
    bool ci = false,
    PlatformSelection? platforms,
    String? flutterVersion,
    VgvConfig presets = const VgvConfig(),
  }) {
    return _cliController.runWithFlags(
      projectName: projectName,
      organization: organization,
      outputDir: outputDir,
      noGit: noGit,
      quickMode: quickMode,
      flavors: flavors,
      fastlane: fastlane,
      ci: ci,
      platforms: platforms,
      flutterVersion: flutterVersion,
      presets: presets,
    );
  }

  Future<void> _updateCLI() async {
    final logger = Logger();

    logger
      ..info('')
      ..info(styleBold.wrap(lightCyan.wrap('  ⬆  VGV UPDATE')))
      ..info('');

    final currentVersion = _version;
    final latestVersion = await VersionChecker.getLatestCLIVersionAny();

    logger.info('  ${styleDim.wrap('Current')}   ${lightYellow.wrap(currentVersion)}');
    if (latestVersion != null) {
      logger.info('  ${styleDim.wrap('Latest ')}   ${lightYellow.wrap(latestVersion)}');
      if (latestVersion == currentVersion) {
        logger
          ..info('')
          ..info(green.wrap('  ✓ You already have the latest version'))
          ..info('');
        return;
      }
    } else {
      logger.warn('Could not check the latest version; updating from main…');
    }
    logger.info('');

    // Real, honest progress: an animated spinner that runs while the async
    // install is in flight and resolves to ✓/✗ based on the actual result.
    final target = latestVersion != null ? 'v$latestVersion' : 'the latest version';
    final progress = logger.progress('Downloading and installing $target');

    try {
      final result = await Process.run(
        'dart',
        <String>[
          'pub',
          'global',
          'activate',
          '--source',
          'git',
          'https://github.com/victorsdd01/vgv_cli.git',
        ],
        runInShell: true,
      );

      if (result.exitCode == 0) {
        progress.complete('Updated to $target');
        logger
          ..info('')
          ..info(styleBold.wrap(lightGreen.wrap('  🎉 VGV CLI updated successfully')))
          ..info(styleDim.wrap('  Verify with `vgv -v`, then run `vgv` to create a project.'))
          ..info('');
      } else {
        progress.fail('Update failed');
        logger
          ..err('  ${result.stderr}')
          ..info(styleDim.wrap('  Retry with: vgv -u'))
          ..info('');
      }
    } catch (e) {
      progress.fail('Update failed');
      logger
        ..err('  $e')
        ..info(styleDim.wrap('  Retry with: vgv -u'))
        ..info('');
    }
  }

  Future<void> _printVersion() async {
    print('');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}╔══════════════════════════════════════════════════════════════╗${AnsiColors.reset}');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}║${AnsiColors.reset}${AnsiColors.brightMagenta}${AnsiColors.bold}                           VGV CLI                            ${AnsiColors.reset}${AnsiColors.brightCyan}${AnsiColors.bold}║${AnsiColors.reset}');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}║${AnsiColors.reset}${AnsiColors.dim}           The Ultimate Flutter Project Generator           ${AnsiColors.reset}${AnsiColors.brightCyan}${AnsiColors.bold}║${AnsiColors.reset}');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}╚══════════════════════════════════════════════════════════════╝${AnsiColors.reset}');
    print('');

    final currentVersion = VersionChecker.getCurrentVersion();
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Version:${AnsiColors.reset}     ${AnsiColors.brightYellow}$currentVersion${AnsiColors.reset}');

    try {
      final latestVersion = await VersionChecker.getLatestCLIVersionAny();

      if (latestVersion != null) {
        final comparison = VersionChecker.compareVersions(currentVersion, latestVersion);
        if (comparison < 0) {
          print('${AnsiColors.brightYellow}${AnsiColors.bold}Latest:${AnsiColors.reset}      ${AnsiColors.brightYellow}$latestVersion${AnsiColors.reset} ${AnsiColors.brightYellow}(update available)${AnsiColors.reset}');
          print('');
          print('${AnsiColors.dim}Run: vgv -u to update${AnsiColors.reset}');
        } else if (comparison == 0) {
          print('${AnsiColors.brightGreen}${AnsiColors.bold}Status:${AnsiColors.reset}      ${AnsiColors.brightGreen}Up to date${AnsiColors.reset}');
        } else {
          print('${AnsiColors.brightYellow}${AnsiColors.bold}Status:${AnsiColors.reset}      ${AnsiColors.brightYellow}Development version${AnsiColors.reset}');
          print('${AnsiColors.dim}Latest stable: $latestVersion${AnsiColors.reset}');
        }
      } else {
        print('${AnsiColors.dim}Status:      Could not check for updates${AnsiColors.reset}');
      }
    } catch (e) {
      // Version check failure is not critical
    }

    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Description:${AnsiColors.reset} ${AnsiColors.dim}$_description${AnsiColors.reset}');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}Repository:${AnsiColors.reset}  ${AnsiColors.dim}https://github.com/victorsdd01/vgv_cli${AnsiColors.reset}');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}Update:${AnsiColors.reset}      ${AnsiColors.dim}vgv -u | vgv --update${AnsiColors.reset}');
    print('');
  }

  /// Handles `vgv config <init|show>`.
  int _runConfig(List<String> args) {
    final sub = args.isNotEmpty ? args.first : 'show';
    switch (sub) {
      case 'init':
        final global = args.contains('--global') || args.contains('-g');
        final force = args.contains('--force') || args.contains('-f');
        final target = global ? VgvConfig.globalPath : VgvConfig.projectPath;
        if (File(target).existsSync() && !force) {
          print('${AnsiColors.brightYellow}Config already exists:${AnsiColors.reset} $target');
          print('${AnsiColors.dim}   Use --force to overwrite.${AnsiColors.reset}');
          return 0;
        }
        VgvConfig.writeTemplate(global: global, force: force);
        print('${AnsiColors.brightGreen}✓ Wrote presets:${AnsiColors.reset} $target');
        print('${AnsiColors.dim}   Edit it, then just run: vgv${AnsiColors.reset}');
        return 0;
      case 'show':
        final c = VgvConfig.load();
        print('');
        print('${AnsiColors.brightGreen}${AnsiColors.bold}Effective presets${AnsiColors.reset} ${AnsiColors.dim}(vgv.yaml over ~/.vgvrc):${AnsiColors.reset}');
        void row(String key, Object? value, [String unset = '(unset)']) =>
            print('  ${'$key:'.padRight(11)}'
                '${value ?? '${AnsiColors.dim}$unset${AnsiColors.reset}'}');
        row('org', c.organization);
        row('output', c.output);
        row('platforms', c.platforms, '(default: ${PlatformSelection.defaults})');
        row('flavors', c.flavors?.map((f) => f.flavorName).join(', '), '(default: all)');
        row('git', c.git, '(default: true)');
        row('fvm', c.fvm, '(auto-detect)');
        for (final (key, value) in <(String, Object?)>[
          ('flutter', c.flutter),
          ('fastlane', c.fastlane),
          ('ci', c.ci),
          ('lefthook', c.lefthook),
          ('linter', c.linter),
          ('splash', c.splash),
          ('window', c.window),
          ('agents', c.agents?.map((a) => a.token).join(', ')),
          ('seed', c.seedColorHex),
          ('icon', c.icon),
          ('bricks', c.bricksUrl == null ? null : '${c.bricksUrl} (${c.bricksRef ?? 'main'})'),
        ]) {
          if (value != null) row(key, value);
        }
        for (final warning in c.warnings) {
          print('${AnsiColors.brightYellow}Warning:${AnsiColors.reset} $warning');
        }
        print('');
        return 0;
      case '--help':
      case '-h':
      case 'help':
        print('${AnsiColors.dim}   Usage: vgv config init [--global] [--force] | vgv config show${AnsiColors.reset}');
        return 0;
      default:
        print('${AnsiColors.brightRed}Unknown:${AnsiColors.reset} config $sub');
        print('${AnsiColors.dim}   Usage: vgv config init [--global] [--force] | vgv config show${AnsiColors.reset}');
        return 1;
    }
  }

  void _printUsage() {
    print('');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}╔══════════════════════════════════════════════════════════════╗${AnsiColors.reset}');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}║${AnsiColors.reset}${AnsiColors.bold}                            VGV CLI                           ${AnsiColors.reset}${AnsiColors.brightCyan}${AnsiColors.bold}║${AnsiColors.reset}');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}╚══════════════════════════════════════════════════════════════╝${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Description:${AnsiColors.reset} ${AnsiColors.dim}$_description${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Usage:${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset}                    ${AnsiColors.dim}Start interactive mode${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}-q${AnsiColors.reset}                 ${AnsiColors.dim}Quick mode with defaults${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}-n${AnsiColors.reset} <name>          ${AnsiColors.dim}Create project with name${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}-n${AnsiColors.reset} <name> ${AnsiColors.brightCyan}--org${AnsiColors.reset} <org> ${AnsiColors.dim}With organization${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Commands:${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}gen feature <name>${AnsiColors.reset}            ${AnsiColors.dim}Scaffold a Clean Architecture feature (+ DI/route wiring)${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}gen bloc|page|usecase${AnsiColors.reset}         ${AnsiColors.dim}Add a bloc, page or use cases to a feature${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}gen model <N> --from x.json${AnsiColors.reset}   ${AnsiColors.dim}Freezed model + entity from sample JSON${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}gen api <N> --from spec.yaml${AnsiColors.reset}  ${AnsiColors.dim}Typed client + models from an OpenAPI spec${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}gen brick [name]${AnsiColors.reset}              ${AnsiColors.dim}Render one of your own Mason bricks${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}add <ci|flavors|fastlane|…>${AnsiColors.reset}   ${AnsiColors.dim}Add CI/CD, flavors, Fastlane, FVM, icons… to an existing project${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}flutter [version]${AnsiColors.reset}             ${AnsiColors.dim}Which Flutter to use, or move the project to another version${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}screenshots web${AnsiColors.reset}               ${AnsiColors.dim}Visual store-screenshot editor in the browser${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}screenshots --init${AnsiColors.reset}            ${AnsiColors.dim}Scaffold a store-screenshots manifest${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}screenshots <manifest>${AnsiColors.reset}        ${AnsiColors.dim}Render framed store screenshots${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}screenshots frames --cloud${AnsiColors.reset}    ${AnsiColors.dim}Download the device-frame library${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}config init|show${AnsiColors.reset}              ${AnsiColors.dim}Presets file (vgv.yaml / ~/.vgvrc)${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}deps${AnsiColors.reset}                          ${AnsiColors.dim}Check the pinned package versions against pub.dev${AnsiColors.reset}');
    print('  ${AnsiColors.brightYellow}$_appName${AnsiColors.reset} ${AnsiColors.brightCyan}doctor${AnsiColors.reset}                        ${AnsiColors.dim}Check your environment (Flutter, Python, …)${AnsiColors.reset}');
    print('${AnsiColors.dim}  Run `$_appName <command> --help` for a command\'s options.${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Flags:${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}-h, --help${AnsiColors.reset}             ${AnsiColors.dim}Show this help message${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}-v, --version${AnsiColors.reset}          ${AnsiColors.dim}Show version information${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}-u, --update${AnsiColors.reset}           ${AnsiColors.dim}Update to latest version${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}-q, --quick${AnsiColors.reset}            ${AnsiColors.dim}Quick mode with defaults (no prompts)${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}-n, --name <name>${AnsiColors.reset}      ${AnsiColors.dim}Project name${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --org <org>${AnsiColors.reset}        ${AnsiColors.dim}Organization (com.example)${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}-o, --output <dir>${AnsiColors.reset}     ${AnsiColors.dim}Output directory${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --flavors <list>${AnsiColors.reset}   ${AnsiColors.dim}Flavors: dev,staging,prod (default all)${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --platforms <list>${AnsiColors.reset} ${AnsiColors.dim}android,ios,web,windows,macos,linux (default android,ios,web)${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --no-git${AnsiColors.reset}           ${AnsiColors.dim}Skip git initialization${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --[no-]fvm${AnsiColors.reset}         ${AnsiColors.dim}Use the SDK pinned by FVM (auto-detected)${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --flutter <version>${AnsiColors.reset} ${AnsiColors.dim}Flutter to create it with: 3.47.5, 3.47, stable (needs FVM)${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --fastlane${AnsiColors.reset}         ${AnsiColors.dim}Configure Fastlane (deploy lanes per flavor)${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --ci${AnsiColors.reset}               ${AnsiColors.dim}Add GitHub Actions (+ deploy with --fastlane)${AnsiColors.reset}');
    print('  ${AnsiColors.brightCyan}    --dry-run${AnsiColors.reset}          ${AnsiColors.dim}Preview without creating${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Examples:${AnsiColors.reset}');
    print('  ${AnsiColors.dim}$_appName${AnsiColors.reset}');
    print('  ${AnsiColors.dim}$_appName -q -n my_app${AnsiColors.reset}');
    print('  ${AnsiColors.dim}$_appName -n my_app --org com.mycompany${AnsiColors.reset}');
    print('  ${AnsiColors.dim}$_appName -n my_app -o ~/projects --no-git${AnsiColors.reset}');
    print('  ${AnsiColors.dim}$_appName -q -n my_app --flavors dev,prod${AnsiColors.reset}');
    print('  ${AnsiColors.dim}$_appName -q -n my_app --platforms ios,macos${AnsiColors.reset}');
    print('  ${AnsiColors.dim}$_appName -q -n my_app --flutter 3.47.5${AnsiColors.reset}');
    print('  ${AnsiColors.dim}$_appName --dry-run -n test_app${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightGreen}${AnsiColors.bold}Features:${AnsiColors.reset}');
    print('  ${AnsiColors.dim}- Clean Architecture with BLoC + Freezed${AnsiColors.reset}');
    print('  ${AnsiColors.dim}- Multi-platform support (iOS, Android, Web, Desktop)${AnsiColors.reset}');
    print('  ${AnsiColors.dim}- Native flavors (dev, staging, prod) with per-flavor bundle IDs${AnsiColors.reset}');
    print('  ${AnsiColors.dim}- Internationalization (en, es)${AnsiColors.reset}');
    print('  ${AnsiColors.dim}- GoRouter navigation${AnsiColors.reset}');
    print('  ${AnsiColors.dim}- VS Code debug configurations${AnsiColors.reset}');
    print('');
    print('${AnsiColors.brightCyan}${AnsiColors.bold}Repository:${AnsiColors.reset} ${AnsiColors.dim}https://github.com/victorsdd01/vgv_cli${AnsiColors.reset}');
    print('');
  }
}
