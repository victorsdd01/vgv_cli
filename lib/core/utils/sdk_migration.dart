import '../templates/dependency_versions.dart';
import 'material_ui.dart';
import 'version_checker.dart';

/// What a pubspec needs to work with another Flutter SDK.
///
/// It changes as little as possible: the new SDK accepts most of what the old
/// one did, and a bump nobody asked for can break the project's own code.
class SdkMigration {
  const SdkMigration(this.pubspec, this.changes, {this.materialUi});

  /// The migrated pubspec.
  final String pubspec;

  /// One line per change, ready to print.
  final List<String> changes;

  /// Whether the code has to move to `material_ui` (true) or back to Flutter's
  /// own Material (false). Null leaves it as it is.
  final bool? materialUi;

  /// The packages a project cannot keep across Dart 3.13, whoever made it:
  /// what freezed 3 generates does not compile there, and freezed 4 does not
  /// resolve before it.
  static const Set<String> _required = <String>{'freezed'};

  /// Migrates [pubspec] from [fromDart] to [toDart] (and [toFlutter], for an
  /// `environment: flutter:` constraint). With [vgvProject], every package the
  /// CLI pins differently for the two SDKs moves to the version verified with
  /// the new one, and the project moves to `material_ui` where Flutter
  /// deprecated its own Material. [usesCupertino] tells whether its code needs
  /// the Cupertino package too.
  factory SdkMigration.plan(
    String pubspec, {
    required String fromDart,
    required String toDart,
    required String toFlutter,
    bool vgvProject = false,
    bool usesCupertino = false,
  }) {
    final (major, minor) = _majorMinor(toDart);
    final hadMaterialUi = MaterialUi.usedIn(pubspec);
    // Once on the package a project stays, as long as the SDK can build it.
    final materialUi = !vgvProject
        ? hadMaterialUi
        : hadMaterialUi
            ? supportsMaterialUi(major, minor)
            : prefersMaterialUi(major, minor);
    final from = _pins(fromDart, hadMaterialUi);
    final to = _pins(toDart, materialUi);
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
        // The two Materials do not mix, so these move whatever their version.
        final material = materialUi != hadMaterialUi &&
            kMaterialUiVersions.containsKey(name);
        // Another major is the user's own choice, not the version vgv wrote.
        if (!material && current.split('.').first != _lower(oldPin)!.split('.').first) return m[0]!;
        final order = VersionChecker.compareVersions(current, _lower(newPin)!);
        if (!material && (upgrade ? order >= 0 : order <= 0)) return m[0]!;
        bumped = true;
        changes.add('$name $constraint → $newPin');
        return '${m[1]}${newPin.startsWith('^') ? newPin : '"$newPin"'}${m[5]}';
      },
    );

    if (materialUi && !hadMaterialUi) {
      for (final name in <String>[if (usesCupertino) 'cupertino_ui', 'material_ui']) {
        if (RegExp('^  $name:', multiLine: true).hasMatch(result)) continue;
        result = result.replaceFirst(RegExp(r'^dependencies:[ \t]*\n', multiLine: true),
            'dependencies:\n  $name: ${to[name]}\n');
        changes.add('$name ${to[name]} (Flutter moved Material to a package)');
      }
    } else if (!materialUi && hadMaterialUi) {
      result = result.replaceAll(
          RegExp(r'^  (?:material|cupertino)_ui:.*\n', multiLine: true), '');
      changes.add("material_ui → Flutter's own Material");
    }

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
    return SdkMigration(result, changes,
        materialUi: materialUi == hadMaterialUi ? null : materialUi);
  }

  static (int, int) _majorMinor(String dart) {
    final parts = dart.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    return (parts.first, parts.length > 1 ? parts[1] : 0);
  }

  static Map<String, String> _pins(String dart, bool materialUi) {
    final (major, minor) = _majorMinor(dart);
    return pinsForDart(major, minor, materialUi: materialUi);
  }

  /// The lowest version a constraint accepts.
  static String? _lower(String constraint) =>
      RegExp(r'\d+\.\d+(?:\.\d+)?').firstMatch(constraint)?[0];
}
