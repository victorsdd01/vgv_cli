import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../domain/entities/project_config.dart';

/// User presets loaded from a global `~/.vgvrc` and/or a project-local
/// `vgv.yaml`. Precedence (highest first): CLI flags > `vgv.yaml` > `~/.vgvrc`.
/// Every choice of the interactive mode can be preset, so `vgv -q -n my_app`
/// creates a project the way you always do. Values that cannot be used end up
/// in [warnings] instead of being dropped in silence.
class VgvConfig {
  const VgvConfig({
    this.organization,
    this.output,
    this.flavors,
    this.git,
    this.fvm,
    this.flutter,
    this.bricksUrl,
    this.bricksRef,
    this.platforms,
    this.fastlane,
    this.ci,
    this.lefthook,
    this.linter,
    this.splash,
    this.window,
    this.agents,
    this.seedColorHex,
    this.icon,
    this.warnings = const <String>[],
  });

  final String? organization;
  final String? output;
  final List<Flavor>? flavors;
  final bool? git;

  /// Force FVM on/off. When null the CLI auto-detects an FVM-pinned project.
  final bool? fvm;

  /// Flutter version for new projects (`3.47.5`, `3.47` or `stable`).
  final String? flutter;

  /// Default git repository for `vgv gen brick`.
  final String? bricksUrl;

  /// Default branch/ref for [bricksUrl].
  final String? bricksRef;

  /// Platforms to create.
  final PlatformSelection? platforms;

  /// Optional pieces of the project; null when the file says nothing.
  final bool? fastlane;
  final bool? ci;
  final bool? lefthook;
  final bool? linter;
  final bool? splash;
  final bool? window;

  /// AI agents to write a rules file for.
  final List<AiAgent>? agents;

  /// Brand color, 6 uppercase hex digits without `#`.
  final String? seedColorHex;

  /// Path of the master app icon.
  final String? icon;

  /// What could not be understood in the file(s), ready to print.
  final List<String> warnings;

  static String get _home =>
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      '';

  /// Reads `bricks: { url:, ref: }`; missing/odd shapes are ignored.
  static String? _brick(Map<dynamic, dynamic> doc, String key) {
    final bricks = doc['bricks'];
    if (bricks is! Map) return null;
    final value = bricks[key];
    return value is String && value.trim().isNotEmpty ? value.trim() : null;
  }

  /// Global config path (`~/.vgvrc`).
  static String get globalPath => p.join(_home, '.vgvrc');

  /// Project config path (`./vgv.yaml`).
  static const String projectPath = 'vgv.yaml';

  /// Loads and merges the global then project config. Missing/invalid files
  /// are treated as empty (never throws).
  static VgvConfig load() {
    final g = _fromFile(globalPath);
    final proj = _fromFile(projectPath);
    return VgvConfig(
      organization: proj.organization ?? g.organization,
      output: proj.output ?? g.output,
      flavors: proj.flavors ?? g.flavors,
      git: proj.git ?? g.git,
      fvm: proj.fvm ?? g.fvm,
      flutter: proj.flutter ?? g.flutter,
      bricksUrl: proj.bricksUrl ?? g.bricksUrl,
      bricksRef: proj.bricksRef ?? g.bricksRef,
      platforms: proj.platforms ?? g.platforms,
      fastlane: proj.fastlane ?? g.fastlane,
      ci: proj.ci ?? g.ci,
      lefthook: proj.lefthook ?? g.lefthook,
      linter: proj.linter ?? g.linter,
      splash: proj.splash ?? g.splash,
      window: proj.window ?? g.window,
      agents: proj.agents ?? g.agents,
      seedColorHex: proj.seedColorHex ?? g.seedColorHex,
      icon: proj.icon ?? g.icon,
      warnings: <String>[
        for (final w in g.warnings) '$globalPath: $w',
        for (final w in proj.warnings) '$projectPath: $w',
      ],
    );
  }

  static VgvConfig _fromFile(String path) {
    final file = File(path);
    if (!file.existsSync()) return const VgvConfig();
    return fromYamlString(file.readAsStringSync());
  }

  static const Set<String> _keys = <String>{
    'org', 'organization', 'output', 'flavors', 'git', 'fvm', 'flutter',
    'bricks',
    'platforms', 'fastlane', 'ci', 'lefthook', 'linter', 'splash', 'window',
    'agents', 'seed', 'icon',
  };

  /// Parses a YAML string into a [VgvConfig]. Never throws — malformed or
  /// non-map documents yield an empty config, with a warning.
  static VgvConfig fromYamlString(String content) {
    final Object? doc;
    try {
      doc = loadYaml(content);
    } on YamlException catch (e) {
      final line = e.span == null ? '' : ' (line ${e.span!.start.line + 1})';
      return VgvConfig(warnings: <String>[
        'not valid YAML, so it was ignored$line: ${e.message}',
      ]);
    }
    if (doc == null) return const VgvConfig(); // empty or only comments
    if (doc is! Map) {
      return const VgvConfig(warnings: <String>['ignored: it is not a map of settings']);
    }

    final map = doc;
    final warnings = <String>[
      for (final key in map.keys)
        if (!_keys.contains(key)) 'unknown setting "$key"',
    ];
    bool? flag(String key) {
      final value = map[key];
      if (value == null || value is bool) return value as bool?;
      warnings.add('"$key" must be true or false, not "$value"');
      return null;
    }

    List<T>? list<T>(String key, T? Function(String) parse) {
      final tokens = _tokens(map[key]);
      final out = <T>[];
      for (final token in tokens) {
        final value = parse(token);
        value == null
            ? warnings.add('unknown value "$token" in "$key"')
            : out.add(value);
      }
      return out.isEmpty ? null : out.toSet().toList();
    }

    PlatformSelection? platforms;
    final platformTokens = _tokens(map['platforms']);
    if (platformTokens.isNotEmpty) {
      try {
        platforms = PlatformSelection.parse(platformTokens);
      } on FormatException catch (e) {
        warnings.add(e.message);
      }
    }

    // YAML reads an all-digits color as a number, losing leading zeros.
    final rawSeed = map['seed'];
    final seed = rawSeed?.toString().replaceAll('#', '').padLeft(6, '0');
    final validSeed = seed != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(seed);
    if (seed != null && !validSeed) {
      warnings.add('"seed" must be a hex color like 4B60AA, not "$rawSeed"');
    }

    // Unquoted, YAML reads 3.50 as the number 3.5: another version.
    final rawFlutter = map['flutter'];
    if (rawFlutter is num) {
      warnings.add('"flutter" must be a full version like 3.47.5, "3.47" in '
          'quotes, or stable, not $rawFlutter');
    }

    final flavors = list('flavors', Flavor.tryParse)?.toSet();
    return VgvConfig(
      organization: (map['org'] ?? map['organization'])?.toString(),
      output: map['output']?.toString(),
      flavors: flavors == null
          ? null
          : Flavor.values.where(flavors.contains).toList(),
      git: flag('git'),
      fvm: flag('fvm'),
      flutter: rawFlutter is num ? null : rawFlutter?.toString(),
      bricksUrl: _brick(map, 'url'),
      bricksRef: _brick(map, 'ref'),
      platforms: platforms,
      fastlane: flag('fastlane'),
      ci: flag('ci'),
      lefthook: flag('lefthook'),
      linter: flag('linter'),
      splash: flag('splash'),
      window: flag('window'),
      agents: list('agents', AiAgent.tryParse),
      seedColorHex: validSeed ? seed.toUpperCase() : null,
      icon: map['icon']?.toString(),
      warnings: warnings,
    );
  }

  /// A YAML list, or a comma-separated string.
  static List<String> _tokens(Object? value) => (value is Iterable
          ? value.map((e) => e.toString())
          : value == null
              ? const <String>[]
              : value.toString().split(','))
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList();

  /// A commented starter config.
  static const String template = '''# vgv CLI presets.
# CLI flags always override these values.
# Precedence: flags > ./vgv.yaml > ~/.vgvrc

# Default organization / bundle-id base for new projects.
org: com.mycompany

# Default output directory (where projects are created).
# output: ~/projects

# Default flavors to generate (any of: dev, staging, prod).
flavors: [dev, staging, prod]

# Platforms to create: android, ios, web, windows, macos, linux
# (or the groups mobile, desktop, all).
# platforms: [android, ios, web]

# Initialize a git repo after creating the project (true/false).
git: true

# Optional pieces. Whatever is set here is not asked in the interactive mode,
# and `vgv -q -n my_app` includes it.
# fastlane: true             # Play Store / App Store lanes per flavor
# ci: true                   # GitHub Actions
# lefthook: true             # format + analyze on commit, tests on push
# linter: true               # stricter lint rules
# splash: true               # native splash screen
# window: true               # desktop window min size + title
# agents: [claude, cursor]   # copilot, gemini, windsurf, agents
# seed: "4B60AA"             # brand color
# icon: ~/brand/icon.png     # 1024x1024 master icon

# Run Flutter/Dart through FVM. Omit to auto-detect (uses FVM when the project
# is pinned with .fvmrc/.fvm and `fvm` is installed).
# fvm: true

# Flutter version for new projects, pinned with FVM: 3.47.5, "3.47" or stable.
# flutter: stable

# Your own Mason bricks, used by `vgv gen brick`.
# bricks:
#   url: https://github.com/you/your_bricks
#   ref: main
''';

  /// Writes the starter template to the global or project path (does not
  /// overwrite an existing file unless [force]). Returns the target file.
  static File writeTemplate({required bool global, bool force = false}) {
    final path = global ? globalPath : projectPath;
    final file = File(path);
    if (file.existsSync() && !force) return file;
    file.writeAsStringSync(template);
    return file;
  }
}
