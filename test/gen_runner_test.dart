import 'dart:convert';
import 'dart:io';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/template_contents.dart';
import 'package:vgv_cli/core/utils/gen_runner.dart';

/// Records what the runner prints.
class _MemoryLogger extends Logger {
  _MemoryLogger() : super(level: Level.quiet);
  final List<String> lines = <String>[];
  @override
  void info(String? message, {LogStyle? style}) => lines.add(message ?? '');
  @override
  void err(String? message, {LogStyle? style}) => lines.add(message ?? '');
  @override
  void warn(String? message, {String tag = 'WARN', LogStyle? style}) =>
      lines.add(message ?? '');
  String get output => lines.join('\n');
}

void main() {
  late Directory project;
  late _MemoryLogger logger;
  late List<String> commands;
  late int buildRunnerExit;

  void write(String path, String content) => File(p.join(project.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
  String read(String path) => File(p.join(project.path, path)).readAsStringSync();
  bool exists(String path) =>
      FileSystemEntity.typeSync(p.join(project.path, path)) !=
      FileSystemEntityType.notFound;

  /// The files of a vgv project the generators look at.
  setUp(() {
    project = Directory.systemTemp.createTempSync('vgv_gen_');
    addTearDown(() => project.deleteSync(recursive: true));
    logger = _MemoryLogger();
    commands = <String>[];
    buildRunnerExit = 0;
    write('pubspec.yaml', 'name: shop\n');
    for (final path in const <String>[
      'application/injector.dart',
      'application/routes/routes.dart',
      'core/errors/failures.dart',
      'core/network/http_client.dart',
      'features/auth/domain/use_cases/auth_use_cases.dart',
      'features/home/domain/use_cases/home_use_cases.dart',
    ]) {
      write('lib/$path', TemplateContents.templates[path]!);
    }
  });

  Future<int> gen(List<String> args) async {
    final original = Directory.current;
    Directory.current = project;
    try {
      return await GenRunner(
        logger: logger,
        interactive: false,
        runProcess: (executable, args) async {
          commands.add(args.join(' '));
          return ProcessResult(
              0, args.contains('build_runner') ? buildRunnerExit : 0, 'boom', '');
        },
      ).run(args);
    } finally {
      Directory.current = original;
    }
  }

  const injector = 'lib/application/injector.dart';
  const routes = 'lib/application/routes/routes.dart';

  group('names', () {
    test('that cannot be Dart names are rejected, writing nothing', () async {
      for (final args in const <List<String>>[
        <String>['feature', '2fa'],
        <String>['feature', '***'],
        <String>['bloc', '1x', '--feature', 'home'],
        <String>['page', 'Ok', '--feature', '9'],
        <String>['feature', 'ok', '--bloc-name', '2x'],
      ]) {
        expect(await gen(args), 1, reason: '$args');
      }
      expect(Directory(p.join(project.path, 'lib/features')).listSync().length, 2);
      expect(commands, isEmpty);
    });

    test('a second word is an error, not silently dropped', () async {
      expect(await gen(<String>['feature', 'wish', 'list']), 1);
      expect(logger.output, contains('wish_list'));
      expect(exists('lib/features/wish'), isFalse);
    });

    test('a reserved word gets a valid route constant', () async {
      expect(await gen(<String>['feature', 'switch']), 0);
      expect(read(routes), contains("static const String switchRoute = '/switch';"));
      expect(read(routes), contains('path: Routes.switchRoute,'));
    });
  });

  group('wiring', () {
    test('a feature is wired even if another one ends with its name', () async {
      expect(await gen(<String>['feature', 'admin_user']), 0);
      expect(await gen(<String>['feature', 'user']), 0);
      expect(read(injector), contains('registerLazySingleton<UserRemoteDataSource>('));
      expect(read(injector), contains('registerLazySingleton<UserBloc>('));
      expect(read(routes), contains("static const String user = '/user';"));
      expect(read(routes), contains('const UserPage()'));
    });

    test('a route or page name already in use is left alone', () async {
      final before = read(routes);
      expect(await gen(<String>['feature', 'login']), 0);
      expect(read(routes), before); // auth owns /login and LoginPage
      expect(logger.output, contains('add the route for lib/features/login by hand'));
      expect(read(injector), contains('registerLazySingleton<LoginRepository>('));
    });

    test('re-running with --force does not wire twice', () async {
      await gen(<String>['feature', 'user']);
      final wired = (read(injector), read(routes));
      logger.lines.clear();
      expect(await gen(<String>['feature', 'user', '--force']), 0);
      expect((read(injector), read(routes)), wired);
      expect(logger.output, isNot(contains('by hand')));
      expect(logger.output, contains('already registered'));
    });
  });

  group('gen bloc', () {
    test('does not call a fetchData() the use cases do not have', () async {
      expect(await gen(<String>['bloc', 'Session', '--feature', 'auth']), 0);
      final bloc =
          read('lib/features/auth/presentation/blocs/session_bloc/session_bloc.dart');
      expect(bloc, isNot(contains('fetchData')));
      expect(bloc, contains('SessionBloc() : super(const SessionState())'));
      expect(read(injector), contains('() => SessionBloc(),'));
    });

    test('uses it when they do, and registers the bloc', () async {
      expect(await gen(<String>['bloc', 'Extra', '--feature', 'home']), 0);
      expect(
        read('lib/features/home/presentation/blocs/extra_bloc/extra_bloc.dart'),
        contains('_useCases.fetchData()'),
      );
      expect(read(injector),
          contains('() => ExtraBloc(homeUseCases: get<HomeUseCases>()),'));
    });

    test('is exported from the barrel; two of the same name do not clash', () async {
      await gen(<String>['feature', 'user']);
      expect(await gen(<String>['bloc', 'Filter', '--feature', 'user']), 0);
      expect(read('lib/features/user/presentation/blocs/blocs.dart'),
          contains("export 'filter_bloc/filter_bloc.dart';"));
      expect(await gen(<String>['bloc', 'Filter', '--feature', 'home']), 0);
      expect('FilterBloc>('.allMatches(read(injector)).length, 1);
      expect(logger.output, contains('from another feature'));
    });

    test('--no-wire leaves the injector alone', () async {
      final before = read(injector);
      await gen(<String>['bloc', 'Extra', '--feature', 'home', '--no-wire']);
      expect(read(injector), before);
    });
  });

  test('gen page --bloc refuses a bloc that does not exist', () async {
    expect(await gen(<String>['page', 'Info', '--feature', 'home', '--bloc', 'Nope']), 1);
    expect(logger.output, contains('vgv gen bloc Nope --feature home'));
    expect(exists('lib/features/home/presentation/pages/info_page.dart'), isFalse);
  });

  test('warns when the project has none of the classes the code imports', () async {
    await gen(<String>['feature', 'user']);
    expect(logger.output, isNot(contains('not created with vgv')));
    File(p.join(project.path, 'lib/core/errors/failures.dart')).deleteSync();
    await gen(<String>['feature', 'other']);
    expect(logger.output, contains('not created with vgv'));
  });

  group('codegen', () {
    test('a build_runner failure is the exit code, with its output', () async {
      buildRunnerExit = 1;
      expect(await gen(<String>['feature', 'user']), 1);
      expect(logger.output, contains('boom'));
    });

    test('does not run when nothing needs it', () async {
      await gen(<String>['feature', 'about', '--no-bloc']);
      expect(commands.where((c) => c.contains('build_runner')), isEmpty);
    });

    test('formats what it writes, and the wired files if they were', () async {
      await gen(<String>['feature', 'user', '--no-build-runner']);
      expect(commands.first, startsWith('format lib/features/user/'));
      expect(commands.last, 'format $injector $routes');
    });
  });

  group('gen api', () {
    setUp(() => write('spec.json', jsonEncode(<String, dynamic>{
          'paths': <String, dynamic>{
            '/ping': <String, dynamic>{'get': <String, dynamic>{}},
          },
        })));
    const client = 'lib/api/shop/datasources/remote/shop_api.dart';

    test('calls the project HttpClient and registers the client', () async {
      expect(await gen(<String>['api', 'Shop', '--from', 'spec.json']), 0);
      expect(read(client), contains('_client.request('));
      expect(read(injector),
          contains("import '../api/shop/datasources/remote/shop_api.dart';"));
      expect(read(injector), contains('() => ShopApi(get<HttpClient>()),'));
    });

    test('leaves stubs with --stub, or without that HttpClient', () async {
      final before = read(injector);
      await gen(<String>['api', 'Shop', '--from', 'spec.json', '--stub']);
      expect(read(client), contains('UnimplementedError'));
      File(p.join(project.path, 'lib/core/network/http_client.dart')).deleteSync();
      await gen(<String>['api', 'Shop', '--from', 'spec.json', '--force']);
      expect(read(client), contains('UnimplementedError'));
      expect(read(injector), before);
    });
  });
}
