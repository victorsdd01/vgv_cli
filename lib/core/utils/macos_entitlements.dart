import 'dart:io';

import 'package:path/path.dart' as p;

/// `flutter create` sandboxes macOS apps without permission to open outgoing
/// connections, so every HTTP request of the generated client fails with
/// "Operation not permitted".
class MacosEntitlements {
  const MacosEntitlements();

  static const String _networkClient = 'com.apple.security.network.client';

  /// Lets the macOS app of [projectPath] reach the network, in debug and in
  /// release. Does nothing without a macOS runner.
  void allowNetwork(String projectPath) {
    for (final name in <String>['DebugProfile', 'Release']) {
      final file = File(
          p.join(projectPath, 'macos', 'Runner', '$name.entitlements'));
      if (!file.existsSync()) continue;
      final content = file.readAsStringSync();
      final end = content.lastIndexOf('</dict>');
      if (end < 0 || content.contains(_networkClient)) continue;
      file.writeAsStringSync(content.replaceRange(
          end, end, '\t<key>$_networkClient</key>\n\t<true/>\n'));
    }
  }
}
