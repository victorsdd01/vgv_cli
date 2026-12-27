import 'dart:io';

import '../../core/utils/agent_rules_generator.dart';
import '../../core/utils/analysis_options_generator.dart';
import '../../core/utils/ci_generator.dart';
import '../../core/utils/fastlane_generator.dart';
import '../../core/utils/flavor_icon_generator.dart';
import '../../core/utils/lefthook_generator.dart';
import '../../core/utils/macos_entitlements.dart';
import '../../core/utils/material_ui.dart';
import '../../core/utils/polish_generators.dart';
import '../../core/utils/theme_seed_generator.dart';
import '../../core/utils/web_database_assets.dart';
import '../../domain/entities/project_config.dart';
import '../../domain/repositories/project_repository.dart';
import '../../core/utils/flutter_toolchain.dart';
import '../../core/utils/fvm_generator.dart';
import '../datasources/file_system_datasource.dart';
import '../datasources/flutter_command_datasource.dart';

/// Implementation of ProjectRepository
class ProjectRepositoryImpl implements ProjectRepository {
  final FileSystemDataSource _fileSystemDataSource;
  final FlutterCommandDataSource _flutterCommandDataSource;

  ProjectRepositoryImpl({
    required FileSystemDataSource fileSystemDataSource,
    required FlutterCommandDataSource flutterCommandDataSource,
    FlutterToolchain? toolchain,
  })  : _fileSystemDataSource = fileSystemDataSource,
        _flutterCommandDataSource = flutterCommandDataSource,
        _toolchain = toolchain ?? const FlutterToolchain.global();

  final FlutterToolchain _toolchain;

  @override
  Future<List<String>> createProject(ProjectConfig config) async {
    final warnings = <String>[];
    // Honor --output: generate inside the requested directory. All downstream
    // steps use paths relative to the current directory, so switching it here
    // places the whole project under the chosen output directory.
    final outputDir = config.outputDirectory;
    if (outputDir != null && outputDir.trim().isNotEmpty) {
      final dir = Directory(outputDir);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      Directory.current = dir;
    }

    await _flutterCommandDataSource.createFlutterProject(
      projectName: config.projectName,
      // Use the de-duplicated org so the bundle id isn't doubled
      // (e.g. com.test2 + test2 => com.test2, not com.test2.test2).
      organizationName: config.organizationForCreate,
      platforms: config.platforms,
      mobilePlatform: config.mobilePlatform,
      desktopPlatform: config.desktopPlatform,
      customDesktopPlatforms: config.customDesktopPlatforms,
    );

    // When running through FVM, pin the new project to the same SDK so every
    // later step (and the editor) uses that version instead of a global one.
    if (_toolchain.useFvm) {
      await const FvmGenerator()
          .pinSdk(config.projectName, version: _toolchain.version);
    }

    // Configure native flavors (Android product flavors + iOS build
    // configs/schemes) right after the native folders are generated.
    await _fileSystemDataSource.configureFlavors(config);

    const MacosEntitlements().allowNetwork(config.projectName);

    await _fileSystemDataSource.addDependencies(
      config.projectName, 
      StateManagementType.bloc, 
      true,
      true,
      true
    );

    await _fileSystemDataSource.createCleanArchitectureStructure(
      config.projectName, 
      StateManagementType.bloc,
      ArchitectureType.cleanArchitecture,
      includeGoRouter: true,
      includeFreezed: true,
    );

    await _fileSystemDataSource.createStateManagementTemplates(
      config.projectName, 
      StateManagementType.bloc,
      true
    );

    await _fileSystemDataSource.ensureCleanArchitectureFiles(config.projectName);

    if (config.includeLinterRules) {
      await _fileSystemDataSource.createLinterRules(config.projectName);
    }

    const AnalysisOptionsGenerator().generate(config.projectName);

    await _fileSystemDataSource.createBuildYaml(config.projectName);

    await _fileSystemDataSource.createVSCodeLaunchConfig(
      config.projectName,
      config.flavors,
      nativeFlavors: config.usesNativeFlavors,
    );

    await _fileSystemDataSource.createGitIgnore(config.projectName);

    // Editor + ignore rules for FVM go last: the steps above (re)write
    // .vscode/settings.json and .gitignore, so configuring earlier is lost.
    if (_toolchain.useFvm) {
      await const FvmGenerator().linkSdk(config.projectName);
      const FvmGenerator().configureEditor(config.projectName);
    }

    await _fileSystemDataSource.createInternationalization(config.projectName);

    await _fileSystemDataSource.createBarrelFiles(
      config.projectName, 
      StateManagementType.bloc, 
      true,
      true
    );

    // The templates are written for Flutter's own Material.
    if (MaterialUi.usedBy(config.projectName)) {
      const MaterialUi().rewrite(config.projectName, toPackage: true);
    }

    // IMPORTANTE: Primero instalar dependencias antes de generar código
    final pubError =
        await _flutterCommandDataSource.cleanBuildCache(config.projectName);
    if (pubError != null) {
      // Everything below needs the packages, so this is the one to fix first.
      warnings.add('Dependencies could not be resolved. Run: '
          '${_toolchain.hintPrefix}flutter pub get — $pubError');
    }

    // Generar archivos de localización (requiere intl_utils instalado)
    final l10nOk =
        await _flutterCommandDataSource.generateLocalizationFiles(config.projectName);
    if (!l10nOk) {
      warnings.add(
        'Localization generation failed. Run: dart run intl_utils:generate',
      );
    }

    // Generar archivos de Freezed y Drift (requiere build_runner instalado)
    final buildRunnerOk =
        await _flutterCommandDataSource.runBuildRunner(config.projectName);
    if (!buildRunnerOk) {
      warnings.add(
        'Code generation failed. Run: dart run build_runner build -d',
      );
    }

    // drift runs SQLite as WebAssembly in the browser: compile its worker and
    // fetch the sqlite3.wasm matching pubspec.lock (neither ships in a package).
    if (config.platforms.contains(PlatformType.web) &&
        !await WebDatabaseAssets(_toolchain).install(config.projectName)) {
      warnings.add(WebDatabaseAssets.manualStep);
    }

    // Setup CocoaPods for iOS/macOS platforms
    await _flutterCommandDataSource.setupCocoaPods(config.projectName, config.platforms);

    // Scaffold Fastlane (Gemfile + android/ios lanes + metadata + guide).
    await const FastlaneGenerator().generate(config);

    // Write AI-agent rules files (CLAUDE.md, .cursorrules, …) if requested.
    await const AgentRulesGenerator().generate(config);

    // Scaffold lefthook git hooks (format/analyze on commit) if requested.
    await const LefthookGenerator()
        .generate(config, commandPrefix: _toolchain.hintPrefix);

    // GitHub Actions. After Fastlane: the deploy workflow runs its lanes.
    if (config.includeCi) {
      await const CiGenerator().generate(
        config,
        flavors: config.flavors,
        strict: true,
        flutterVersion:
            await _toolchain.flutterVersion(workingDirectory: config.projectName),
      );
    }

    // Apply the brand seed color to the Material 3 theme, if chosen.
    await const ThemeSeedGenerator().generate(config);

    // Branding & platform polish (icon set → splash → desktop window).
    await const IconSetGenerator().generate(config);
    await const SplashGenerator().generate(config);
    await const DesktopWindowGenerator().generate(config);

    // These add pubspec dependencies after the initial `pub get`, so resolve
    // them now and generate what they configure.
    if (config.iconMasterPath != null ||
        config.includeSplash ||
        config.desktopWindow) {
      await _flutterCommandDataSource.pubGet(config.projectName);
    }
    if (config.iconMasterPath != null) {
      if (await _flutterCommandDataSource
          .dartRun(config.projectName, <String>['flutter_launcher_icons'])) {
        await const FlavorIconGenerator().refresh(
            projectName: config.projectName, flavors: config.flavors);
      } else {
        warnings.add('The launcher icons could not be generated. Run: '
            'vgv add icons --from assets/icon/app_icon.png --force');
      }
    }
    if (config.includeSplash &&
        !await _flutterCommandDataSource.dartRun(
            config.projectName, <String>['flutter_native_splash:create'])) {
      warnings.add('The splash screen could not be generated. Run: '
          '${_toolchain.hintPrefix}dart run flutter_native_splash:create');
    }

    // Last code step: the templates are not laid out for the project's own
    // formatter, and the lefthook pre-commit hook rejects unformatted files.
    await _flutterCommandDataSource.formatCode(config.projectName);

    // Initialize git unless the user opted out with --no-git.
    if (!config.skipGitInit) {
      await _flutterCommandDataSource.initializeGit(config.projectName);
    }

    return warnings;
  }

  @override
  Future<void> addStateManagement(String projectName, StateManagementType stateManagement) async {
    // This method is called when only state management is needed (no Go Router)
    // Add dependencies to pubspec.yaml
    await _fileSystemDataSource.addDependencies(projectName, stateManagement, false, false, false);

    // Create directory structure
    await _fileSystemDataSource.createCleanArchitectureStructure(projectName, stateManagement, ArchitectureType.cleanArchitecture);

    // Create state management templates
    await _fileSystemDataSource.createStateManagementTemplates(projectName, stateManagement, false);

    // Update main.dart
    await _fileSystemDataSource.updateMainFile(projectName, stateManagement, false, false, false);
  }

  @override
  Future<void> addGoRouter(String projectName) async {
    // This method is called when Go Router is added to an existing project
    // We need to get the current state management type from the project
    // For now, we'll assume it's none and let the main createProject handle the integration
    
    // Create Go Router templates
    await _fileSystemDataSource.createGoRouterTemplates(projectName);
  }

           @override
         Future<void> addCleanArchitecture(String projectName) async {
           // This method is called when Clean Architecture is added to an existing project
           // For now, we'll assume no state management when adding CA to existing project
           await _fileSystemDataSource.createCleanArchitectureStructure(projectName, StateManagementType.none, ArchitectureType.cleanArchitecture, includeFreezed: false);
         }

  @override
  Future<bool> isFlutterInstalled() async {
    return await _flutterCommandDataSource.isFlutterInstalled();
  }
} 