import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/dependency_versions.dart';
import 'package:vgv_cli/core/utils/flutter_versions.dart';

const String _releases = '''
{"releases": [
  {"version": "3.51.0-0.1.pre", "channel": "beta", "dart_sdk_version": "3.15.0", "release_date": "2026-12-22T00:00:00Z"},
  {"version": "3.50.4", "channel": "stable", "dart_sdk_version": "3.14.4", "release_date": "2026-12-21T18:00:00Z"},
  {"version": "3.50.4", "channel": "stable", "dart_sdk_version": "3.14.4", "release_date": "2026-12-21T18:00:00Z"},
  {"version": "3.47.9", "channel": "stable", "dart_sdk_version": "3.13.7", "release_date": "2026-10-29T00:00:00Z"},
  {"version": "3.47.10", "channel": "stable", "dart_sdk_version": "3.13.8 (build 3.13.8)", "release_date": "2026-11-29T00:00:00Z"},
  {"version": "v1.12.13+hotfix.9", "channel": "stable", "release_date": "2020-01-01T00:00:00Z"}
]}''';

const String _fvmList = '''
{"versions": [
  {"name": "3.44.8", "dartSdkVersion": "3.12.2", "isSetup": true},
  {"name": "3.50.4", "dartSdkVersion": "3.14.4", "isSetup": false},
  {"name": "stable", "dartSdkVersion": "3.13.4", "isSetup": true}
]}''';

FlutterVersions _versions({bool offline = false}) => FlutterVersions(
      client: MockClient((_) async =>
          offline ? throw const SocketException('no') : http.Response(_releases, 200)),
      runProcess: (_, __) async => ProcessResult(0, 0, _fvmList, ''),
      fvmAvailable: () async => true,
    );

void main() {
  test('lists each stable release once, newest first', () async {
    final stable = await _versions().stable();
    expect(stable.map((r) => r.version), <String>['3.50.4', '3.47.10', '3.47.9']);
    expect(stable.first.date, '2026-12-21');
    expect(stable[1].dart, '3.13.8');
  });

  test('only SDKs that are ready and pinned by number count as installed', () async {
    expect((await _versions().installed()).map((r) => r.version), <String>['3.44.8']);
  });

  test('resolves an exact version, a line and the channel', () async {
    Future<String> resolve(String wanted) async =>
        (await _versions().resolve(wanted)).version;
    expect(await resolve('3.47.9'), '3.47.9');
    expect(await resolve('v3.47.9'), '3.47.9');
    expect(await resolve('3.47'), '3.47.10');
    expect(await resolve('stable'), '3.50.4');
    expect(await resolve('latest'), '3.50.4');
  });

  test('says why a version cannot be used', () {
    Matcher fails(String message) => throwsA(isA<FlutterVersionException>()
        .having((e) => e.message, 'message', contains(message)));
    expect(_versions().resolve('beta'), fails('not a Flutter version'));
    expect(_versions().resolve('9.9.9'), fails('no stable Flutter 9.9.9'));
    expect(_versions(offline: true).resolve('stable'), fails('Could not read'));
    expect(_versions(offline: true).resolve('3.47.9'), fails('is not installed'));
  });

  test('works offline with what is installed', () async {
    expect((await _versions(offline: true).resolve('3.44.8')).dart, '3.12.2');
    expect(await _versions(offline: true).recommended(), isNull);
  });

  test('recommends the newest release of a verified line', () async {
    expect((await _versions().recommended())!.version, '3.47.10');
    expect(FlutterVersions.isVerified('3.50.4'), isFalse);
    expect(FlutterVersions.isVerified('3.4.0'), isFalse);
    expect(kVerifiedFlutterLines.first, '3.47');
  });
}
