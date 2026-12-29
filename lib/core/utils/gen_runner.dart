import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:mason_logger/mason_logger.dart';
import 'package:yaml/yaml.dart';

import 'api_generator.dart';
import 'brick_runner.dart';
import 'dart_names.dart';
import 'feature_generator.dart';
import 'flutter_toolchain.dart';
import 'material_ui.dart';
import 'model_generator.dart';
import 'recase.dart';

/// Routes `vgv gen <subcommand>` — scaffolds code into an existing project.
class GenRunner {
  GenRunner({
    Logger? logger,
    bool? interactive,
    Future<ProcessResult> Function(String executable, List<String> args)? runProcess,
  })  : _logger = logger ?? Logger(),
        // Both ends: mason_logger throws when stdout is piped or captured, and
        // `/dev/null` on stdin still counts as a terminal.
        _interactive = interactive ?? (stdin.hasTerminal && stdout.hasTerminal),
        _runProcess = runProcess ?? _defaultRunProcess;

  final Logger _logger;
  final bool _interactive;

  /// Runs `dart …` in the project. Injectable so tests don't spawn toolchains.
  final Future<ProcessResult> Function(String executable, List<String> args) _runProcess;

  static Future<ProcessResult> _defaultRunProcess(String executable, List<String> args) =>
      Process.run(executable, args, runInShell: true);

  /// `gen feature wish list` would otherwise generate `wish` and drop the rest.
  bool _onlyOneName(ArgResults res) {
    if (res.rest.length <= 1) return true;
    _logger
      ..err('Unexpected argument "${res.rest[1]}".')
      ..info(styleDim.wrap('  For a name with several words use '
          '${ReCase(res.rest.join(' ')).snakeCase}.'));
    return false;
  }

  /// Whether [name] can become class and file names; explains why when not.
  bool _isUsable(String name, String what) {
    if (isUsableName(name)) return true;
    _logger.err('Invalid $what name "$name": it must start with a letter (a-z).');
    return false;
  }

  /// Writes [files]; when some already exist and [force] is off, lists them and
  /// writes nothing. Returns whether they were written.
  bool _write(Map<String, String> files, {required bool force}) {
    final existing = files.keys.where((p) => File(p).existsSync()).toList();
    if (existing.isNotEmpty && !force) {
      _logger.err('These files already exist (use --force to overwrite):');
      for (final e in existing) {
        _logger.err('  $e');
      }
      return false;
    }
    final materialUi = MaterialUi.usedBy('.');
    for (final entry in files.entries) {
      (File(entry.key)..parent.createSync(recursive: true)).writeAsStringSync(
          materialUi ? MaterialUi.toPackageSource(entry.value) : entry.value);
    }
    return true;
  }

  /// Lays [paths] out like the rest of the project (its own page width), so
  /// they pass a `dart format --set-exit-if-changed` hook. Best-effort.
  Future<void> _format(Iterable<String> paths) async {
    if (paths.isEmpty) return;
    final toolchain = await FlutterToolchain.resolve();
    try {
      await _runProcess(
          toolchain.dartExecutable, toolchain.dart(<String>['format', ...paths]));
    } catch (_) {
      // Cosmetic.
    }
  }

  /// Whether `dart format` would leave [path] alone.
  Future<bool> _isFormatted(String path) async {
    final toolchain = await FlutterToolchain.resolve();
    try {
      final result = await _runProcess(
          toolchain.dartExecutable,
          toolchain.dart(
              <String>['format', '--output=none', '--set-exit-if-changed', path]));
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Features, blocs and pages build on vgv's core classes (Failure,
  /// TStateless…). In any other project the result does not compile, so say it.
  void _warnIfNoCore() {
    const needed = 'lib/core/errors/failures.dart';
    if (File(needed).existsSync()) return;
    _logger.warn('This project was not created with vgv ($needed is missing): '
        'the generated code imports its core classes and will not compile '
        'until you add them or adapt the imports.');
  }

  static const String _injectorPath = 'lib/application/injector.dart';
  static const String _routesPath = 'lib/application/routes/routes.dart';

  /// Runs [wire] (which edits the injector and/or the routes) and re-formats
  /// the files that were formatted before, leaving a hand-laid-out one alone.
  Future<T> _keepingFormat<T>(T Function() wire) async {
    final formatted = <String>[
      for (final path in const <String>[_injectorPath, _routesPath])
        if (File(path).existsSync() && await _isFormatted(path)) path,
    ];
    final result = wire();
    await _format(formatted);
    return result;
  }

  Future<int> run(List<String> args) async {
    if (args.isEmpty || args.first == '-h' || args.first == '--help') {
      _usage();
      return args.isEmpty ? 1 : 0;
    }
    final rest = args.sublist(1);
    switch (args.first) {
      case 'feature':
        return _feature(rest);
      case 'model':
        return _model(rest);
      case 'bloc':
        return _unit(rest, 'bloc');
      case 'page':
        return _unit(rest, 'page');
      case 'usecase':
        return _unit(rest, 'usecase');
      case 'api':
        return _api(rest);
      case 'brick':
        return BrickRunner(logger: _logger, interactive: _interactive).run(rest);
      default:
        _logger.err('Unknown subcommand: gen ${args.first}');
        _usage();
        return 1;
    }
  }

  Future<int> _feature(List<String> args) async {
    final parser = ArgParser()
      ..addFlag('bloc', defaultsTo: true, help: 'Include a Bloc (freezed).')
      ..addOption('bloc-name', help: 'Custom Bloc class name (e.g. HomeBloc).')
      ..addFlag('page', defaultsTo: true, help: 'Include a page.')
      ..addOption('page-name', help: 'Custom page class name (e.g. HomePage).')
      ..addFlag('stateful',
          defaultsTo: false, help: 'Make the page a StatefulWidget.')
      ..addFlag('bloc-in-page',
          defaultsTo: true, help: 'Wire the Bloc into the page.')
      ..addFlag('wire',
          defaultsTo: true,
          help: 'Auto-register DI + route (needs the vgv injector/routes).')
      ..addFlag('build-runner',
          defaultsTo: true, help: 'Run build_runner after generating.')
      ..addFlag('force',
          abbr: 'f', defaultsTo: false, help: 'Overwrite existing files.')
      ..addFlag('yes',
          abbr: 'y', defaultsTo: false, help: 'Accept defaults (no prompts).');

    final ArgResults res;
    try {
      res = parser.parse(args);
    } on FormatException catch (e) {
      _logger.err(e.message);
      return 1;
    }

    if (!File('pubspec.yaml').existsSync()) {
      _logger
        ..err('No pubspec.yaml here — run this from a Flutter project root.')
        ..info(styleDim.wrap(
            '  The feature is generated under lib/features/<name>/.'));
      return 1;
    }

    var featureName = res.rest.isNotEmpty ? res.rest.first : null;
    final ask = _interactive && !(res['yes'] as bool);

    featureName ??= ask
        ? _logger.prompt('Feature name (e.g. home, user_profile):')
        : null;
    if (featureName == null || featureName.trim().isEmpty) {
      _logger.err('A feature name is required: vgv gen feature <name>');
      return 1;
    }

    if (!_onlyOneName(res) || !_isUsable(featureName, 'feature')) return 1;
    final feature = ReCase(featureName);

    // Resolve options: flags first, then prompt to refine when interactive.
    var includeBloc = res['bloc'] as bool;
    var addPage = res['page'] as bool;
    var stateless = !(res['stateful'] as bool);
    var blocInPage = res['bloc-in-page'] as bool;
    var blocName = res['bloc-name'] as String? ?? '${feature.pascalCase}Bloc';
    var pageName = res['page-name'] as String? ?? '${feature.pascalCase}Page';

    if (ask) {
      includeBloc = _logger.confirm('Include a Bloc?', defaultValue: includeBloc);
      if (includeBloc) {
        blocName = _logger.prompt('Bloc class name:', defaultValue: blocName);
      }
      addPage = _logger.confirm('Include a page?', defaultValue: addPage);
      if (addPage) {
        pageName = _logger.prompt('Page class name:', defaultValue: pageName);
        stateless =
            _logger.confirm('Stateless page?', defaultValue: stateless);
        if (includeBloc) {
          blocInPage =
              _logger.confirm('Wire the Bloc into the page?', defaultValue: blocInPage);
        }
      }
    }

    if (includeBloc && !_isUsable(blocName, 'bloc')) return 1;
    if (addPage && !_isUsable(pageName, 'page')) return 1;

    final options = FeatureOptions(
      featureName: featureName,
      includeBloc: includeBloc,
      blocName: blocName,
      addPage: addPage,
      pageName: pageName,
      statelessPage: stateless,
      addBlocToPage: blocInPage,
    );

    final files = FeatureGenerator().build(options);

    if (!_write(files, force: res['force'] as bool)) return 1;
    _warnIfNoCore();
    await _format(files.keys);

    final wired = (res['wire'] as bool)
        ? await _keepingFormat(() => _wireFeature(options))
        : <String>[];
    _report(options, files.keys.toList()..sort(), wired);
    // Only the bloc uses freezed.
    return _afterCodegen(
        needsFreezed: includeBloc, skip: !(res['build-runner'] as bool));
  }

  /// Runs `dart run build_runner build -d` after generating freezed code so the
  /// user doesn't have to. On failure (or when skipped) it prints the command.
  ///
  /// Goes through FVM when the project is pinned with it: the global `dart`
  /// would re-resolve the packages against a different SDK and rewrite
  /// `package_config.json`, leaving the project unable to build.
  ///
  /// Returns the exit code: 1 when build_runner ran and failed, since the
  /// generated code does not compile without its output.
  Future<int> _afterCodegen({required bool needsFreezed, required bool skip}) async {
    if (!needsFreezed) return 0;
    final toolchain = await FlutterToolchain.resolve();
    final command = '${toolchain.hintPrefix}dart run build_runner build -d';
    if (skip || !File('pubspec.yaml').existsSync()) {
      _logger
        ..info('  ${styleDim.wrap('Then run build_runner:')}')
        ..info('       ${lightCyan.wrap(command)}')
        ..info('');
      return 0;
    }
    final progress = _logger.progress('Running build_runner ($command)');
    var ok = false;
    try {
      final result = await _runProcess(
        toolchain.dartExecutable,
        toolchain.dart(<String>['run', 'build_runner', 'build', '-d']),
      );
      ok = result.exitCode == 0;
      if (ok) {
        progress.complete('Generated code is ready (build_runner).');
      } else {
        progress.fail('build_runner failed:');
        final output = '${result.stdout}\n${result.stderr}'
            .split('\n')
            .where((line) => line.trim().isNotEmpty)
            .toList();
        final tail = output.length > 15 ? output.sublist(output.length - 15) : output;
        for (final line in tail) {
          _logger.info('    ${styleDim.wrap(line)}');
        }
      }
    } catch (e) {
      progress.fail('Could not run build_runner: $e');
    }
    if (!ok) {
      _logger.info('  Fix it, then run: ${lightCyan.wrap(command)}');
    }
    _logger.info('');
    return ok ? 0 : 1;
  }

  void _warnTakenBloc(String cls, String feature) => _logger.warn(
      'injector.dart already registers a $cls from another feature: '
      'register the one in lib/features/$feature by hand (import it with a prefix).');

  /// Best-effort auto-wiring into a vgv-generated project: registers the
  /// datasource/repository/usecases/bloc in `application/injector.dart` and
  /// adds a route in `application/routes/routes.dart`. Returns what it wired
  /// (empty when the anchors aren't found — e.g. a non-vgv project).
  List<String> _wireFeature(FeatureOptions o) {
    final wired = <String>[];
    final F = o.feature.pascalCase;
    final c = o.feature.camelCase;
    final snake = o.feature.snakeCase;
    final B = o.bloc.pascalCase;
    final bSnake = o.bloc.snakeCase;

    final inj = File(_injectorPath);
    if (inj.existsSync()) {
      var s = inj.readAsStringSync();
      if (s.contains("features/$snake/data/repositories/${snake}_repository_impl.dart'")) {
        wired.add('application/injector.dart (already registered)');
      }
      // Two features can have a bloc of the same name; importing both into the
      // injector would not compile.
      final blocTaken = o.includeBloc &&
          s.contains('<${B}Bloc>') &&
          !s.contains("features/$snake/presentation/blocs/${bSnake}_bloc/");
      final canWire = s.contains('class Injector {') &&
          s.contains('_registerDataSources() {') &&
          // With the `<`: AdminUserRemoteDataSource> also ends in "User…>".
          !s.contains('<${F}RemoteDataSource>');
      if (canWire) {
        if (blocTaken) _warnTakenBloc('${B}Bloc', snake);
        final imports = StringBuffer()
          ..writeln("import '../features/$snake/data/datasources/remote/${snake}_remote_datasource.dart';")
          ..writeln("import '../features/$snake/data/repositories/${snake}_repository_impl.dart';")
          ..writeln("import '../features/$snake/domain/repositories/${snake}_repository.dart';")
          ..write("import '../features/$snake/domain/use_cases/${snake}_use_cases.dart';\n");
        if (o.includeBloc && !blocTaken) {
          imports.write("import '../features/$snake/presentation/blocs/${bSnake}_bloc/${bSnake}_bloc.dart';\n");
        }
        s = s.replaceFirst('\nclass Injector {', '$imports\nclass Injector {');
        s = s.replaceFirst(
          'static void _registerDataSources() {\n',
          'static void _registerDataSources() {\n'
              '    registerLazySingleton<${F}RemoteDataSource>(\n'
              '      () => ${F}RemoteDataSourceImpl(),\n'
              '    );\n',
        );
        s = s.replaceFirst(
          'static void _registerRepositories() {\n',
          'static void _registerRepositories() {\n'
              '    registerLazySingleton<${F}Repository>(\n'
              '      () => ${F}RepositoryImpl(${c}RemoteDataSource: get<${F}RemoteDataSource>()),\n'
              '    );\n',
        );
        s = s.replaceFirst(
          'static void _registerUseCases() {\n',
          'static void _registerUseCases() {\n'
              '    registerLazySingleton<${F}UseCases>(\n'
              '      () => ${F}UseCases(repository: get<${F}Repository>()),\n'
              '    );\n',
        );
        if (o.includeBloc && !blocTaken) {
          s = s.replaceFirst(
            'static void _registerBlocs() {\n',
            'static void _registerBlocs() {\n'
                '    registerLazySingleton<${B}Bloc>(\n'
                '      () => ${B}Bloc(${c}UseCases: get<${F}UseCases>()),\n'
                '    );\n',
          );
        }
        inj.writeAsStringSync(s);
        wired.add('application/injector.dart');
      }
    }

    if (o.addPage) {
      final rt = File(_routesPath);
      if (rt.existsSync()) {
        var s = rt.readAsStringSync();
        final P = o.page.pascalCase;
        final pSnake = o.page.snakeCase;
        // The constant's name: `switch` and friends are not identifiers.
        final route = dartReservedWords.contains(c) ? '${c}Route' : c;
        // Another feature may own that route or page name already (`login`
        // belongs to auth): a second one would not compile.
        final isTaken = RegExp('\\bString $route\\b|\\b${P}Page\\(').hasMatch(s) ||
            s.contains("'/$snake'");
        final canWire = s.contains('class Routes {') &&
            s.contains('routes: <RouteBase>[') &&
            // Not this same page again (re-run with --force).
            !s.contains("features/$snake/presentation/pages/${pSnake}_page.dart'");
        if (canWire && isTaken) {
          _logger.warn('routes.dart already has a "$snake" route or a ${P}Page: '
              'add the route for lib/features/$snake by hand.');
        } else if (canWire) {
          s = s.replaceFirst('\nclass Routes {',
              "import '../../features/$snake/presentation/pages/${pSnake}_page.dart';\n\nclass Routes {");
          s = s.replaceFirst('const Routes._();\n',
              "const Routes._();\n  static const String $route = '/$snake';\n");
          s = s.replaceFirst(
            'routes: <RouteBase>[\n',
            'routes: <RouteBase>[\n'
                '      GoRoute(\n'
                '        path: Routes.$route,\n'
                '        builder: (BuildContext context, GoRouterState state) => const ${P}Page(),\n'
                '      ),\n',
          );
          rt.writeAsStringSync(s);
          wired.add('application/routes/routes.dart → /$snake');
        }
      }
    }
    return wired;
  }

  /// Handles `vgv gen api <Name> --from <openapi.json|yaml>`.
  Future<int> _api(List<String> args) async {
    final parser = ArgParser()
      ..addOption('from', help: 'Path to an OpenAPI/Swagger spec (.json/.yaml).')
      ..addOption('feature',
          help: 'Place under lib/features/<f>/data (else lib/api/).')
      ..addFlag('stub',
          defaultsTo: false,
          help: 'Leave the method bodies to you instead of calling HttpClient.')
      ..addFlag('wire',
          defaultsTo: true,
          help: 'Register the client in application/injector.dart.')
      ..addFlag('build-runner', defaultsTo: true)
      ..addFlag('force', abbr: 'f', defaultsTo: false)
      ..addFlag('yes', abbr: 'y', defaultsTo: false);

    final ArgResults res;
    try {
      res = parser.parse(args);
    } on FormatException catch (e) {
      _logger.err(e.message);
      return 1;
    }

    if (!File('pubspec.yaml').existsSync()) {
      _logger.err('No pubspec.yaml here — run this from a Flutter project root.');
      return 1;
    }

    final ask = _interactive && !(res['yes'] as bool);
    var name = res.rest.isNotEmpty ? res.rest.first : null;
    name ??= ask ? _logger.prompt('API name (e.g. Store, Petshop):') : null;
    if (name == null || name.trim().isEmpty) {
      _logger.err('A name is required: vgv gen api <Name> --from <spec>');
      return 1;
    }
    if (!_onlyOneName(res) || !_isUsable(name, 'API')) return 1;

    var fromPath = res['from'] as String?;
    fromPath ??= ask ? _logger.prompt('Path to the OpenAPI/Swagger spec:') : null;
    if (fromPath == null || !File(fromPath).existsSync()) {
      _logger.err('Spec not found: ${fromPath ?? '(none)'} — pass --from <spec>');
      return 1;
    }

    final Object? decoded;
    try {
      final raw = File(fromPath).readAsStringSync();
      decoded = fromPath.endsWith('.json') ? jsonDecode(raw) : loadYaml(raw);
    } on FormatException catch (e) {
      _logger.err('Could not parse $fromPath: ${e.message}');
      return 1;
    }
    if (decoded is! Map) {
      _logger.err('The spec must be a map (OpenAPI/Swagger document).');
      return 1;
    }

    // In a project with vgv's HttpClient the methods are fully implemented.
    final useHttpClient = !(res['stub'] as bool) && _hasHttpClient();
    final feature = res['feature'] as String?;
    if (feature != null && !_isUsable(feature, 'feature')) return 1;
    final files = ApiGenerator().build(
      name: name,
      spec: decoded,
      feature: feature,
      useHttpClient: useHttpClient,
    );
    if (!_write(files, force: res['force'] as bool)) return 1;
    await _format(files.keys);

    final clientPath = files.keys.singleWhere((p) => p.endsWith('_api.dart'));
    final cls = '${ReCase(name).pascalCase}Api';
    final wired = useHttpClient &&
        (res['wire'] as bool) &&
        await _keepingFormat(() => _wireApi(cls, clientPath));

    _logger
      ..info('')
      ..info(green.wrap('  ✓ API "$name" generated:')!);
    for (final p in files.keys.toList()..sort()) {
      _logger.info('    ${styleDim.wrap(p)}');
    }
    _logger.info('');
    if (!useHttpClient) {
      _logger.info('  ${styleDim.wrap('Then implement the stubbed methods in the generated *_api.dart.')}');
    } else if (wired) {
      _logger.info('  ${styleDim.wrap('Registered in application/injector.dart — use it with Injector.get<$cls>().')}');
    } else {
      _logger.info('  ${styleDim.wrap('Create it with your HttpClient: $cls(Injector.get<HttpClient>())')}');
    }
    _logger.info('');
    // Nothing for build_runner to do when the spec defines no object schemas.
    final needsFreezed = files.values.any((c) => c.contains('.freezed.dart'));
    return _afterCodegen(
        needsFreezed: needsFreezed, skip: !(res['build-runner'] as bool));
  }

  /// Whether the project has the `HttpClient` vgv generates (or a compatible
  /// one): what the generated API methods call.
  bool _hasHttpClient() {
    final file = File('lib/core/network/http_client.dart');
    if (!file.existsSync()) return false;
    final source = file.readAsStringSync();
    return source.contains('class HttpClient') &&
        source.contains('Future<Response<dynamic>> request({') &&
        source.contains('enum RequestType') &&
        source.contains('GET');
  }

  /// Registers the API client [cls] next to the data sources. Returns whether
  /// it is registered (false when the injector is not the one vgv generates).
  bool _wireApi(String cls, String clientPath) {
    const anchor = 'static void _registerDataSources() {\n';
    final file = File(_injectorPath);
    if (!file.existsSync()) return false;
    var s = file.readAsStringSync();
    if (s.contains('<$cls>')) return true;
    if (!s.contains('\nclass Injector {') ||
        !s.contains(anchor) ||
        !s.contains('<HttpClient>')) {
      return false;
    }
    s = s
        .replaceFirst('\nclass Injector {',
            "import '../${clientPath.substring('lib/'.length)}';\n\nclass Injector {")
        .replaceFirst(
            anchor,
            '$anchor    registerLazySingleton<$cls>(\n'
            '      () => $cls(get<HttpClient>()),\n'
            '    );\n');
    file.writeAsStringSync(s);
    return true;
  }

  /// Handles `vgv gen bloc|page|usecase <name> --feature <f>`.
  Future<int> _unit(List<String> args, String kind) async {
    final parser = ArgParser()
      ..addOption('feature', help: 'Target feature (under lib/features/).')
      ..addFlag('stateful', defaultsTo: false, help: 'page: StatefulWidget.')
      ..addOption('bloc', help: 'page: wire this Bloc into the page.')
      ..addFlag('wire',
          defaultsTo: true, help: 'bloc: register it in application/injector.dart.')
      ..addFlag('build-runner', defaultsTo: true)
      ..addFlag('force', abbr: 'f', defaultsTo: false)
      ..addFlag('yes', abbr: 'y', defaultsTo: false);

    final ArgResults res;
    try {
      res = parser.parse(args);
    } on FormatException catch (e) {
      _logger.err(e.message);
      return 1;
    }

    if (!File('pubspec.yaml').existsSync()) {
      _logger.err('No pubspec.yaml here — run this from a Flutter project root.');
      return 1;
    }

    final ask = _interactive && !(res['yes'] as bool);
    var name = res.rest.isNotEmpty ? res.rest.first : null;
    name ??= ask ? _logger.prompt('Name for the $kind:') : null;
    if (name == null || name.trim().isEmpty) {
      _logger.err('A name is required: vgv gen $kind <name> --feature <feature>');
      return 1;
    }

    var feature = res['feature'] as String?;
    // usecase is feature-scoped by nature: the name IS the feature if omitted.
    feature ??= kind == 'usecase' ? name : (ask ? _logger.prompt('Feature it belongs to:') : null);
    if (feature == null || feature.trim().isEmpty) {
      _logger.err('A feature is required: --feature <feature>');
      return 1;
    }
    if (!_onlyOneName(res) ||
        !_isUsable(name, kind) ||
        !_isUsable(feature, 'feature')) {
      return 1;
    }

    final gen = FeatureGenerator();
    final Map<String, String> files;
    FeatureOptions? bloc;
    switch (kind) {
      case 'bloc':
        bloc = FeatureOptions(
          featureName: feature,
          blocName: name,
          includeBloc: true,
          addPage: false,
          blocCallsUseCases: _hasFetchData(feature),
        );
        files = gen.buildBloc(bloc);
      case 'page':
        final blocName = res['bloc'] as String?;
        final options = FeatureOptions(
          featureName: feature,
          pageName: name,
          blocName: blocName ?? name,
          includeBloc: blocName != null,
          addBlocToPage: blocName != null,
          statelessPage: !(res['stateful'] as bool),
        );
        if (blocName != null) {
          final b = options.bloc.snakeCase;
          final path = 'lib/features/${options.feature.snakeCase}'
              '/presentation/blocs/${b}_bloc/${b}_bloc.dart';
          if (!File(path).existsSync()) {
            _logger
              ..err('Bloc not found: $path')
              ..info(styleDim.wrap('  Create it first: vgv gen bloc '
                  '${options.bloc.pascalCase} --feature ${options.feature.snakeCase}'));
            return 1;
          }
        }
        files = gen.buildPage(options);
      case 'usecase':
      default:
        files = gen.buildUseCases(FeatureOptions(featureName: feature));
    }

    if (!_write(files, force: res['force'] as bool)) return 1;
    _warnIfNoCore();
    await _format(files.keys);
    final registered = bloc != null &&
        (res['wire'] as bool) &&
        await _keepingFormat(() => _wireBloc(bloc!));

    _logger
      ..info('')
      ..info(green.wrap('  ✓ Generated $kind "$name":')!);
    for (final p in files.keys.toList()..sort()) {
      _logger.info('    ${styleDim.wrap(p)}');
    }
    _logger.info('');
    if (bloc != null) {
      final cls = '${bloc.bloc.pascalCase}Bloc';
      _logger
        ..info('  ${styleDim.wrap(registered ? 'Registered in application/injector.dart — use it with Injector.get<$cls>().' : 'Register $cls in your dependency injection before using it.')}')
        ..info('');
    }
    // Only the bloc uses freezed.
    return _afterCodegen(
      needsFreezed: kind == 'bloc',
      skip: !(res['build-runner'] as bool),
    );
  }

  /// Whether the feature's use cases have the `fetchData()` a generated bloc
  /// calls. `auth`, for one, has login/register/… instead.
  bool _hasFetchData(String feature) {
    final f = ReCase(feature).snakeCase;
    final file = File('lib/features/$f/domain/use_cases/${f}_use_cases.dart');
    return file.existsSync() && file.readAsStringSync().contains(' fetchData()');
  }

  /// Registers a bloc added with `gen bloc`, and exports it from the feature's
  /// barrel. Returns whether it is registered: false when the injector is not
  /// vgv's, or when the use cases the bloc needs are not registered either.
  bool _wireBloc(FeatureOptions o) {
    final F = o.feature.pascalCase;
    final c = o.feature.camelCase;
    final snake = o.feature.snakeCase;
    final b = o.bloc.snakeCase;
    final cls = '${o.bloc.pascalCase}Bloc';

    final barrel = File('lib/features/$snake/presentation/blocs/blocs.dart');
    final export = "export '${b}_bloc/${b}_bloc.dart';";
    if (barrel.existsSync() && !barrel.readAsStringSync().contains(export)) {
      barrel.writeAsStringSync('${barrel.readAsStringSync().trimRight()}\n$export\n');
    }

    const anchor = 'static void _registerBlocs() {\n';
    final file = File(_injectorPath);
    if (!file.existsSync()) return false;
    var s = file.readAsStringSync();
    if (s.contains('<$cls>')) {
      if (s.contains("features/$snake/presentation/blocs/${b}_bloc/")) return true;
      _warnTakenBloc(cls, snake);
      return false;
    }
    if (!s.contains('\nclass Injector {') || !s.contains(anchor)) return false;
    if (o.blocCallsUseCases && !s.contains('<${F}UseCases>')) return false;
    final args = o.blocCallsUseCases ? '${c}UseCases: get<${F}UseCases>()' : '';
    s = s
        .replaceFirst('\nclass Injector {',
            "import '../features/$snake/presentation/blocs/${b}_bloc/${b}_bloc.dart';\n\nclass Injector {")
        .replaceFirst(
            anchor,
            '$anchor    registerLazySingleton<$cls>(\n'
            '      () => $cls($args),\n'
            '    );\n');
    file.writeAsStringSync(s);
    return true;
  }

  Future<int> _model(List<String> args) async {
    final parser = ArgParser()
      ..addOption('from', help: 'Path to a sample .json file.')
      ..addOption('feature',
          help: 'Place under lib/features/<feature>/ (else lib/models/).')
      ..addFlag('build-runner', defaultsTo: true)
      ..addFlag('force',
          abbr: 'f', defaultsTo: false, help: 'Overwrite existing files.')
      ..addFlag('yes', abbr: 'y', defaultsTo: false, help: 'No prompts.');

    final ArgResults res;
    try {
      res = parser.parse(args);
    } on FormatException catch (e) {
      _logger.err(e.message);
      return 1;
    }

    if (!File('pubspec.yaml').existsSync()) {
      _logger.err('No pubspec.yaml here — run this from a Flutter project root.');
      return 1;
    }

    final ask = _interactive && !(res['yes'] as bool);

    var name = res.rest.isNotEmpty ? res.rest.first : null;
    name ??= ask ? _logger.prompt('Model name (e.g. User, Product):') : null;
    if (name == null || name.trim().isEmpty) {
      _logger.err('A model name is required: vgv gen model <Name> --from <file.json>');
      return 1;
    }
    if (!_onlyOneName(res) || !_isUsable(name, 'model')) return 1;
    final feature = res['feature'] as String?;
    if (feature != null && !_isUsable(feature, 'feature')) return 1;

    var fromPath = res['from'] as String?;
    fromPath ??= ask ? _logger.prompt('Path to a sample .json file:') : null;
    if (fromPath == null || fromPath.trim().isEmpty) {
      _logger.err('A JSON source is required: --from <file.json>');
      return 1;
    }
    final jsonFile = File(fromPath);
    if (!jsonFile.existsSync()) {
      _logger.err('JSON file not found: $fromPath');
      return 1;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(jsonFile.readAsStringSync());
    } on FormatException catch (e) {
      _logger.err('Invalid JSON in $fromPath: ${e.message}');
      return 1;
    }

    final Map<String, String> files;
    try {
      files = ModelGenerator().build(
        name: name,
        json: decoded,
        feature: feature,
      );
    } on FormatException catch (e) {
      _logger.err(e.message);
      return 1;
    }

    if (!_write(files, force: res['force'] as bool)) return 1;
    await _format(files.keys);

    _logger
      ..info('')
      ..info(green.wrap('  ✓ Model "$name" generated:'));
    for (final path in files.keys.toList()..sort()) {
      _logger.info('    ${styleDim.wrap(path)}');
    }
    _logger.info('');
    return _afterCodegen(needsFreezed: true, skip: !(res['build-runner'] as bool));
  }

  void _report(FeatureOptions o, List<String> paths, List<String> wired) {
    _logger
      ..info('')
      ..info(green.wrap(
          '  ✓ Feature "${o.feature.snakeCase}" generated (${paths.length} files):'));
    for (final path in paths) {
      _logger.info('    ${styleDim.wrap(path)}');
    }

    final F = o.feature.pascalCase;
    final c = o.feature.camelCase;

    if (wired.isNotEmpty) {
      // Auto-wired: just tell the user what changed.
      _logger.info('');
      _logger.info(green.wrap('  ✓ Auto-wired:')!);
      for (final w in wired) {
        _logger.info('    ${styleDim.wrap(w)}');
      }
      _logger.info('');
      return;
    }

    // Not wired (non-vgv project or --no-wire): print manual steps.
    _logger
      ..info('')
      ..info(styleBold.wrap('  Next steps — wire it up:'))
      ..info('  ${styleDim.wrap('1. Register dependencies in application/injector.dart:')}')
      ..info(lightCyan.wrap('       registerLazySingleton<${F}RemoteDataSource>(')!)
      ..info(lightCyan.wrap('         () => ${F}RemoteDataSourceImpl(),')!)
      ..info(lightCyan.wrap('       );')!)
      ..info(lightCyan.wrap('       registerLazySingleton<${F}Repository>(')!)
      ..info(lightCyan.wrap('         () => ${F}RepositoryImpl(${c}RemoteDataSource: get()),')!)
      ..info(lightCyan.wrap('       );')!)
      ..info(lightCyan.wrap('       registerLazySingleton<${F}UseCases>(')!)
      ..info(lightCyan.wrap('         () => ${F}UseCases(repository: get()),')!)
      ..info(lightCyan.wrap('       );')!);
    if (o.includeBloc) {
      final B = o.bloc.pascalCase;
      _logger
        ..info(lightCyan.wrap('       registerLazySingleton<${B}Bloc>(')!)
        ..info(lightCyan.wrap('         () => ${B}Bloc(${c}UseCases: get()),')!)
        ..info(lightCyan.wrap('       );')!);
    }
    if (o.addPage) {
      _logger.info(
          '  ${styleDim.wrap('2. Add a route in application/routes/routes.dart pointing to ${o.page.pascalCase}Page.')}');
    }
    _logger.info('');
  }

  void _usage() {
    _logger
      ..info('')
      ..info(styleBold.wrap('  vgv gen — scaffold code into your project'))
      ..info('')
      ..info('  ${lightCyan.wrap('vgv gen feature <name>')}          ${styleDim.wrap('Clean Architecture feature (data/domain/presentation)')}')
      ..info('  ${lightCyan.wrap('vgv gen model <Name> --from x.json')} ${styleDim.wrap('freezed model + entity from a sample JSON')}')
      ..info('  ${lightCyan.wrap('vgv gen bloc <Name> --feature <f>')}  ${styleDim.wrap('a HydratedBloc + freezed (bloc/event/state)')}')
      ..info('  ${lightCyan.wrap('vgv gen page <Name> --feature <f>')}  ${styleDim.wrap('a TStateless/TStateful page (--stateful, --bloc)')}')
      ..info('  ${lightCyan.wrap('vgv gen usecase <feature>')}          ${styleDim.wrap('domain repository interface + use cases')}')
      ..info('  ${lightCyan.wrap('vgv gen api <Name> --from api.yaml')} ${styleDim.wrap('freezed models + a working API client from an OpenAPI spec')}')
      ..info('  ${lightCyan.wrap('vgv gen brick [name]')}               ${styleDim.wrap('render one of your own Mason bricks (see --help)')}')
      ..info('')
      ..info(styleDim.wrap('  api: methods call the project\'s HttpClient; --stub leaves the bodies to you.'))
      ..info('')
      ..info(styleDim.wrap('  Options for feature:'))
      ..info('    ${lightCyan.wrap('--no-bloc')}              ${styleDim.wrap('skip the Bloc')}')
      ..info('    ${lightCyan.wrap('--bloc-name <Name>')}     ${styleDim.wrap('custom Bloc class name')}')
      ..info('    ${lightCyan.wrap('--no-page')}              ${styleDim.wrap('skip the page')}')
      ..info('    ${lightCyan.wrap('--page-name <Name>')}     ${styleDim.wrap('custom page class name')}')
      ..info('    ${lightCyan.wrap('--stateful')}             ${styleDim.wrap('StatefulWidget page (default: stateless)')}')
      ..info('    ${lightCyan.wrap('--no-bloc-in-page')}      ${styleDim.wrap('do not wire the Bloc into the page')}')
      ..info('    ${lightCyan.wrap('--no-build-runner')}      ${styleDim.wrap("don't run build_runner after generating")}')
      ..info('    ${lightCyan.wrap('-y, --yes')}              ${styleDim.wrap('accept defaults (no prompts)')}')
      ..info('    ${lightCyan.wrap('-f, --force')}            ${styleDim.wrap('overwrite existing files')}')
      ..info('');
  }
}
