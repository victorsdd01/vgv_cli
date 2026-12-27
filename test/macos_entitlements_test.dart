import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/templates/template_contents.dart';
import 'package:vgv_cli/core/utils/macos_entitlements.dart';

const String _head = '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<plist version="1.0">\n<dict>\n'
    '\t<key>com.apple.security.app-sandbox</key>\n\t<true/>\n';
const String _tail = '</dict>\n</plist>\n';
const String _client =
    '\t<key>com.apple.security.network.client</key>\n\t<true/>\n';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('vgv_macos_'));
  tearDown(() => dir.deleteSync(recursive: true));

  File entitlements(String name) =>
      File(p.join(dir.path, 'macos', 'Runner', '$name.entitlements'));

  test('allows outgoing connections in debug and release, once', () {
    for (final name in <String>['DebugProfile', 'Release']) {
      entitlements(name)
        ..createSync(recursive: true)
        ..writeAsStringSync('$_head$_tail');
    }

    const MacosEntitlements().allowNetwork(dir.path);
    const MacosEntitlements().allowNetwork(dir.path);

    for (final name in <String>['DebugProfile', 'Release']) {
      expect(entitlements(name).readAsStringSync(), '$_head$_client$_tail');
    }
  });

  test('does nothing without a macOS runner', () {
    const MacosEntitlements().allowNetwork(dir.path);
    expect(dir.listSync(), isEmpty);
  });

  test('secure storage does not need a provisioning profile on macOS', () {
    // Its own accountName too: the login keychain is shared between apps, and
    // the default name is the same for every app that uses the package.
    expect(
        TemplateContents.getProcessedTemplates('my_app')['core/utils/secure_storage_utils.dart'],
        contains("MacOsOptions(accountName: 'my_app', usesDataProtectionKeychain: false)"));
  });
}
