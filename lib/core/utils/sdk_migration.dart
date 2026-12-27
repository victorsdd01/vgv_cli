import '../templates/dependency_versions.dart';
import 'version_checker.dart';

/// What a pubspec needs to work with another Flutter SDK.
///
/// It changes as little as possible: the new SDK accepts most of what the old
/// one did, and a bump nobody asked for can break the project's own code.
class SdkMigration {
  const SdkMigration(this.pubspec, this.changes);

  /// The migrated pubspec.
  final String pubspec;

  /// One line per change, ready to print.
  final List<String> changes;

  /// The packages a project cannot keep across Dart 3.13, whoever made it:
  /// what freezed 3 generates does not compile there, and freezed 4 does not
  /// resolve before it.
  static const Set<String> _required = <String>{'freezed'};

  /// Migrates [pubspec] from [fromDart] to [toDart] (and [toFlutter], for an
  /// `environment: flutter:` constraint). With [vgvProject], every package the
  /// CLI pins differently for the two SDKs moves to the version verified with
  /// the new one.
  factory SdkMigration.plan(
    String pubspec, {
    required String fromDart,
    required String toDart,
    required String toFlutter,
    bool vgvProject = false,
  }) {
    final from = _pins(fromDart);
    final to = _pins(toDart);
    final upgrade = VersionChecker.compareVersions(fromDart, toDart) < 0;
    final changes = <String>[];
    var bumped = false;

    var result = pubspec.replaceAllMapped(
      RegExp(r'''^(  ([a-z0-9_]+):[ \t]*)(["']?)([\^<>=0-9][^"'#\n]*?)\3([ \t]*(?:#.*)?)$''',
          multiLine: true),
      (m) {
        final name = m[2]!;
        final constraint = m[4]!;
        final oldPin = from[name];
        final newPin = to[name];
        final current = _lower(constraint);
        if (oldPin == null || newPin == null || oldPin == newPin || current == null) {
          return m[0]!;
        }
        if (!vgvProject && !_required.contains(name)) return m[0]!;
        // Another major is the user's own choice, not the version vgv wrote.
        if (current.split('.').first != _lower(oldPin)!.split('.').first) return m[0]!;
        final order = VersionChecker.compareVersions(current, _lower(newPin)!);
        if (upgrade ? order >= 0 : order <= 0) return m[0]!;
        bumped = true;
        changes.add('$name $constraint → $newPin');
        return '${m[1]}${newPin.startsWith('^') ? newPin : '"$newPin"'}${m[5]}';
      },
    );

    // `environment:` has its own lines: `sdk:` and, sometimes, `flutter:`.
    result = result.replaceFirstMapped(
      RegExp(r'^environment:[^\n]*\n(?:[ \t]+[^\n]*(?:\n|$)|[ \t]*\n)+', multiLine: true),
      (block) => block[0]!.replaceAllMapped(
        RegExp(r'''^([ \t]+)(sdk|flutter):[ \t]*(["']?)([^"'#\n]+?)\3([ \t]*(?:#.*)?)$''',
            multiLine: true),
        (m) {
          final isDart = m[2] == 'sdk';
          final target = isDart ? toDart : toFlutter;
          final lower = _lower(m[4]!);
          if (lower == null) return m[0]!;
          final tooNew = VersionChecker.compareVersions(lower, target) > 0;
          // The language version follows the lower bound, and the generated
          // code of the bumped packages is written for the new one.
          final raise = isDart &&
              upgrade &&
              bumped &&
              VersionChecker.compareVersions(lower, target) < 0;
          if (!tooNew && !raise) return m[0]!;
          final next = isDart ? '^$target' : '">=$target"';
          changes.add('${isDart ? 'Dart SDK' : 'Flutter'} ${m[4]} → '
              '${next.replaceAll('"', '')}');
          return '${m[1]}${m[2]}: $next${m[5]}';
        },
      ),
    );
    return SdkMigration(result, changes);
  }

  static Map<String, String> _pins(String dart) {
    final parts = dart.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    return pinsForDart(parts.first, parts.length > 1 ? parts[1] : 0);
  }

  /// The lowest version a constraint accepts.
  static String? _lower(String constraint) =>
      RegExp(r'\d+\.\d+(?:\.\d+)?').firstMatch(constraint)?[0];
}
