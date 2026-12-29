import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../templates/dependency_versions.dart';
import 'flutter_toolchain.dart';
import 'version_checker.dart';

/// A stable Flutter release.
class FlutterRelease {
  const FlutterRelease(this.version, {this.dart, this.date});

  /// `3.47.5`
  final String version;

  /// The Dart SDK it ships, when known (`3.13.4`).
  final String? dart;

  /// Release day, `2026-09-18`.
  final String? date;

  @override
  String toString() => dart == null ? version : '$version · Dart $dart';
}

/// Why a Flutter version cannot be used, ready to print.
class FlutterVersionException implements Exception {
  const FlutterVersionException(this.message, [this.hint]);

  final String message;
  final String? hint;

  @override
  String toString() => message;
}

/// Which Flutter versions exist, which are installed, and how to get one.
///
/// Choosing a version per project needs [FVM](https://fvm.app): without it
/// there is only the global SDK.
class FlutterVersions {
  FlutterVersions({
    http.Client? client,
    Future<ProcessResult> Function(String executable, List<String> args)? runProcess,
    Future<bool> Function()? fvmAvailable,
  })  : _client = client,
        _run = runProcess ??
            ((executable, args) =>
                Process.run(executable, args, runInShell: true)),
        _fvmAvailable = fvmAvailable ?? FlutterToolchain.isFvmAvailable;

  final http.Client? _client;
  final Future<ProcessResult> Function(String, List<String>) _run;
  final Future<bool> Function() _fvmAvailable;

  List<FlutterRelease>? _stable;
  List<FlutterRelease>? _installed;

  Future<bool> get hasFvm => _fvmAvailable();

  /// Every stable release, newest first. Empty when the list is unreachable.
  Future<List<FlutterRelease>> stable() async {
    if (_stable != null) return _stable!;
    final os = Platform.isMacOS ? 'macos' : Platform.isWindows ? 'windows' : 'linux';
    final client = _client ?? http.Client();
    try {
      final response = await client
          .get(Uri.parse('https://storage.googleapis.com/flutter_infra_release'
              '/releases/releases_$os.json'))
          .timeout(const Duration(seconds: 8));
      return _stable = response.statusCode == 200
          ? parseReleases(response.body)
          : const <FlutterRelease>[];
    } catch (_) {
      return _stable = const <FlutterRelease>[]; // offline
    } finally {
      if (_client == null) client.close();
    }
  }

  /// Parses Flutter's `releases_<os>.json`. A version is listed once per
  /// architecture; only the first one counts.
  static List<FlutterRelease> parseReleases(String json) {
    final byVersion = <String, FlutterRelease>{};
    final data = jsonDecode(json) as Map<String, dynamic>;
    for (final raw in (data['releases'] as List<dynamic>)) {
      final release = raw as Map<String, dynamic>;
      final version = '${release['version']}'.replaceFirst(RegExp('^v'), '');
      if (release['channel'] != 'stable' || !_exact.hasMatch(version)) continue;
      byVersion.putIfAbsent(
        version,
        () => FlutterRelease(
          version,
          dart: RegExp(r'^\d+\.\d+\.\d+')
              .firstMatch('${release['dart_sdk_version'] ?? ''}')?[0],
          date: '${release['release_date']}'.split('T').first,
        ),
      );
    }
    return _newestFirst(byVersion.values);
  }

  /// The releases FVM has ready to use on this machine, newest first.
  Future<List<FlutterRelease>> installed() async {
    if (_installed != null) return _installed!;
    try {
      final result = await _run('fvm', <String>['api', 'list']);
      final data = jsonDecode('${result.stdout}') as Map<String, dynamic>;
      return _installed = _newestFirst(<FlutterRelease>[
        for (final v in (data['versions'] as List<dynamic>? ?? const []))
          if (v is Map && v['isSetup'] == true && _exact.hasMatch('${v['name']}'))
            FlutterRelease('${v['name']}', dart: v['dartSdkVersion'] as String?),
      ]);
    } catch (_) {
      return _installed = const <FlutterRelease>[];
    }
  }

  Future<bool> isInstalled(String version) async =>
      (await installed()).any((r) => r.version == version);

  /// Downloads [version] with FVM, showing its progress. Returns whether it is
  /// ready to use.
  Future<bool> install(String version) async {
    try {
      final process = await Process.start(
        'fvm',
        <String>['install', version, '--skip-pub-get'],
        mode: ProcessStartMode.inheritStdio,
        runInShell: true,
      );
      _installed = null;
      return await process.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Turns what the user typed (`3.47.5`, `3.47`, `stable`) into a release.
  /// Throws a [FlutterVersionException] when there is no such thing.
  Future<FlutterRelease> resolve(String wanted) async {
    final token = wanted.trim().toLowerCase().replaceFirst(RegExp('^v'), '');
    final latest = token == 'stable' || token == 'latest';
    if (!latest && !RegExp(r'^\d+\.\d+(\.\d+)?$').hasMatch(token)) {
      throw FlutterVersionException('"$wanted" is not a Flutter version.',
          'Use a version (3.47.5), a release line (3.47) or stable.');
    }
    final releases = await stable();
    if (latest) {
      if (releases.isNotEmpty) return releases.first;
      throw const FlutterVersionException(
          'Could not read the list of Flutter releases.',
          'Check your connection, or pass a version you have installed.');
    }
    final known = _newestFirst(<FlutterRelease>[...releases, ...await installed()]);
    for (final release in known) {
      if (release.version == token || release.version.startsWith('$token.')) {
        return release;
      }
    }
    throw releases.isEmpty
        ? FlutterVersionException('Flutter $token is not installed, and the list '
            'of releases could not be read.', 'Check your connection.')
        : FlutterVersionException('There is no stable Flutter $token.',
            'The latest is ${releases.first.version}.');
  }

  /// The newest release of the lines vgv's dependency versions are verified
  /// with, or null when the list is unreachable.
  Future<FlutterRelease?> recommended() async {
    for (final release in await stable()) {
      if (isVerified(release.version)) return release;
    }
    return null;
  }

  /// Whether vgv's dependency versions were tried on [version]'s line.
  static bool isVerified(String version) => kVerifiedFlutterLines
      .any((line) => version == line || version.startsWith('$line.'));

  static final RegExp _exact = RegExp(r'^\d+\.\d+\.\d+$');

  static List<FlutterRelease> _newestFirst(Iterable<FlutterRelease> releases) =>
      releases.toList()
        ..sort((a, b) => VersionChecker.compareVersions(b.version, a.version));
}
