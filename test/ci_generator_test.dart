import 'dart:io';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/add_runner.dart';
import 'package:vgv_cli/core/utils/android_signing.dart';
import 'package:vgv_cli/core/utils/ci_generator.dart';
import 'package:vgv_cli/domain/entities/project_config.dart';
import 'package:yaml/yaml.dart';

const String ci = '.github/workflows/ci.yml';
const String deploy = '.github/workflows/deploy.yml';
const String setup = '.github/actions/setup-flutter/action.yml';
const String guide = 'ci-config.md';

/// What `flutter create` leaves in android/app/build.gradle.kts.
const String gradleKts = '''
plugins {
    id("com.android.application")
}

android {
    defaultConfig {
        applicationId = "com.acme.shop_app"
    }

<<FLAVORS>>    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}
''';

const String flavorsKts = '''
    productFlavors {
        create("dev") { applicationIdSuffix = ".dev" }
        create("prod") { }
    }

''';

late Directory root;

void write(String path, String content) => File(p.join(root.path, path))
  ..createSync(recursive: true)
  ..writeAsStringSync(content);

String read(String path) => File(p.join(root.path, path)).readAsStringSync();

bool exists(String path) => File(p.join(root.path, path)).existsSync();

/// Parses it, so a broken indentation fails the test.
YamlMap yaml(String path) => loadYaml(read(path)) as YamlMap;

Future<int> add(List<String> args) async {
  final original = Directory.current;
  Directory.current = root;
  try {
    return await AddRunner(
      logger: Logger(level: Level.quiet),
      interactive: false,
      runProcess: (_, __) async => 0,
      flutterVersion: () async => '3.47.5',
    ).run(args);
  } finally {
    Directory.current = original;
  }
}

void createProject({bool flavors = true, bool codegen = true}) {
  final tmp = Directory.systemTemp.createTempSync('vgv_ci_');
  addTearDown(() => tmp.deleteSync(recursive: true));
  root = Directory(p.join(tmp.path, 'shop_app'))..createSync();
  write('pubspec.yaml', '''
name: shop_app
dependencies:
  flutter:
    sdk: flutter
dev_dependencies:
${codegen ? '  build_runner: ^2.16.2\n  intl_utils: ^2.8.17\n' : ''}  flutter_test:
    sdk: flutter
''');
  write('android/app/build.gradle.kts',
      gradleKts.replaceFirst('<<FLAVORS>>', flavors ? flavorsKts : ''));
  write('ios/Runner.xcodeproj/project.pbxproj',
      'PRODUCT_BUNDLE_IDENTIFIER = com.acme.shopApp;\n');
  write('lib/main.dart', 'void main() {}\n');
  if (flavors) {
    write('lib/main_dev.dart', 'void main() {}\n');
    write('lib/main_production.dart', 'void main() {}\n');
  }
}

void main() {
  group('vgv add ci', () {
    test('without flavors: CI only, and builds without a flavor', () async {
      createProject(flavors: false);
      expect(await add(<String>['ci']), 0);
      expect(exists(deploy), isFalse);
      final jobs = yaml(ci)['jobs'] as YamlMap;
      expect(jobs.keys, <String>['check', 'android', 'ios']);
      expect(read(ci), contains('run: flutter build apk --debug\n'));
      expect(read(guide), contains('vgv add fastlane'));
    });

    test('with flavors, builds the first one from its entry point', () async {
      createProject();
      expect(await add(<String>['ci']), 0);
      expect(read(ci),
          contains('flutter build apk --debug --flavor dev -t lib/main_dev.dart'));
      expect(exists(deploy), isFalse, reason: 'there are no Fastlane lanes yet');
    });

    test('regenerates the git-ignored code only with the tools it has', () async {
      createProject();
      await add(<String>['ci']);
      expect(read(setup), contains('dart run intl_utils:generate'));
      expect(read(setup), contains('dart run build_runner build'));
      yaml(setup);

      createProject(codegen: false);
      await add(<String>['ci']);
      expect(read(setup), isNot(contains('Generate code')));
      yaml(setup);
    });

    test('Flutter version: .fvmrc when it is a version, else the local one', () async {
      createProject();
      write('.fvmrc', '{"flutter": "3.44.8"}');
      await add(<String>['ci']);
      expect(read(setup), contains('flutter-version-file: .fvmrc'));

      createProject();
      // flutter-action cannot resolve a channel name in .fvmrc.
      write('.fvmrc', '{"flutter": "stable"}');
      await add(<String>['ci']);
      expect(read(setup), contains('flutter-version: "3.47.5"'));
    });

    test('with Fastlane: deploy per flavor, tags release production', () async {
      createProject();
      expect(await add(<String>['fastlane']), 0);
      expect(await add(<String>['ci']), 0);

      final workflow = yaml(deploy);
      final inputs = ((workflow['on'] as YamlMap)['workflow_dispatch']
          as YamlMap)['inputs'] as YamlMap;
      expect((inputs['flavor'] as YamlMap)['options'], <String>['dev', 'prod']);
      expect((workflow['env'] as YamlMap)['FLAVOR'],
          r"${{ inputs.flavor || 'prod' }}");
      expect((workflow['jobs'] as YamlMap).keys, <String>['android', 'ios']);
      expect(read(deploy), contains('prod) target="lib/main_production.dart" ;;'));

      // Each secret the workflow uses is documented, and the lanes exist.
      final secrets = RegExp(r'secrets\.(\w+)').allMatches(read(deploy)).map((m) => m[1]!).toSet();
      for (final secret in secrets) {
        expect(read(guide), contains('gh secret set $secret'), reason: secret);
      }
      final androidLanes = read('android/fastlane/Fastfile');
      expect(androidLanes, contains('lane :deploy_dev'));
      expect(androidLanes, contains('lane :deploy_prod'));
      final iosLanes = read('ios/fastlane/Fastfile');
      expect(iosLanes, contains('"dev" => "com.acme.shopApp.dev"'));
      for (final variable in <String>['ASC_KEY_ID', 'IOS_CERTIFICATE_PATH', 'IOS_TEAM_ID']) {
        expect(iosLanes, contains('ENV["$variable"]'));
        expect(read(deploy), contains('$variable:'));
      }
    });

    test('strict for new projects, tolerant with existing ones', () async {
      createProject();
      await add(<String>['ci']);
      expect(read(ci), contains('run: flutter analyze --no-fatal-infos'));
      expect(read(ci), isNot(contains('dart format')));

      createProject();
      await const CiGenerator().generate(
        ProjectConfig(
          projectName: root.path,
          organizationName: 'com.acme',
          stateManagement: StateManagementType.bloc,
          architecture: ArchitectureType.cleanArchitecture,
        ),
        flavors: const <Flavor>[Flavor.dev],
        strict: true,
      );
      yaml(ci);
      expect(read(ci), contains('run: flutter analyze\n'));
      expect(read(ci), contains('dart format --output=none --set-exit-if-changed'));
    });

    test('re-run: refuses when complete, adds deploy once Fastlane exists', () async {
      createProject();
      await add(<String>['ci']);
      File(p.join(root.path, ci)).writeAsStringSync('# mine\n');
      expect(await add(<String>['ci']), 1);

      await add(<String>['fastlane']);
      expect(await add(<String>['ci']), 0);
      expect(exists(deploy), isTrue);
      expect(read(guide), contains('ANDROID_KEYSTORE_BASE64'),
          reason: 'the guide follows the new deploy workflow');
      expect(read(ci), '# mine\n', reason: 'edited files are kept');

      expect(await add(<String>['ci', '--force']), 0);
      expect(read(ci), isNot('# mine\n'));
    });
  });

  group('AndroidSigning', () {
    test('release signs with key.properties, falling back to debug', () {
      createProject();
      expect(const AndroidSigning().configure(root.path),
          AndroidSigningResult.configured);
      final gradle = read('android/app/build.gradle.kts');
      expect(gradle, startsWith('import java.util.Properties\n'));
      expect(gradle, contains('signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")'));
      expect(gradle, isNot(contains('TODO: Add your own signing')));
      expect('{'.allMatches(gradle).length, '}'.allMatches(gradle).length);

      expect(const AndroidSigning().configure(root.path),
          AndroidSigningResult.alreadyConfigured);
      expect(read('android/app/build.gradle.kts'), gradle);
    });

    test('Groovy build.gradle', () {
      createProject();
      File(p.join(root.path, 'android/app/build.gradle.kts')).deleteSync();
      write('android/app/build.gradle', '''
plugins {
    id "com.android.application"
}

android {
    buildTypes {
        release {
            signingConfig signingConfigs.debug
        }
    }
}
''');
      expect(const AndroidSigning().configure(root.path),
          AndroidSigningResult.configured);
      final gradle = read('android/app/build.gradle');
      expect(gradle, contains('signingConfig = signingConfigs.findByName("release") ?: signingConfigs.debug'));
      expect(gradle, contains('def keystoreProperties = new Properties()'));
    });

    test('leaves an unknown setup untouched', () {
      createProject();
      write('android/app/build.gradle.kts', 'android {\n}\n');
      expect(const AndroidSigning().configure(root.path),
          AndroidSigningResult.unsupported);
      expect(read('android/app/build.gradle.kts'), 'android {\n}\n');
    });
  });
}
