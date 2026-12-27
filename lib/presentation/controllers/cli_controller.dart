import 'dart:io';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import '../../core/utils/flutter_toolchain.dart';
import '../../core/utils/flutter_versions.dart';
import '../../core/utils/paths.dart';
import '../../core/utils/vgv_config.dart';
import '../../domain/entities/project_config.dart';
import '../../domain/repositories/project_repository.dart';

class CliController {
  final ProjectRepository _projectRepository;
  final Logger _logger;

  /// Which Flutter versions can be used, and how to get one.
  final FlutterVersions _versions;

  /// The Flutter version used when none is chosen.
  final Future<String?> Function() _currentFlutter;

  /// The repository that creates projects with a given Flutter version.
  final ProjectRepository Function(String version)? _repositoryFor;

  CliController(
    this._projectRepository, {
    Logger? logger,
    FlutterVersions? versions,
    Future<String?> Function()? currentFlutter,
    ProjectRepository Function(String version)? repositoryFor,
  })  : _logger = logger ?? Logger(),
        _versions = versions ?? FlutterVersions(),
        _currentFlutter = currentFlutter ?? (() async => null),
        _repositoryFor = repositoryFor;

  /// Returns the process exit code: 0 on success or user cancel, 1 on error.
  ///
  /// What the flags and [presets] already answer is not asked (it can still be
  /// changed from the summary).
  Future<int> runInteractiveMode({
    String? organization,
    String? outputDir,
    bool noGit = false,
    List<Flavor>? flavors,
    bool? fastlane,
    bool? ci,
    PlatformSelection? platforms,
    String? flutterVersion,
    VgvConfig presets = const VgvConfig(),
  }) async {
    _printWelcomeMessage();

    var projectName = _getProjectName();
    var org = _getOrganization(projectName, organization);
    var platformTypes =
        platforms != null ? _usePlatforms(platforms) : _getPlatforms();
    var flutter = flutterVersion ?? await _getFlutterVersion();
    // If flavors were passed via --flavors, honor them and skip the prompt.
    var selectedFlavors = flavors ?? _getFlavors();
    // --fastlane answers the prompt (for mobile projects, where it applies).
    var includeFastlane = fastlane != null && platformTypes.contains(PlatformType.mobile)
        ? fastlane
        : _getFastlaneChoice(platformTypes);
    var includeCi = ci ?? _getCiChoice(withDeploy: includeFastlane);
    var includeLefthook = presets.lefthook ?? _getLefthookChoice();
    var seedColorHex = presets.seedColorHex ?? _getSeedColor();
    var iconMasterPath = _iconPreset(presets) ?? _getIconMaster();
    var includeSplash = presets.splash ?? _getSplashChoice();
    var desktopWindow =
        presets.window != null && platformTypes.contains(PlatformType.desktop)
            ? presets.window!
            : _getDesktopWindowChoice(platformTypes);
    var aiAgents = presets.agents ?? _getAiAgents();
    var includeLinterRules = presets.linter ?? _getLinterRulesChoice();

    ProjectConfig buildConfig() => ProjectConfig(
          projectName: projectName,
          organizationName: org,
          platforms: platformTypes,
          stateManagement: StateManagementType.bloc,
          architecture: ArchitectureType.cleanArchitecture,
          includeGoRouter: true,
          includeLinterRules: includeLinterRules,
          includeFreezed: true,
          mobilePlatform: _selectedMobilePlatform,
          desktopPlatform: _selectedDesktopPlatforms != null
              ? DesktopPlatform.custom
              : DesktopPlatform.all,
          customDesktopPlatforms: _selectedDesktopPlatforms,
          outputDirectory: outputDir,
          skipGitInit: noGit,
          flavors: selectedFlavors,
          includeFastlane: includeFastlane,
          includeLefthook: includeLefthook,
          includeCi: includeCi,
          seedColorHex: seedColorHex,
          iconMasterPath: iconMasterPath,
          includeSplash: includeSplash,
          desktopWindow: desktopWindow,
          flutterVersion: flutter,
          aiAgents: aiAgents,
        );

    // Review loop: create, change any field, or cancel.
    while (true) {
      _printConfigurationSummary(buildConfig());
      final action = _selectOne(
        '${lightCyan.wrap('?')} Ready?',
        <String>['Create it', 'Change something', 'Cancel'],
      );
      if (action == 0) {
        return await _createProject(buildConfig()) ? 0 : 1;
      }
      if (action == 2) {
        _printCancelledMessage();
        return 0;
      }

      const fields = <String>[
        'Project name', 'Organization', 'Platforms', 'Flavors', 'Fastlane',
        'Lefthook', 'Brand color', 'App icon', 'Splash', 'Desktop window',
        'AI agents', 'Linter rules', 'GitHub Actions', 'Flutter version', '← Back',
      ];
      final f = _selectOne('${lightCyan.wrap('?')} What do you want to change?', fields);
      switch (f) {
        case 0:
          projectName = _getProjectName();
        case 1:
          org = _getOrganization(projectName, null);
        case 2:
          platformTypes = _getPlatforms();
        case 3:
          selectedFlavors = _getFlavors();
        case 4:
          includeFastlane = _getFastlaneChoice(platformTypes);
        case 5:
          includeLefthook = _getLefthookChoice();
        case 6:
          seedColorHex = _getSeedColor();
        case 7:
          iconMasterPath = _getIconMaster();
        case 8:
          includeSplash = _getSplashChoice();
        case 9:
          desktopWindow = _getDesktopWindowChoice(platformTypes);
        case 10:
          aiAgents = _getAiAgents();
        case 11:
          includeLinterRules = _getLinterRulesChoice();
        case 12:
          includeCi = _getCiChoice(withDeploy: includeFastlane);
        case 13:
          flutter = await _getFlutterVersion();
        default:
          break; // ← Back: just re-show the summary
      }
    }
  }

  /// Returns the process exit code: 0 on success or user cancel, 1 on error.
  ///
  /// Without a terminal there is nobody to answer the confirmation prompt, so
  /// an explicit `-n <name>` proceeds as if `-q` had been passed.
  Future<int> runWithFlags({
    String? projectName,
    String? organization,
    String? outputDir,
    bool noGit = false,
    bool quickMode = false,
    List<Flavor>? flavors,
    bool fastlane = false,
    bool ci = false,
    PlatformSelection? platforms,
    String? flutterVersion,
    VgvConfig presets = const VgvConfig(),
  }) async {
    _printWelcomeMessage();

    // Get or validate project name
    String finalProjectName;
    if (projectName != null && projectName.isNotEmpty) {
      final problem = ProjectConfig.projectNameProblem(projectName);
      if (problem != null) {
        _logger.err('Invalid project name: $projectName');
        _logger.info(styleDim.wrap('  $problem'));
        return 1;
      }
      finalProjectName = projectName;
    } else if (quickMode) {
      // In quick mode without name, ask for it
      finalProjectName = _getProjectName();
    } else {
      _logger.err('Project name is required.');
      _logger.info(styleDim.wrap('  Use: vgv -n <name>'));
      return 1;
    }

    // Get or use default organization based on project name
    String finalOrganization;
    if (organization != null && organization.isNotEmpty) {
      final problem = ProjectConfig.organizationProblem(organization);
      if (problem != null) {
        _logger.err('Invalid organization: $organization');
        _logger.info(styleDim.wrap('  $problem'));
        return 1;
      }
      finalOrganization = organization;
    } else {
      finalOrganization = 'com.$finalProjectName';
    }

    final platformTypes =
        _usePlatforms(platforms ?? PlatformSelection.defaults);

    final config = ProjectConfig(
      projectName: finalProjectName,
      organizationName: finalOrganization,
      platforms: platformTypes,
      stateManagement: StateManagementType.bloc,
      architecture: ArchitectureType.cleanArchitecture,
      includeGoRouter: true,
      includeLinterRules: presets.linter ?? false,
      includeFreezed: true,
      mobilePlatform: _selectedMobilePlatform,
      desktopPlatform: DesktopPlatform.custom,
      customDesktopPlatforms: _selectedDesktopPlatforms,
      outputDirectory: outputDir,
      skipGitInit: noGit,
      flavors: flavors ?? const [Flavor.dev, Flavor.staging, Flavor.production],
      includeFastlane: fastlane && platformTypes.contains(PlatformType.mobile),
      includeCi: ci,
      includeLefthook: presets.lefthook ?? false,
      seedColorHex: presets.seedColorHex,
      iconMasterPath: _iconPreset(presets),
      includeSplash: presets.splash ?? false,
      desktopWindow: (presets.window ?? false) &&
          platformTypes.contains(PlatformType.desktop),
      flutterVersion: flutterVersion,
      aiAgents: presets.agents ?? const <AiAgent>[],
    );

    _printConfigurationSummary(config);

    if (quickMode || !hasTerminal || _confirmConfiguration()) {
      return await _createProject(config) ? 0 : 1;
    }
    _printCancelledMessage();
    return 0;
  }

  /// Records the concrete platforms of [selection] and returns their types.
  List<PlatformType> _usePlatforms(PlatformSelection selection) {
    _selectedMobilePlatform = selection.mobilePlatform;
    _selectedDesktopPlatforms = selection.desktopPlatforms;
    return selection.types;
  }

  /// The preset icon as an absolute path: the CWD changes with `--output`.
  String? _iconPreset(VgvConfig presets) => presets.icon == null
      ? null
      : File(expandHome(presets.icon!)).absolute.path;

  /// Whether prompts can be shown (mason_logger needs both ends on a TTY).
  static bool get hasTerminal => stdin.hasTerminal && stdout.hasTerminal;

  void _printWelcomeMessage() {
    String banner(String line) => styleBold.wrap(lightMagenta.wrap(line)!)!;
    _logger
      ..info('')
      ..info(banner('  ██╗   ██╗ ██████╗ ██╗   ██╗'))
      ..info(banner('  ██║   ██║██╔════╝ ██║   ██║'))
      ..info(banner('  ██║   ██║██║  ███╗██║   ██║'))
      ..info(banner('  ╚██╗ ██╔╝██║   ██║╚██╗ ██╔╝'))
      ..info(banner('   ╚████╔╝ ╚██████╔╝ ╚████╔╝ '))
      ..info(banner('    ╚═══╝   ╚═════╝   ╚═══╝  '))
      ..info('')
      ..info(styleDim.wrap('  The Ultimate Flutter Project Generator'))
      ..info('');
  }

  String _getProjectName() {
    while (true) {
      final name = _logger.prompt('${lightCyan.wrap('?')} Project name');

      if (name.isEmpty) {
        _logger.err('Project name cannot be empty.');
        continue;
      }

      final problem = ProjectConfig.projectNameProblem(name);
      if (problem != null) {
        _logger.err(problem);
        _logger.info(styleDim.wrap('  Example: my_awesome_app, flutter_app, todo_list'));
        continue;
      }

      return name;
    }
  }

  String _getOrganization(String projectName, [String? provided]) {
    // If --org was passed and is valid, use it as the default (the user can
    // still confirm or change it); otherwise fall back to com.<projectName>.
    final defaultOrg =
        (provided != null && ProjectConfig.isValidOrganizationName(provided))
            ? provided
            : 'com.$projectName';

    while (true) {
      final org = _logger.prompt(
        '${lightCyan.wrap('?')} Organization',
        defaultValue: defaultOrg,
      );

      if (org.isEmpty) {
        return defaultOrg;
      }

      final problem = ProjectConfig.organizationProblem(org);
      if (problem != null) {
        _logger.err(problem);
        _logger.info(styleDim.wrap('  Example: com.example, dev.mycompany'));
        continue;
      }

      return org;
    }
  }

  // Store custom selections for use in config
  MobilePlatform _selectedMobilePlatform = MobilePlatform.both;
  CustomDesktopPlatforms? _selectedDesktopPlatforms;

  /// How many terminal rows [lines] take: one wider than the terminal wraps,
  /// and redrawing has to move up by rows, not by lines (80 columns is the
  /// default width of macOS's Terminal).
  static int _rows(Iterable<String> lines) {
    final columns = stdout.hasTerminal ? stdout.terminalColumns : 0;
    return lines.fold(0, (rows, line) {
      final width = line.replaceAll(RegExp('\x1B\\[[0-9;]*m'), '').length;
      return rows +
          (columns <= 0 || width <= columns ? 1 : (width / columns).ceil());
    });
  }

  /// Single-choice selector with arrow keys, drawn with **relative** cursor
  /// movement (works in macOS Terminal.app, unlike mason_logger's chooseOne
  /// which relies on save/restore cursor and stacks). Falls back to a numbered
  /// prompt when there's no TTY. Returns the chosen index.
  int _selectOne(String message, List<String> options, {int initialIndex = 0}) {
    if (!stdin.hasTerminal) {
      _logger.info(message);
      for (var i = 0; i < options.length; i++) {
        _logger.info('  ${i + 1}) ${options[i]}');
      }
      final answer =
          _logger.prompt('  #:', defaultValue: '${initialIndex + 1}').trim();
      final n = int.tryParse(answer);
      return (n != null && n >= 1 && n <= options.length)
          ? n - 1
          : initialIndex;
    }

    var index = initialIndex;
    final count = options.length;
    // `❯ ◉  ` in front of every option.
    final rows = _rows(<String>[message, ...options.map((o) => '     $o')]);

    void draw(bool first) {
      if (!first) stdout.write('\x1B[${rows}A'); // up to the message line
      stdout.write('\x1B[0J'); // clear from here to end of screen
      stdout.writeln(message);
      for (var i = 0; i < count; i++) {
        final selected = i == index;
        final pointer = selected ? green.wrap('❯')! : ' ';
        final box = selected ? lightCyan.wrap('◉')! : '◯';
        final label =
            selected ? lightCyan.wrap(options[i])! : options[i];
        stdout.writeln('$pointer $box  $label');
      }
    }

    stdout.write('\x1B[?25l'); // hide cursor
    stdin
      ..echoMode = false
      ..lineMode = false;
    draw(true);
    try {
      var done = false;
      while (!done) {
        final b = stdin.readByteSync();
        if (b == -1) break;
        if (b == 0x1b) {
          // Escape sequence: ESC [ A|B for arrow up/down.
          if (stdin.readByteSync() == 0x5b) {
            final c = stdin.readByteSync();
            if (c == 0x41) {
              index = (index - 1 + count) % count;
            } else if (c == 0x42) {
              index = (index + 1) % count;
            }
          }
          draw(false);
        } else if (b == 0x0a || b == 0x0d) {
          // Enter → collapse the list to a single summary line.
          stdout
            ..write('\x1B[${rows}A')
            ..write('\x1B[0J')
            ..writeln('$message ${styleDim.wrap(lightCyan.wrap(options[index])!)!}');
          done = true;
        } else if (b == 0x6b) {
          index = (index - 1 + count) % count;
          draw(false);
        } else if (b == 0x6a) {
          index = (index + 1) % count;
          draw(false);
        }
      }
    } finally {
      stdin
        ..lineMode = true
        ..echoMode = true;
      stdout.write('\x1B[?25h'); // show cursor
    }
    return index;
  }

  /// Multi-choice selector (arrows/j/k to move, space to toggle, enter to
  /// confirm), drawn with relative cursor movement so it doesn't stack in
  /// macOS Terminal.app (mason_logger's chooseAny does). Numbered fallback with
  /// no TTY. Returns the selected indices in ascending order.
  List<int> _selectMany(String message, List<String> options, {Set<int>? initial}) {
    final selected = <int>{...?initial};
    if (!stdin.hasTerminal) {
      _logger.info(message);
      for (var i = 0; i < options.length; i++) {
        _logger.info('  ${i + 1}) ${selected.contains(i) ? '◉' : '◯'} ${options[i]}');
      }
      final def = (selected.toList()..sort()).map((i) => i + 1).join(',');
      final answer =
          _logger.prompt('  # (comma-separated):', defaultValue: def).trim();
      final out = <int>{};
      for (final tok in answer.split(',')) {
        final n = int.tryParse(tok.trim());
        if (n != null && n >= 1 && n <= options.length) out.add(n - 1);
      }
      return out.toList()..sort();
    }

    var cursor = 0;
    final count = options.length;
    final rows = _rows(<String>[message, ...options.map((o) => '     $o')]);

    void draw(bool first) {
      if (!first) stdout.write('\x1B[${rows}A');
      stdout.write('\x1B[0J');
      stdout.writeln(message);
      for (var i = 0; i < count; i++) {
        final isCur = i == cursor;
        final box = selected.contains(i) ? lightCyan.wrap('◉')! : '◯';
        final pointer = isCur ? green.wrap('❯')! : ' ';
        final label = isCur ? lightCyan.wrap(options[i])! : options[i];
        stdout.writeln('$pointer $box  $label');
      }
    }

    stdout.write('\x1B[?25l');
    stdin
      ..echoMode = false
      ..lineMode = false;
    draw(true);
    try {
      var done = false;
      while (!done) {
        final b = stdin.readByteSync();
        if (b == -1) break;
        if (b == 0x1b) {
          if (stdin.readByteSync() == 0x5b) {
            final c = stdin.readByteSync();
            if (c == 0x41) {
              cursor = (cursor - 1 + count) % count;
            } else if (c == 0x42) {
              cursor = (cursor + 1) % count;
            }
          }
          draw(false);
        } else if (b == 0x20) {
          selected.contains(cursor) ? selected.remove(cursor) : selected.add(cursor);
          draw(false);
        } else if (b == 0x0a || b == 0x0d) {
          final chosen = (selected.toList()..sort()).map((i) => options[i]).join(', ');
          stdout
            ..write('\x1B[${rows}A')
            ..write('\x1B[0J')
            ..writeln('$message ${styleDim.wrap(lightCyan.wrap(chosen.isEmpty ? '(none)' : chosen)!)!}');
          done = true;
        } else if (b == 0x6b) {
          cursor = (cursor - 1 + count) % count;
          draw(false);
        } else if (b == 0x6a) {
          cursor = (cursor + 1) % count;
          draw(false);
        }
      }
    } finally {
      stdin
        ..lineMode = true
        ..echoMode = true;
      stdout.write('\x1B[?25h');
    }
    return selected.toList()..sort();
  }

  List<PlatformType> _getPlatforms() {
    const platformOptions = [
      'Mobile Only (Android & iOS)',
      'Web Only',
      'Desktop Only (Windows, macOS, Linux)',
      'Mobile + Web',
      'Mobile + Desktop',
      'Web + Desktop',
      'All Platforms',
      'Custom Selection',
    ];

    final selection = _selectOne(
      '${lightCyan.wrap('?')} Select platforms',
      platformOptions,
    );

    // Reset custom selections
    _selectedMobilePlatform = MobilePlatform.both;
    _selectedDesktopPlatforms = null;

    switch (selection) {
      case 0:
        return [PlatformType.mobile];
      case 1:
        return [PlatformType.web];
      case 2:
        return [PlatformType.desktop];
      case 3:
        return [PlatformType.mobile, PlatformType.web];
      case 4:
        return [PlatformType.mobile, PlatformType.desktop];
      case 5:
        return [PlatformType.web, PlatformType.desktop];
      case 6:
        return [PlatformType.mobile, PlatformType.web, PlatformType.desktop];
      case 7:
        return _getCustomPlatformSelection();
      default:
        return [PlatformType.mobile];
    }
  }

  List<PlatformType> _getCustomPlatformSelection() {
    const android = 'Android';
    const ios = 'iOS';
    const web = 'Web';
    const windows = 'Windows';
    const macos = 'macOS';
    const linux = 'Linux';
    const platformOptions = [android, ios, web, windows, macos, linux];

    final idx = _selectMany(
      '${lightCyan.wrap('?')} Select platforms '
      '${styleDim.wrap('(space to toggle, enter to confirm)')}',
      platformOptions,
      initial: {0, 1}, // Android, iOS
    );
    final selections = idx.map((i) => platformOptions[i]).toList();

    final platforms = <PlatformType>[];

    // Track specific mobile platforms
    final hasAndroid = selections.contains(android);
    final hasIOS = selections.contains(ios);

    if (hasAndroid || hasIOS) {
      platforms.add(PlatformType.mobile);
      if (hasAndroid && hasIOS) {
        _selectedMobilePlatform = MobilePlatform.both;
      } else if (hasAndroid) {
        _selectedMobilePlatform = MobilePlatform.android;
      } else {
        _selectedMobilePlatform = MobilePlatform.ios;
      }
    }

    // Track web
    if (selections.contains(web)) {
      platforms.add(PlatformType.web);
    }

    // Track specific desktop platforms
    final hasWindows = selections.contains(windows);
    final hasMacOS = selections.contains(macos);
    final hasLinux = selections.contains(linux);

    if (hasWindows || hasMacOS || hasLinux) {
      platforms.add(PlatformType.desktop);
      _selectedDesktopPlatforms = CustomDesktopPlatforms(
        windows: hasWindows,
        macos: hasMacOS,
        linux: hasLinux,
      );
    }

    if (platforms.isEmpty) {
      _logger.warn('No platforms selected. Defaulting to Mobile.');
      platforms.add(PlatformType.mobile);
      _selectedMobilePlatform = MobilePlatform.both;
    }

    return platforms;
  }

  /// Offers the installed Flutter versions and the latest one. Null keeps the
  /// current one. Only asked with FVM: without it there is nothing to choose.
  Future<String?> _getFlutterVersion() async {
    if (!await _versions.hasFvm) return null;
    final current = await _currentFlutter();
    final installed = await _versions.installed();
    final releases = await _versions.stable();
    final others = <String>[
      for (final r in installed)
        if (r.version != current) r.version,
    ];
    final latest = releases.isEmpty ? null : releases.first.version;
    final download = latest != null && latest != current && !others.contains(latest);
    if (others.isEmpty && !download) return null;

    String unverified(String version) =>
        FlutterVersions.isVerified(version) ? '' : ', not verified with vgv yet';
    final choice = _selectOne(
      '${lightCyan.wrap('?')} Flutter version',
      <String>[
        current == null ? 'The one on your PATH' : '$current (current)',
        for (final version in others) '$version (installed${unverified(version)})',
        if (download) '$latest (latest, downloads a few GB${unverified(latest)})',
      ],
    );
    return choice == 0 ? null : <String>[...others, if (download) latest][choice - 1];
  }

  List<Flavor> _getFlavors() {
    final idx = _selectMany(
      '${lightCyan.wrap('?')} Which flavors do you want to generate? '
      '${styleDim.wrap('(space to toggle, enter to confirm)')}',
      Flavor.values.map((f) => f.displayName).toList(),
      initial: {for (var i = 0; i < Flavor.values.length; i++) i},
    );
    final selected = idx.map((i) => Flavor.values[i]).toSet();

    if (selected.isEmpty) {
      _logger.warn(
        'No flavors selected. Defaulting to all (dev, staging, production).',
      );
      return const [Flavor.dev, Flavor.staging, Flavor.production];
    }

    // Preserve canonical order (dev, staging, production).
    return Flavor.values.where(selected.contains).toList();
  }

  bool _getLinterRulesChoice() {
    return _logger.confirm(
      '${lightCyan.wrap('?')} Include custom linter rules?',
      defaultValue: false,
    );
  }

  /// Only offered for mobile projects (Fastlane targets Play Store / App Store).
  bool _getFastlaneChoice(List<PlatformType> platforms) {
    if (!platforms.contains(PlatformType.mobile)) return false;
    return _logger.confirm(
      '${lightCyan.wrap('?')} Configure Fastlane (Play Store / App Store deploy)?',
      defaultValue: false,
    );
  }

  /// GitHub Actions: CI always; the deploy workflow comes with Fastlane.
  bool _getCiChoice({required bool withDeploy}) {
    final what = withDeploy
        ? 'analyze, test and build on every PR, deploy with Fastlane'
        : 'analyze, test and build on every PR';
    return _logger.confirm(
      '${lightCyan.wrap('?')} Add GitHub Actions ($what)?',
      defaultValue: false,
    );
  }

  /// Asks for an optional brand (seed) color for the Material 3 theme.
  /// Returns a 6-digit hex (no #) or null to keep the default.
  String? _getSeedColor() {
    final useCustom = _logger.confirm(
      '${lightCyan.wrap('?')} Set a brand (seed) color for the theme?',
      defaultValue: false,
    );
    if (!useCustom) return null;
    final re = RegExp(r'^[0-9A-Fa-f]{6}$');
    while (true) {
      final input = _logger
          .prompt('${lightCyan.wrap('?')} Brand color hex (e.g. 4B60AA):',
              defaultValue: '2196F3')
          .replaceAll('#', '')
          .trim();
      if (re.hasMatch(input)) return input.toUpperCase();
      _logger.err('  Enter a 6-digit hex like 4B60AA.');
    }
  }

  /// Asks for an optional 1024×1024 master app icon. Returns an absolute path
  /// (resolved now, before the CWD changes) or null.
  String? _getIconMaster() {
    final useIcon = _logger.confirm(
      '${lightCyan.wrap('?')} Generate app icons from a 1024×1024 master image?',
      defaultValue: false,
    );
    if (!useIcon) return null;
    while (true) {
      final input = _logger
          .prompt('${lightCyan.wrap('?')} Path to the master icon (.png):')
          .trim();
      if (input.isEmpty) return null;
      final file = File(expandHome(input));
      if (file.existsSync()) return file.absolute.path;
      _logger.err('  File not found: $input');
    }
  }

  /// Asks whether to configure a native splash screen.
  bool _getSplashChoice() {
    return _logger.confirm(
      '${lightCyan.wrap('?')} Configure a native splash screen (flutter_native_splash)?',
      defaultValue: false,
    );
  }

  /// Asks whether to set a desktop window min-size + title (desktop only).
  bool _getDesktopWindowChoice(List<PlatformType> platforms) {
    if (!platforms.contains(PlatformType.desktop)) return false;
    return _logger.confirm(
      '${lightCyan.wrap('?')} Set a desktop window min-size + title (window_manager)?',
      defaultValue: true,
    );
  }

  /// Asks whether to scaffold lefthook git hooks (format/analyze on commit,
  /// tests on push). Platform-agnostic.
  bool _getLefthookChoice() {
    return _logger.confirm(
      '${lightCyan.wrap('?')} Add lefthook git hooks (format/analyze on commit, tests on push)?',
      defaultValue: false,
    );
  }

  /// Asks whether the user works with an AI agent and, if so, which ones to
  /// generate a project-conventions rules file for.
  List<AiAgent> _getAiAgents() {
    final usesAgent = _logger.confirm(
      '${lightCyan.wrap('?')} Do you use an AI coding agent (Claude, Cursor, Gemini…)?',
      defaultValue: false,
    );
    if (!usesAgent) return const [];

    final idx = _selectMany(
      '${lightCyan.wrap('?')} Generate a project-rules file for which agents? '
      '${styleDim.wrap('(space to toggle, enter to confirm)')}',
      AiAgent.values.map((a) => a.displayName).toList(),
      initial: {AiAgent.values.indexOf(AiAgent.claude)},
    );
    final selected = idx.map((i) => AiAgent.values[i]).toSet();
    return AiAgent.values.where(selected.contains).toList();
  }

  void _printConfigurationSummary(ProjectConfig config) {
    String label(String text) => styleDim.wrap(text)!;
    String value(String text) => lightGreen.wrap(text)!;

    _logger
      ..info('')
      ..info(styleBold.wrap(cyan.wrap('  Configuration Summary')))
      ..info(styleDim.wrap('  ─────────────────────────────────────────'))
      ..info('')
      ..info('  ${label('Project:')}       ${value(config.projectName)}')
      ..info('  ${label('Organization:')}  ${value(config.organizationName)}')
      ..info('  ${label('Platforms:')}     ${value(_formatPlatforms(config.platforms))}')
      ..info('  ${label('State:')}         ${value('BLoC')}')
      ..info('  ${label('Navigation:')}    ${value('Go Router')}')
      ..info('  ${label('Architecture:')}  ${value('Clean Architecture')}')
      ..info('  ${label('Code Gen:')}      ${value('Freezed')}')
      ..info('  ${label('Flavors:')}       ${value(config.flavors.map((f) => f.displayName).join(', '))}');
    if (config.flutterVersion != null) {
      _logger.info('  ${label('Flutter:')}       ${value('${config.flutterVersion} (pinned with FVM)')}');
    }
    if (config.includeLinterRules) {
      _logger.info('  ${label('Linter:')}        ${value('Custom Rules')}');
    }
    if (config.includeFastlane) {
      _logger.info('  ${label('Fastlane:')}      ${value('Play Store / App Store')}');
    }
    if (config.includeCi) {
      _logger.info('  ${label('CI/CD:')}         ${value(config.includeFastlane && config.usesNativeFlavors ? 'GitHub Actions (CI + deploy)' : 'GitHub Actions (CI)')}');
    }
    if (config.includeLefthook) {
      _logger.info('  ${label('Lefthook:')}      ${value('pre-commit / pre-push hooks')}');
    }
    if (config.seedColorHex != null) {
      _logger.info('  ${label('Brand color:')}   ${value('#${config.seedColorHex}')}');
    }
    if (config.iconMasterPath != null) {
      _logger.info('  ${label('App icons:')}     ${value('from master image')}');
    }
    if (config.includeSplash) {
      _logger.info('  ${label('Splash:')}        ${value('native splash screen')}');
    }
    if (config.desktopWindow) {
      _logger.info('  ${label('Desktop:')}       ${value('window min-size + title')}');
    }
    if (config.aiAgents.isNotEmpty) {
      _logger.info('  ${label('AI rules:')}      ${value(config.aiAgents.map((a) => a.name).join(', '))}');
    }

    // Without a mobile target a flavor is only an entry point: the app has one
    // id, whatever flavor it runs.
    if (!config.usesNativeFlavors) {
      if (config.flutterPlatforms.contains('macos')) {
        _logger
          ..info('')
          ..info('  ${label('macOS ID:')}      ${value(config.appleBaseBundleId)}');
      }
      _logger.info('');
      return;
    }

    // Bundle ID preview: the entered id is production; others derive a suffix.
    // iOS ids cannot contain `_`, so flutter camelCases the name there.
    final baseId = config.baseBundleId;
    final appleId = config.appleBaseBundleId;
    final showIos = config.includesIos && appleId != baseId;
    _logger
      ..info('')
      ..info('  ${label('Bundle IDs')}');
    for (final flavor in config.flavors) {
      final name = flavor.displayName.padRight(12);
      final ios = showIos
          ? '  ${styleDim.wrap('iOS:')} ${value(flavor.bundleId(appleId))}'
          : '';
      _logger.info(
          '    ${styleDim.wrap(name)} ${value(flavor.bundleId(baseId))}$ios');
    }
    _logger.info('');
  }

  String _formatPlatforms(List<PlatformType> platforms) {
    final names = <String>[];

    for (final p in platforms) {
      switch (p) {
        case PlatformType.mobile:
          if (_selectedMobilePlatform == MobilePlatform.both) {
            names.add('Android, iOS');
          } else if (_selectedMobilePlatform == MobilePlatform.android) {
            names.add('Android');
          } else {
            names.add('iOS');
          }
        case PlatformType.web:
          names.add('Web');
        case PlatformType.desktop:
          if (_selectedDesktopPlatforms != null) {
            final desktopNames = <String>[];
            if (_selectedDesktopPlatforms!.windows) desktopNames.add('Windows');
            if (_selectedDesktopPlatforms!.macos) desktopNames.add('macOS');
            if (_selectedDesktopPlatforms!.linux) desktopNames.add('Linux');
            names.add(desktopNames.join(', '));
          } else {
            names.add('Windows, macOS, Linux');
          }
      }
    }

    return names.join(', ');
  }

  bool _confirmConfiguration() {
    return _logger.confirm(
      '${lightCyan.wrap('?')} Create project with this configuration?',
      defaultValue: true,
    );
  }

  /// Returns whether the project was created.
  Future<bool> _createProject(ProjectConfig config) async {
    _logger.info('');

    final version = config.flutterVersion;
    if (version != null && !await _versions.isInstalled(version)) {
      _logger.info('  Flutter $version is not installed yet. '
          'FVM downloads it now (a few GB).');
      if (!await _versions.install(version)) {
        _logger
          ..err('FVM could not install Flutter $version.')
          ..info(styleDim.wrap('  Nothing was created. Check your connection and disk space.'));
        return false;
      }
      _logger.info('');
    }
    final repository = version == null || _repositoryFor == null
        ? _projectRepository
        : _repositoryFor(version);

    if (!await repository.isFlutterInstalled()) {
      _logger
        ..err('Flutter is not installed or not on your PATH.')
        ..info(styleDim.wrap('  Install Flutter, verify with `flutter doctor`, then retry.'));
      return false;
    }

    final progress = _logger.progress('Creating Flutter project...');

    try {
      final warnings = await repository.createProject(config);
      progress.complete(
        warnings.isEmpty
            ? 'Project created successfully'
            : 'Project created with ${warnings.length} warning(s)',
      );

      final firstFlavor = config.flavors.first;
      final native = config.usesNativeFlavors;
      // createProject left us in the output directory. In a pinned project the
      // global `flutter` would re-resolve the packages against another SDK.
      final fvm = FlutterToolchain.hasFvmMarker(config.projectName) ? 'fvm ' : '';
      final projectPath = config.outputDirectory == null
          ? config.projectName
          : p.join(config.outputDirectory!, config.projectName);
      String runCmd(Flavor f) => native
          ? '${fvm}flutter run --flavor ${f.flavorName} -t lib/main_${f.entryPoint}.dart'
          : '${fvm}flutter run -t lib/main_${f.entryPoint}.dart';
      _logger
        ..info('')
        ..info(styleBold.wrap(green.wrap('  Done!')))
        ..info('')
        ..info(styleDim.wrap('  Next steps:'))
        ..info('    cd ${projectPath.contains(' ') ? '"$projectPath"' : projectPath}')
        ..info('    ${runCmd(firstFlavor)}')
        ..info('')
        ..info(styleDim.wrap('  Run flavors:'));
      for (final flavor in config.flavors) {
        _logger.info(
          '    ${runCmd(flavor)}  ${styleDim.wrap('# ${flavor.displayName}')}',
        );
      }
      _logger.info('');

      if (config.includeFastlane) {
        await _reportFastlaneTooling(projectPath);
      }

      if (config.includeCi) {
        _logger
          ..info(styleDim.wrap('  GitHub Actions (see ci-config.md):'))
          ..info('    CI runs on the first push to GitHub.');
        if (config.includeFastlane && config.usesNativeFlavors) {
          _logger.info('    Deploy needs the store secrets listed in ci-config.md.');
        }
        _logger.info('');
      }

      if (config.includeLefthook) {
        await _reportLefthookTooling();
      }

      if (warnings.isNotEmpty) {
        _logger.warn('Some post-generation steps need your attention:');
        for (final warning in warnings) {
          _logger.info('    - $warning');
        }
        _logger.info(styleDim.wrap('  The project was created; finish these steps manually.'));
        _logger.info('');
      }
      return true;
    } catch (e) {
      progress.fail('Failed to create project');
      _logger
        ..err('  Error creating project:')
        ..err('  $e')
        ..info('')
        ..info(styleDim.wrap('  Troubleshooting:'))
        ..info('    - Check your Flutter installation')
        ..info('    - Ensure you have write permissions')
        ..info('    - Try running: flutter doctor')
        ..info('');
      return false;
    }
  }

  /// Detects lefthook and prints how to enable the hooks.
  Future<void> _reportLefthookTooling() async {
    var installed = false;
    try {
      final result = await Process.run('which', ['lefthook'], runInShell: true);
      installed = result.exitCode == 0;
    } catch (_) {
      installed = false;
    }

    _logger.info(styleDim.wrap('  Lefthook (git hooks — see lefthook.yml):'));
    if (installed) {
      _logger
        ..info('    ${green.wrap('✓')} lefthook installed — enable it from the project root:')
        ..info('      ${lightCyan.wrap('lefthook install')}');
    } else {
      _logger
        ..info('    ${yellow.wrap('•')} lefthook not found. Install then enable:')
        ..info('      ${lightCyan.wrap('brew install lefthook')}  ${styleDim.wrap('# or: dart pub global activate lefthook')}')
        ..info('      ${lightCyan.wrap('lefthook install')}');
    }
    _logger.info('');
  }

  /// Detects the Fastlane toolchain and prints a concise status + next steps.
  Future<void> _reportFastlaneTooling(String projectName) async {
    Future<bool> has(String cmd) async {
      try {
        final result = await Process.run('which', [cmd], runInShell: true);
        return result.exitCode == 0;
      } catch (_) {
        return false;
      }
    }

    final ruby = await has('ruby');
    final bundler = await has('bundle');
    final brew = await has('brew');
    String mark(bool ok) => ok ? green.wrap('✓')! : yellow.wrap('•')!;

    _logger
      ..info(styleDim.wrap('  Fastlane (see fastlane-config.md for full setup):'))
      ..info('    ${mark(ruby)} ruby${ruby ? '' : '     ${styleDim.wrap('(macOS ships Ruby; otherwise brew install ruby)')}'}')
      ..info('    ${mark(bundler)} bundler${bundler ? '' : '  ${styleDim.wrap('(gem install bundler)')}'}');

    if (!ruby && !brew) {
      _logger.info(
        '    ${yellow.wrap('!')} No Ruby or Homebrew found — install Homebrew, then `brew install ruby` '
        '${styleDim.wrap('(needs your admin password; the CLI won\'t do it for you)')}',
      );
    }

    _logger
      ..info('')
      ..info('    ${styleDim.wrap('Then:')} cd $projectName && ${lightCyan.wrap('bundle install')}')
      ..info('    ${styleDim.wrap('Deploy:')} cd android && ${lightCyan.wrap('bundle exec fastlane deploy_dev')}')
      ..info('');
  }

  void _printCancelledMessage() {
    _logger
      ..info('')
      ..warn('Project creation cancelled.')
      ..info(styleDim.wrap('  Run vgv again when ready.'))
      ..info('');
  }
}
