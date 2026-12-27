import 'dart:io';

import 'package:path/path.dart' as p;

import '../../domain/entities/project_config.dart';
import 'android_signing.dart';
import 'flutter_toolchain.dart';

/// What [CiGenerator.generate] did, so callers can report it.
class CiResult {
  const CiResult({
    required this.written,
    required this.kept,
    required this.deploy,
    required this.signing,
    required this.outdatedIosFastfile,
  });

  /// Project-relative files written.
  final List<String> written;

  /// Files that already existed and were left alone.
  final List<String> kept;

  /// Whether the deploy workflow applies (the project has Fastlane + flavors).
  final bool deploy;

  /// Outcome of the release-signing setup; null when it was not attempted.
  final AndroidSigningResult? signing;

  /// The iOS Fastfile predates per-flavor lanes with CI signing, so the
  /// TestFlight job cannot work until it is regenerated.
  final bool outdatedIosFastfile;
}

/// Scaffolds GitHub Actions for a Flutter project:
///
/// * a composite action that installs Flutter and regenerates code — generated
///   files are git-ignored, so a clean checkout does not compile without it;
/// * `ci.yml`: analyze, test and build on every pull request and push;
/// * `deploy.yml`: per-flavor store deploys through the project's Fastlane
///   lanes, only when the project has Fastlane and flavors;
/// * `ci-config.md`: the secrets to create and how.
class CiGenerator {
  const CiGenerator();

  static const String ciPath = '.github/workflows/ci.yml';
  static const String deployPath = '.github/workflows/deploy.yml';
  static const String setupPath = '.github/actions/setup-flutter/action.yml';
  static const String guidePath = 'ci-config.md';

  /// The files are written under `<projectName>/`. Existing ones are kept
  /// unless [force]. [flavors] is what the project really has (empty for a
  /// project without flavors). [flutterVersion] is pinned in the workflows
  /// when the project has no `.fvmrc`. [strict] also fails CI on analyzer
  /// infos and unformatted code: right for a project vgv just created, which
  /// starts clean, but it would break most existing ones from the first run.
  Future<CiResult> generate(
    ProjectConfig config, {
    required List<Flavor> flavors,
    String? flutterVersion,
    bool strict = false,
    bool force = false,
  }) async {
    final root = config.projectName;
    bool exists(String path) =>
        FileSystemEntity.typeSync(p.join(root, path)) != FileSystemEntityType.notFound;

    final platforms = config.flutterPlatforms;
    final android = platforms.contains('android');
    final ios = platforms.contains('ios');
    final androidLanes = android && exists('android/fastlane/Fastfile');
    final iosLanes = ios && exists('ios/fastlane/Fastfile');
    final deploy = flavors.isNotEmpty && (androidLanes || iosLanes);

    final files = <String, String>{
      setupPath: _setupAction(root, flutterVersion),
      ciPath: _ci(root, flavors,
          strict: strict, android: android, ios: ios, web: platforms.contains('web')),
      if (deploy)
        deployPath: _deploy(root, flavors, android: androidLanes, ios: iosLanes),
      guidePath: _guide(flavors, deploy: deploy, android: androidLanes, ios: iosLanes),
    };

    final written = <String>[];
    final kept = <String>[];
    for (final entry in files.entries) {
      // The guide documents deploy.yml, so it follows it when that is new.
      final stale = entry.key == guidePath && written.contains(deployPath);
      if (exists(entry.key) && !force && !stale) {
        kept.add(entry.key);
        continue;
      }
      File(p.join(root, entry.key))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(entry.value);
      written.add(entry.key);
    }
    return CiResult(
      written: written,
      kept: kept,
      deploy: deploy,
      signing: androidLanes ? const AndroidSigning().configure(root) : null,
      outdatedIosFastfile: iosLanes &&
          !File(p.join(root, 'ios/fastlane/Fastfile'))
              .readAsStringSync()
              .contains('sign_on_ci'),
    );
  }

  // ---- composite action -------------------------------------------------

  String _setupAction(String root, String? flutterVersion) {
    // flutter-action reads .fvmrc itself, but only understands a version
    // number there (not a channel name such as "stable").
    final pinned = FlutterToolchain.pinnedVersion(root);
    final isVersion = RegExp(r'^\d+\.\d+');
    final String version;
    if (pinned != null &&
        isVersion.hasMatch(pinned) &&
        File(p.join(root, '.fvmrc')).existsSync()) {
      version = '        flutter-version-file: .fvmrc\n';
    } else {
      final fixed = pinned != null && isVersion.hasMatch(pinned) ? pinned : flutterVersion;
      version = fixed == null
          ? ''
          : '        flutter-version: "$fixed" # keep in sync with your local Flutter\n';
    }

    final pubspec = File(p.join(root, 'pubspec.yaml'));
    final source = pubspec.existsSync() ? pubspec.readAsStringSync() : '';
    bool uses(String package) =>
        RegExp('^  $package:', multiLine: true).hasMatch(source);
    final codegen = <String>[
      if (uses('intl_utils')) 'dart run intl_utils:generate',
      if (uses('build_runner'))
        'dart run build_runner build --delete-conflicting-outputs',
    ];

    return '''
# Shared by ci.yml and deploy.yml: installs Flutter, gets the packages and
# regenerates the code that is not committed.
name: Set up Flutter
description: Install Flutter, get packages and generate code

runs:
  using: composite
  steps:
    - name: Install Flutter
      uses: subosito/flutter-action@v2
      with:
        channel: stable
$version        cache: true

    - name: Get packages
      shell: bash
      run: flutter pub get
${codegen.isEmpty ? '' : '''

    - name: Generate code
      shell: bash
      run: |
${codegen.map((c) => '        $c\n').join()}'''}''';
  }

  // ---- ci.yml -----------------------------------------------------------

  String _ci(
    String root,
    List<Flavor> flavors, {
    required bool strict,
    required bool android,
    required bool ios,
    required bool web,
  }) {
    // The first flavor is the least production-like one (dev, staging, prod).
    final flavor = flavors.isEmpty ? null : flavors.first;
    final flavorArg = flavor == null ? '' : ' --flavor ${flavor.flavorName}';
    final target = _targetArg(root, flavor);

    final buffer = StringBuffer(r'''
# Checks every pull request and every push to the main branches.
name: CI

on:
  pull_request:
  push:
    branches: [main, master, develop]
  workflow_dispatch:

# A new push cancels the previous run of the same branch.
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

permissions:
  contents: read

jobs:
  check:
    name: Analyze and test
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v7
      - uses: ./.github/actions/setup-flutter

<<ANALYZE>>

      - name: Test
        if: hashFiles('test/**/*_test.dart') != ''
        run: flutter test
'''
        .replaceFirst('<<ANALYZE>>\n', strict ? r'''
      # Only committed files: generated code is not formatted by hand.
      - name: Check format
        run: git ls-files -z '*.dart' | xargs -0 dart format --output=none --set-exit-if-changed

      - name: Analyze
        run: flutter analyze
''' : r'''
      # Errors and warnings fail the build; infos are only printed. Drop the
      # flag once `flutter analyze` is fully clean.
      - name: Analyze
        run: flutter analyze --no-fatal-infos
'''));

    if (android) {
      buffer.write('''

  android:
    name: Build Android
    needs: check
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-java@v6
        with:
          distribution: temurin
          java-version: "17"
          cache: gradle
      - uses: ./.github/actions/setup-flutter

      - name: Build APK
        run: flutter build apk --debug$flavorArg$target

      - uses: actions/upload-artifact@v7
        with:
          name: android-apk
          path: build/app/outputs/flutter-apk/*.apk
          retention-days: 7
''');
    }
    if (web) {
      buffer.write('''

  web:
    name: Build web
    needs: check
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v7
      - uses: ./.github/actions/setup-flutter

      - name: Build web
        run: flutter build web$target
''');
    }
    if (ios) {
      buffer.write('''

  ios:
    name: Build iOS
    needs: check
    # macOS minutes count 10x on private repositories, so pull requests skip
    # this job. Remove the condition to build iOS on them too.
    if: github.event_name != 'pull_request'
    runs-on: macos-latest
    timeout-minutes: 45
    steps:
      - uses: actions/checkout@v7
      - uses: ./.github/actions/setup-flutter

      - name: Build for the simulator
        run: flutter build ios --simulator --debug$flavorArg$target
''');
    }
    return buffer.toString();
  }

  // ---- deploy.yml -------------------------------------------------------

  static const List<String> _androidSecrets = <String>[
    'ANDROID_KEYSTORE_BASE64',
    'ANDROID_KEYSTORE_PASSWORD',
    'ANDROID_KEY_ALIAS',
    'ANDROID_KEY_PASSWORD',
    'PLAY_SERVICE_ACCOUNT_JSON',
  ];

  static const List<String> _iosSecrets = <String>[
    'IOS_CERTIFICATE_BASE64',
    'IOS_CERTIFICATE_PASSWORD',
    'IOS_TEAM_ID',
    'ASC_KEY_ID',
    'ASC_ISSUER_ID',
    'ASC_KEY_CONTENT',
  ];

  String _deploy(
    String root,
    List<Flavor> flavors, {
    required bool android,
    required bool ios,
  }) {
    final release = _releaseFlavor(flavors).flavorName;
    final buffer = StringBuffer(r'''
# Deploys to the stores through the project's Fastlane lanes.
#
#   Push a tag (v1.2.3)      deploys <<RELEASE>>, with 1.2.3 as the version name
#   Actions > Deploy > Run   any flavor, any store
#
# Needs repository secrets: see ci-config.md.
name: Deploy

on:
  push:
    tags: ["v*"]
  workflow_dispatch:
    inputs:
      flavor:
        description: Flavor to deploy
        type: choice
        options: [<<FLAVORS>>]
        default: <<FIRST>>
<<PLATFORM_INPUT>>
# Never two deploys of the same flavor at once, and never cancel one halfway.
concurrency:
  group: deploy-${{ inputs.flavor || '<<RELEASE>>' }}
  cancel-in-progress: false

permissions:
  contents: read

env:
  FLAVOR: ${{ inputs.flavor || '<<RELEASE>>' }}
  # The stores reject a build number they have already seen. If the app is
  # already published, set the repository variable BUILD_NUMBER_OFFSET to its
  # latest build number.
  BUILD_NUMBER_OFFSET: ${{ vars.BUILD_NUMBER_OFFSET || '0' }}

jobs:
'''
        .replaceAll('<<RELEASE>>', release)
        .replaceAll('<<FLAVORS>>', flavors.map((f) => f.flavorName).join(', '))
        .replaceAll('<<FIRST>>', flavors.first.flavorName)
        .replaceAll('<<PLATFORM_INPUT>>', android && ios ? '''
      platform:
        description: Store to deploy to
        type: choice
        options: [both, android, ios]
        default: both
''' : ''));

    // Shared by both jobs: the entry point of the flavor and the version args.
    final cases = StringBuffer();
    for (final flavor in flavors) {
      final entry = _entryPoint(root, flavor);
      if (entry == null) continue;
      cases.writeln('            ${flavor.flavorName}) target="$entry" ;;');
    }
    final resolve = r'''
      - name: Resolve entry point and version
        run: |
          target="lib/main.dart"
<<CASES>>          args="--flavor $FLAVOR -t $target"
          args="$args --build-number $((GITHUB_RUN_NUMBER + BUILD_NUMBER_OFFSET))"
          if [[ "$GITHUB_REF" =~ ^refs/tags/v([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
            args="$args --build-name ${BASH_REMATCH[1]}"
          fi
          echo "BUILD_ARGS=$args" >> "$GITHUB_ENV"
'''
        .replaceAll(
            '<<CASES>>',
            cases.isEmpty
                ? ''
                : '          case "\$FLAVOR" in\n$cases          esac\n');

    String condition(String platform) => android && ios
        ? "    if: github.event_name == 'push' || inputs.platform == 'both' || inputs.platform == '$platform'\n"
        : '';

    // Fails before the (slow) build, naming what is missing.
    String checkSecrets(List<String> names) => '''
      - name: Check secrets
        env:
${names.map((n) => '          $n: \${{ secrets.$n }}\n').join()}        run: |
          missing=()
          for name in ${names.join(' ')}; do
            [ -n "\${!name}" ] || missing+=("\$name")
          done
          if [ \${#missing[@]} -gt 0 ]; then
            echo "::error::Missing secrets: \${missing[*]} (see ci-config.md)"
            exit 1
          fi
''';

    if (android) {
      buffer.write(r'''
  android:
    name: Play Store
<<IF>>    runs-on: ubuntu-latest
    timeout-minutes: 45
    environment: ${{ inputs.flavor || '<<RELEASE>>' }}
    steps:
<<CHECK>>
      - uses: actions/checkout@v7
      - uses: actions/setup-java@v6
        with:
          distribution: temurin
          java-version: "17"
          cache: gradle
      - uses: ./.github/actions/setup-flutter
      - uses: ruby/setup-ruby@v1
        with:
          ruby-version: "3.3"
          bundler-cache: true

<<RESOLVE>>
      - name: Set up signing and the Play service account
        env:
          KEYSTORE_BASE64: ${{ secrets.ANDROID_KEYSTORE_BASE64 }}
          KEYSTORE_PASSWORD: ${{ secrets.ANDROID_KEYSTORE_PASSWORD }}
          KEY_ALIAS: ${{ secrets.ANDROID_KEY_ALIAS }}
          KEY_PASSWORD: ${{ secrets.ANDROID_KEY_PASSWORD }}
          SERVICE_ACCOUNT: ${{ secrets.PLAY_SERVICE_ACCOUNT_JSON }}
        run: |
          printf '%s' "$KEYSTORE_BASE64" | base64 --decode > "$RUNNER_TEMP/upload.jks"
          # .properties files treat a backslash as an escape character.
          {
            echo "storeFile=$RUNNER_TEMP/upload.jks"
            echo "storePassword=${KEYSTORE_PASSWORD//\\/\\\\}"
            echo "keyAlias=${KEY_ALIAS//\\/\\\\}"
            echo "keyPassword=${KEY_PASSWORD//\\/\\\\}"
          } > android/key.properties
          printf '%s' "$SERVICE_ACCOUNT" > android/google-play-service-account.json

      - name: Build app bundle
        run: flutter build appbundle --release $BUILD_ARGS

      - name: Deploy
        working-directory: android
        run: bundle exec fastlane "deploy_$FLAVOR"
'''
          .replaceAll('<<IF>>', condition('android'))
          .replaceAll('<<RELEASE>>', release)
          .replaceAll('<<CHECK>>', checkSecrets(_androidSecrets))
          .replaceAll('<<RESOLVE>>', resolve));
    }
    if (ios) {
      if (android) buffer.writeln();
      buffer.write(r'''
  ios:
    name: TestFlight
<<IF>>    runs-on: macos-latest
    timeout-minutes: 60
    environment: ${{ inputs.flavor || '<<RELEASE>>' }}
    steps:
<<CHECK>>
      - uses: actions/checkout@v7
      - uses: ./.github/actions/setup-flutter
      - uses: ruby/setup-ruby@v1
        with:
          ruby-version: "3.3"
          bundler-cache: true

<<RESOLVE>>
      # Writes the flavor, version and pods/packages setup into the Xcode
      # project; Fastlane then signs, archives and uploads it.
      - name: Configure the Xcode project
        run: flutter build ios --config-only --release --no-codesign $BUILD_ARGS

      - name: Sign, archive and upload
        working-directory: ios
        env:
          CERTIFICATE_BASE64: ${{ secrets.IOS_CERTIFICATE_BASE64 }}
          IOS_CERTIFICATE_PATH: ${{ runner.temp }}/distribution.p12
          IOS_CERTIFICATE_PASSWORD: ${{ secrets.IOS_CERTIFICATE_PASSWORD }}
          IOS_TEAM_ID: ${{ secrets.IOS_TEAM_ID }}
          ASC_KEY_ID: ${{ secrets.ASC_KEY_ID }}
          ASC_ISSUER_ID: ${{ secrets.ASC_ISSUER_ID }}
          ASC_KEY_CONTENT: ${{ secrets.ASC_KEY_CONTENT }}
        run: |
          printf '%s' "$CERTIFICATE_BASE64" | base64 --decode > "$IOS_CERTIFICATE_PATH"
          bundle exec fastlane beta "flavor:$FLAVOR"
'''
          .replaceAll('<<IF>>', condition('ios'))
          .replaceAll('<<RELEASE>>', release)
          .replaceAll('<<CHECK>>', checkSecrets(_iosSecrets))
          .replaceAll('<<RESOLVE>>', resolve));
    }
    return buffer.toString();
  }

  // ---- guide ------------------------------------------------------------

  String _guide(
    List<Flavor> flavors, {
    required bool deploy,
    required bool android,
    required bool ios,
  }) {
    final buffer = StringBuffer('''
# CI/CD with GitHub Actions

## CI (`$ciPath`)

Runs on every pull request and on pushes to `main`, `master` and `develop`:
regenerates the git-ignored code, then analyze, tests and builds. It needs no
secrets.

- The Flutter version lives in `$setupPath`
  (or in `.fvmrc`, when the project has one).
- iOS builds are skipped on pull requests: macOS minutes count 10x on private
  repositories.
- A git-ignored file the build needs (`google-services.json`, `.env`…) does not
  exist on CI. Store it as a secret and write it in a step before the build.
''');
    if (!deploy) {
      buffer.write('''

## Deploy

Not set up: it runs the Fastlane lanes of each flavor. Add them and then the
workflow:

```bash
vgv add flavors    # if the project has none
vgv add fastlane
vgv add ci
```
''');
      return buffer.toString();
    }

    final release = _releaseFlavor(flavors).flavorName;
    buffer.write('''

## Deploy (`$deployPath`)

| Trigger | What it deploys |
|---|---|
| Push a tag such as `v1.2.3` | `$release`, with version name `1.2.3` |
| Actions → Deploy → Run workflow | The flavor${android && ios ? ' and store' : ''} you choose |

Each flavor deploys through a GitHub *environment* of the same name
(${flavors.map((f) => '`${f.flavorName}`').join(', ')}). To approve production deploys by hand, add required reviewers
in Settings → Environments → `$release`.

The build number is the run number of the workflow. If the app is already
published, set the repository variable `BUILD_NUMBER_OFFSET` to its latest
build number:

```bash
gh variable set BUILD_NUMBER_OFFSET --body 120
```

### Secrets

Create them in Settings → Secrets and variables → Actions, or with the
[GitHub CLI](https://cli.github.com). They are encrypted; never commit these
files.
''');
    if (android) {
      buffer.write(r'''

#### Play Store

Create the upload keystore once and keep a backup (without it you cannot
update the app):

```bash
keytool -genkey -v -keystore upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

```bash
base64 -i upload.jks | gh secret set ANDROID_KEYSTORE_BASE64
gh secret set ANDROID_KEYSTORE_PASSWORD
gh secret set ANDROID_KEY_ALIAS --body upload
gh secret set ANDROID_KEY_PASSWORD
gh secret set PLAY_SERVICE_ACCOUNT_JSON < android/google-play-service-account.json
```

`fastlane-config.md` explains how to get the service account. Google Play only
accepts API uploads after the **first** build of each app was uploaded by hand
in the Play Console.

To sign release builds on your machine too, create `android/key.properties`
(git-ignored) with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`.
''');
    }
    if (ios) {
      buffer.write(r'''

#### App Store / TestFlight

1. **API key**: App Store Connect → Users and Access → Integrations → App Store
   Connect API, with the *App Manager* role. Note the key id and the issuer id,
   and download the `.p8`.
2. **Certificate**: export your *Apple Distribution* certificate, with its
   private key, from Keychain Access as a `.p12`.
3. Register every flavor's bundle id in the developer portal and create its app
   in App Store Connect. The provisioning profiles are created on the fly.

```bash
gh secret set ASC_KEY_ID
gh secret set ASC_ISSUER_ID
gh secret set ASC_KEY_CONTENT < AuthKey_XXXXXXXXXX.p8
base64 -i distribution.p12 | gh secret set IOS_CERTIFICATE_BASE64
gh secret set IOS_CERTIFICATE_PASSWORD
gh secret set IOS_TEAM_ID
```
''');
    }
    return buffer.toString();
  }

  // ---- helpers ----------------------------------------------------------

  /// The flavor a version tag deploys: production, or the closest to it.
  Flavor _releaseFlavor(List<Flavor> flavors) =>
      flavors.contains(Flavor.production) ? Flavor.production : flavors.last;

  /// `lib/main_<flavor>.dart` when the project has it.
  String? _entryPoint(String root, Flavor flavor) {
    final path = 'lib/main_${flavor.entryPoint}.dart';
    return File(p.join(root, path)).existsSync() ? path : null;
  }

  String _targetArg(String root, Flavor? flavor) {
    final entry = flavor == null ? null : _entryPoint(root, flavor);
    return entry == null ? '' : ' -t $entry';
  }
}
