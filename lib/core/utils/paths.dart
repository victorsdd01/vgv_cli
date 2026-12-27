import 'dart:io';

/// Expands a leading `~` in [path]. The shell does it for a bare argument, but
/// not in `--output=~/x`, in a prompt answer or in `vgv.yaml`, where it would
/// create a folder literally named `~`.
String expandHome(String path, {String? home}) {
  if (path != '~' && !path.startsWith('~/') && !path.startsWith(r'~\')) {
    return path;
  }
  final root = home ??
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      '';
  return root.isEmpty ? path : '$root${path.substring(1)}';
}
