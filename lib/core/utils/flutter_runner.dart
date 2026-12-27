import 'dart:io';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;

import '../templates/dependency_versions.dart';
import 'flutter_toolchain.dart';
import 'flutter_versions.dart';
import 'fvm_generator.dart';
import 'material_ui.dart';
import 'sdk_migration.dart';
import 'version_checker.dart';
import 'web_database_assets.dart';

/// `vgv flutter` — which Flutter to use, and moving a project to another one.
///
/// A migration switches the SDK (pinned with FVM, so other projects keep
/// theirs), adapts the dependency versions that depend on it, regenerates the
/// code and reports what is left for the user. If the dependencies do not
/// resolve with the new SDK, the project is left as it was.
class FlutterRunner {
  FlutterRunner({
    Logger? logger,
    FlutterVersions? versions,
    bool? interactive,
    Future<ProcessResult> Function(String executable, List<String> args)? runProcess,
    Future<bool> Function(FlutterToolchain toolchain)? webAssets,
  })  : _logger = logger ?? Logger(),
        _versions = versions ?? FlutterVersions(),
        _interactive = interactive ?? (stdin.hasTerminal && stdout.hasTerminal),
        _run = runProcess ??
            ((executable, args) =>
                Process.run(executable, args, runInShell: true)),
        _webAssets =
            webAssets ?? ((toolchain) => WebDatabaseAssets(toolchain).install('.'));

  final Logger _logger;
  final FlutterVersions _versions;
  final bool _interactive;
  final Future<ProcessResult> Function(String, List<String>) _run;
  final Future<bool> Function(FlutterToolchain) _webAssets;

  Future<int> run(List<String> args) async {
    if (args.contains('-h') || args.contains('--help')) {
      _usage();
      return 0;
    }
    const known = <String>{'--dry-run', '--force', '-f', '--yes', '-y', '--no-fix'};
    final unknown =
        args.where((a) => a.startsWith('-') && !known.contains(a)).toList();
    final positional = args.where((a) => !a.startsWith('-')).toList();
    if (unknown.isNotEmpty || positional.length > 1) {
      _logger.err('Unexpected argument: '
          '${unknown.isNotEmpty ? unknown.first : positional[1]}');
      _usage();
      return 64;
    }
    if (positional.isEmpty) return _status();
    try {
      return await _migrate(
        positional.first,
        dryRun: args.contains('--dry-run'),
        force: args.contains('--force') || args.contains('-f'),
        yes: args.contains('--yes') || args.contains('-y'),
        fix: !args.contains('--no-fix'),
      );
    } on FlutterVersionException catch (e) {
      _logger.err(e.message);
      if (e.hint != null) _logger.info(styleDim.wrap('  ${e.hint}'));
      return 1;
    }
  }

  // ---- status -----------------------------------------------------------

  Future<int> _status() async {
    final progress = _logger.progress('Checking Flutter versions');
    final inProject = _isFlutterProject();
    final current = await _current();
    final releases = await _versions.stable();
    final installed = await _versions.installed();
    final recommended = await _versions.recommended();
    progress.cancel();

    void row(String label, String value) =>
        _logger.info('  ${styleDim.wrap(label.padRight(14))} $value');
    _logger
      ..info('')
      ..info(styleBold.wrap(lightCyan.wrap('  Flutter'))!)
      ..info('');
    final pinned = FlutterToolchain.pinnedVersion('.');
    row(
      inProject ? 'This project' : 'In use',
      current == null
          ? 'Flutter was not found'
          : '$current${pinned == null ? ' (global)' : ' (pinned with FVM)'}',
    );
    if (releases.isEmpty) {
      row('Latest', 'could not be checked (no connection?)');
    } else {
      final latest = releases.first;
      row('Latest', '$latest${latest.date == null ? '' : ' (${latest.date})'}');
    }
    if (recommended != null) {
      row('Recommended', '$recommended ${styleDim.wrap('newest of the line vgv is verified with')}');
    }
    if (installed.isNotEmpty) {
      row('Installed', installed.map((r) => r.version).join(', '));
    }
    _logger.info('');

    if (recommended != null && current != null) {
      final behind = VersionChecker.compareVersions(
              current.version, recommended.version) <
          0;
      if (!behind) {
        _logger.info(FlutterVersions.isVerified(current.version)
            ? green.wrap('  ✓ You are on the recommended version.')
            : '  ${yellow.wrap('•')} Flutter ${current.version} is newer than what vgv is verified '
                'with (${kVerifiedFlutterLines.first}).');
      } else if (inProject) {
        _logger.info('  Move this project: '
            '${lightCyan.wrap('vgv flutter ${recommended.version}')}');
      } else {
        _logger.info('  Create a project with it: '
            '${lightCyan.wrap('vgv -n my_app --flutter ${recommended.version}')}');
      }
      _logger.info('');
    }
    return 0;
  }

  // ---- migration --------------------------------------------------------

  Future<int> _migrate(
    String wanted, {
    required bool dryRun,
    required bool force,
    required bool yes,
    required bool fix,
  }) async {
    if (!_isFlutterProject()) {
      _logger
        ..err('Run this from the root of a Flutter project (no pubspec.yaml with Flutter here).')
        ..info(styleDim.wrap('  For a new project: vgv -n my_app --flutter $wanted'));
      return 1;
    }
    final target = await _versions.resolve(wanted);
    final current = await _current();
    if (current == null) {
      _logger.err('Could not tell which Flutter this project uses. Is Flutter installed?');
      return 1;
    }
    final pinned = FlutterToolchain.pinnedVersion('.');
    final hasFvm = await _versions.hasFvm;
    if (current.version == target.version && (pinned == target.version || !hasFvm)) {
      _logger.info(green.wrap('  ✓ This project already uses Flutter ${target.version}.')!);
      return 0;
    }
    // Without FVM there is one SDK, and changing it affects every project.
    if (!hasFvm) {
      _logger
        ..err('The global Flutter is ${current.version}, and using another one '
            'per project needs FVM.')
        ..info(styleDim.wrap('  Install it: dart pub global activate fvm'));
      return 1;
    }

    final pubspec = File('pubspec.yaml');
    final vgvProject =
        File(p.join('lib', 'application', 'injector.dart')).existsSync();
    final toDart = target.dart ?? current.dart;
    final plan = toDart == null || current.dart == null
        ? SdkMigration(pubspec.readAsStringSync(), const <String>[])
        : SdkMigration.plan(
            pubspec.readAsStringSync(),
            fromDart: current.dart!,
            toDart: toDart,
            toFlutter: target.version,
            vgvProject: vgvProject,
            usesCupertino: MaterialUi.usesCupertino('.'),
          );
    final workflows = _pinnedWorkflows(current.version);
    final installed = await _versions.isInstalled(target.version);

    _logger
      ..info('')
      ..info(styleBold.wrap(lightCyan.wrap(current.version == target.version
          ? '  Pin Flutter ${target.version} to this project'
          : '  Flutter ${current.version} → ${target.version}'))!)
      ..info('');
    if (current.dart != null && toDart != null && current.dart != toDart) {
      _logger.info('    Dart ${current.dart} → $toDart');
    }
    for (final change in plan.changes) {
      _logger.info('    $change');
    }
    for (final file in workflows) {
      _logger.info('    ${p.relative(file.path)}: flutter-version ${target.version}');
    }
    _logger.info('');
    if (!installed) {
      _logger.info('  ${styleDim.wrap('It is not installed yet: FVM will download it (a few GB).')}');
    }
    if (!FlutterVersions.isVerified(target.version)) {
      _logger.warn('vgv\'s dependency versions are verified up to Flutter '
          '${kVerifiedFlutterLines.first}. Check the app well after moving.');
    }

    final git = await _run('git', <String>['status', '--porcelain', '--', '.']);
    final hasGit = git.exitCode == 0;
    final dirty = hasGit && '${git.stdout}'.trim().isNotEmpty;
    if (dryRun) {
      _logger.info(styleDim.wrap('  Dry run: nothing was changed.')!);
      return 0;
    }
    if ((dirty || !hasGit) && !force) {
      _logger
        ..err(dirty
            ? 'You have uncommitted changes.'
            : 'This project is not in a git repository.')
        ..info(styleDim.wrap('  Commit first, so you can review the migration and undo it. '
            'Or pass --force.'));
      return 1;
    }
    if (_interactive &&
        !yes &&
        !_logger.confirm('${lightCyan.wrap('?')} Move this project to Flutter ${target.version}?',
            defaultValue: true)) {
      _logger.info('  Nothing was changed.');
      return 0;
    }

    if (!installed && !await _versions.install(target.version)) {
      _logger.err('FVM could not install Flutter ${target.version}. Nothing was changed.');
      return 1;
    }

    // Decided with the SDK that formatted it: styles change between versions.
    final before = FlutterToolchain(useFvm: FlutterToolchain.hasFvmMarker('.'));
    final formatted = await _isFormatted(before);

    final backup = _Backup.take();
    final pin = _logger.progress('Pinning Flutter ${target.version}');
    final used = await _run(
        'fvm', <String>['use', target.version, '--force', '--skip-pub-get']);
    if (used.exitCode != 0) {
      pin.fail('FVM could not switch to Flutter ${target.version}');
      await _restore(backup, pinned);
      return 1;
    }
    final name = p.basename(Directory.current.path);
    await _inParent(() async {
      await const FvmGenerator().pinSdk(name, version: target.version);
      const FvmGenerator().configureEditor(name);
    });
    pin.complete('Pinned to Flutter ${target.version}');

    pubspec.writeAsStringSync(plan.pubspec);
    // Both belong to the old SDK; build_runner's cache breaks across versions.
    for (final dir in <String>['build', '.dart_tool']) {
      if (Directory(dir).existsSync()) Directory(dir).deleteSync(recursive: true);
    }

    const toolchain = FlutterToolchain(useFvm: true);
    final get = _logger.progress('Resolving dependencies');
    final resolved =
        await _run(toolchain.executable, toolchain.flutter(<String>['pub', 'get']));
    if (resolved.exitCode != 0) {
      get.fail('The dependencies do not resolve with Flutter ${target.version}');
      _printTail(resolved);
      await _restore(backup, pinned);
      // Brings back the .dart_tool the editor and the old SDK work with.
      await _run(before.executable, before.flutter(<String>['pub', 'get']));
      _logger.info(styleDim.wrap(
          '  Update the packages it names in pubspec.yaml, commit, and try again.'));
      return 1;
    }
    get.complete('Dependencies resolved');

    for (final file in workflows) {
      file.writeAsStringSync(
          _setWorkflowVersion(file.readAsStringSync(), current.version, target.version));
    }

    final materialUi = plan.materialUi;
    if (materialUi != null) {
      final files = const MaterialUi().rewrite('.', toPackage: materialUi);
      _logger.info('${green.wrap('✓')} ${materialUi ? 'Moved to material_ui' : 'Back to Flutter\'s own Material'} '
          '${styleDim.wrap('($files files)')}');
    }

    final problems = <String>[];
    Future<void> step(String label, List<String> dart, String manual) async {
      final progress = _logger.progress(label);
      final result = await _run(toolchain.dartExecutable, toolchain.dart(dart));
      if (result.exitCode == 0) {
        progress.complete(label);
      } else {
        progress.fail('$label failed');
        _printTail(result);
        problems.add('$label: ${toolchain.hintPrefix}$manual');
      }
    }

    bool uses(String package) =>
        RegExp('^  $package:', multiLine: true).hasMatch(plan.pubspec);
    if (uses('intl_utils')) {
      await step('Generating translations', <String>['run', 'intl_utils:generate'],
          'dart run intl_utils:generate');
    }
    if (uses('build_runner')) {
      await step('Generating code', <String>['run', 'build_runner', 'build'],
          'dart run build_runner build');
    }
    if (File(WebDatabaseAssets.workerSourcePath).existsSync() &&
        Directory('web').existsSync()) {
      final progress = _logger.progress('Updating the web database');
      if (await _webAssets(toolchain)) {
        progress.complete('Web database updated');
      } else {
        progress.fail('The web database could not be updated');
        problems.add(WebDatabaseAssets.manualStep);
      }
    }
    // `dart fix` would move the code of any project to material_ui, but not the
    // packages it draws with. It builds and then fails when a screen opens, so
    // in a project vgv does not know that is up to its owner.
    final keepsMaterial = !vgvProject &&
        !MaterialUi.usedIn(plan.pubspec) &&
        toDart != null &&
        _deprecatesMaterial(toDart);
    if (fix && !keepsMaterial) {
      await step('Applying dart fix', <String>['fix', '--apply'], 'dart fix --apply');
    } else if (fix) {
      final dryRun = await _run(toolchain.dartExecutable,
          toolchain.dart(<String>['fix', '--dry-run']));
      final codes = RegExp(r'^\s+([a-z0-9_]+) - \d+ fix(?:es)?', multiLine: true)
          .allMatches('${dryRun.stdout}')
          .map((m) => m[1]!)
          .toSet()
        ..removeAll(<String>{'deprecated_member_use', 'missing_dependency'});
      if (codes.isNotEmpty) {
        await step(
            'Applying dart fix',
            <String>['fix', '--apply', for (final code in codes) '--code=$code'],
            'dart fix --apply --code=${codes.join(' --code=')}');
      }
    }
    if (formatted) {
      await _run(toolchain.dartExecutable,
          toolchain.dart(<String>['format', ..._codeDirs()]));
    }

    final analysis = _logger.progress('Analyzing');
    final analyzed = await _run(toolchain.executable,
        toolchain.flutter(<String>['analyze', '--no-fatal-infos', '--no-fatal-warnings']));
    final errors = '${analyzed.stdout}\n${analyzed.stderr}'
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.startsWith('error '))
        .toList();
    if (analyzed.exitCode == 0) {
      analysis.complete('No errors');
    } else {
      analysis.fail(errors.isEmpty ? 'The analyzer failed' : '${errors.length} error(s)');
      if (errors.isEmpty) _printTail(analyzed);
      for (final error in errors.take(10)) {
        _logger.info('    $error');
      }
      problems.add('Fix the errors above, then: ${toolchain.hintPrefix}flutter analyze');
    }

    _logger.info('');
    if (problems.isEmpty) {
      _logger.info(green.wrap('  ✓ This project now uses Flutter ${target.version}.')!);
    } else {
      _logger.warn('The project was moved to Flutter ${target.version}, but it needs your attention:');
      for (final problem in problems) {
        _logger.info('    - $problem');
      }
    }
    if (keepsMaterial) {
      _logger
        ..info('')
        ..info('  Flutter ${target.version} deprecates package:flutter/material.dart in favor of')
        ..info('  the material_ui package. Your project keeps working as it is. To move it,')
        ..info('  first check that the UI packages you use support material_ui, then run')
        ..info('  ${lightCyan.wrap('${toolchain.hintPrefix}dart fix --apply')}');
    }
    _logger
      ..info('')
      ..info(styleDim.wrap('  Review it with `git diff`, then build every platform you ship: '
          'Flutter updates the native projects on the first build.'));
    if (hasGit && !dirty) {
      final sdk = pinned == null
          ? 'rm -rf .fvmrc .fvm${backup.had('.vscode/settings.json') ? '' : ' .vscode/settings.json'}'
          : 'fvm use ${current.version} --force';
      _logger.info(styleDim.wrap('  To undo it: git restore . && $sdk'));
    }
    _logger.info('');
    return problems.isEmpty ? 0 : 1;
  }

  // ---- helpers ----------------------------------------------------------

  static bool _isFlutterProject() {
    final pubspec = File('pubspec.yaml');
    return pubspec.existsSync() &&
        RegExp(r'^\s+sdk:\s*flutter\s*$', multiLine: true)
            .hasMatch(pubspec.readAsStringSync());
  }

  /// The Flutter this directory runs with today.
  Future<FlutterRelease?> _current() async {
    final fvm = await _versions.hasFvm && FlutterToolchain.hasFvmMarker('.');
    final toolchain = FlutterToolchain(useFvm: fvm);
    try {
      final result = await _run(
          toolchain.executable, toolchain.flutter(<String>['--version', '--machine']));
      String? field(String name) => RegExp('"$name"\\s*:\\s*"([^" ]+)')
          .firstMatch('${result.stdout}')
          ?.group(1);
      final version = field('frameworkVersion');
      return version == null
          ? null
          : FlutterRelease(version, dart: field('dartSdkVersion'));
    } catch (_) {
      return null;
    }
  }

  static bool _deprecatesMaterial(String dart) {
    final parts = dart.split('.').map(int.tryParse).toList();
    return prefersMaterialUi(parts.first ?? 0, parts.length > 1 ? parts[1] ?? 0 : 0);
  }

  static List<String> _codeDirs() => <String>['lib', 'test', 'tool']
      .where((dir) => Directory(dir).existsSync())
      .toList();

  Future<bool> _isFormatted(FlutterToolchain toolchain) async {
    final dirs = _codeDirs();
    if (dirs.isEmpty) return false;
    final result = await _run(
        toolchain.dartExecutable,
        toolchain.dart(<String>[
          'format', '--output=none', '--set-exit-if-changed', ...dirs,
        ]));
    return result.exitCode == 0;
  }

  static final RegExp _workflowVersion =
      RegExp(r'''(flutter-version:[ \t]*)(["']?)([0-9][0-9.]*)\2''');

  /// The GitHub Actions files that install [version] by number.
  static List<File> _pinnedWorkflows(String version) {
    final root = Directory('.github');
    if (!root.existsSync()) return const <File>[];
    return root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'))
        .where((f) => _workflowVersion
            .allMatches(f.readAsStringSync())
            .any((m) => m[3] == version))
        .toList();
  }

  static String _setWorkflowVersion(String content, String from, String to) =>
      content.replaceAllMapped(_workflowVersion,
          (m) => m[3] == from ? '${m[1]}${m[2]}$to${m[2]}' : m[0]!);

  /// The generators take the project's folder name, relative to its parent.
  static Future<void> _inParent(Future<void> Function() body) async {
    final project = Directory.current;
    Directory.current = project.parent;
    try {
      await body();
    } finally {
      Directory.current = project;
    }
  }

  Future<void> _restore(_Backup backup, String? pinned) async {
    backup.restore();
    if (pinned != null) {
      // Points .fvm/flutter_sdk back at the SDK the project had.
      await _run('fvm', <String>['use', pinned, '--force', '--skip-pub-get']);
      backup.restore();
    }
    _logger.info(styleDim.wrap('  The project was left as it was.'));
  }

  void _printTail(ProcessResult result) {
    final lines = '${result.stderr}\n${result.stdout}'
        .split('\n')
        .map((line) => line.trimRight())
        .where((line) => line.trim().isNotEmpty)
        .toList();
    for (final line in lines.length > 12 ? lines.sublist(lines.length - 12) : lines) {
      _logger.info('    ${styleDim.wrap(line)}');
    }
  }

  void _usage() {
    String cmd(String text) => lightCyan.wrap(text)!;
    String dim(String text) => styleDim.wrap(text)!;
    _logger
      ..info('')
      ..info('  ${cmd('vgv flutter')}             ${dim('the version in use, the latest and the recommended one')}')
      ..info('  ${cmd('vgv flutter <version>')}   ${dim('move this project to it: 3.47.5, 3.47 or stable')}')
      ..info('')
      ..info(dim('  --dry-run   show what would change'))
      ..info(dim('  --yes       do not ask for confirmation'))
      ..info(dim('  --force     even with uncommitted changes'))
      ..info(dim('  --no-fix    do not run `dart fix --apply`'))
      ..info('')
      ..info(dim('  For a new project: vgv -n my_app --flutter <version>'))
      ..info('');
  }
}

/// The files a migration touches before knowing whether it can work.
class _Backup {
  _Backup._(this._files, this._hadFvmDir);

  factory _Backup.take() => _Backup._(
        <String, String?>{
          for (final path in _paths)
            path: File(path).existsSync() ? File(path).readAsStringSync() : null,
        },
        Directory('.fvm').existsSync(),
      );

  static const List<String> _paths = <String>[
    'pubspec.yaml', 'pubspec.lock', '.fvmrc', '.gitignore',
    '.vscode/settings.json',
  ];

  final Map<String, String?> _files;
  final bool _hadFvmDir;

  bool had(String path) => _files[path] != null;

  void restore() {
    _files.forEach((path, content) {
      final file = File(path);
      if (content != null) {
        file
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(content);
      } else if (file.existsSync()) {
        file.deleteSync();
      }
    });
    if (!_hadFvmDir && Directory('.fvm').existsSync()) {
      Directory('.fvm').deleteSync(recursive: true);
    }
  }
}
