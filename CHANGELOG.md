# Changelog

All notable changes to VGV CLI will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.10.65] - 2026-12-29

### Changes
- Merge pull request #86 from victorsdd01/develop

## [1.10.64] - 2026-12-27

### Added
- **CI/CD with GitHub Actions**: `vgv add ci` on an existing project, or
  `--ci` / the new prompt when creating one.
  - `ci.yml`: regenerates the git-ignored code, then analyze, tests and builds
    (Android, web, iOS) on every PR and push, with the Flutter version of
    `.fvmrc` or the one you use locally.
  - `deploy.yml` (when the project has Fastlane and flavors): pushing a tag
    `v1.2.3` deploys production; Actions → Deploy runs any flavor and store.
    It names the missing secrets before building.
  - `ci-config.md` lists every secret with the `gh` command to create it.
  - Files you edited are kept; re-running after `vgv add fastlane` only adds
    the deploy workflow.
- **Choose the Flutter version, and move projects between versions** (with
  FVM):
  - `vgv -n my_app --flutter 3.47.5` (or `3.47`, `stable`; also a question of
    the wizard and `flutter:` in the presets) creates the project with that
    version and pins it.
  - `vgv flutter` shows the version in use, the latest and the recommended one.
  - `vgv flutter 3.47.5` migrates a project: it pins the version, changes only
    the dependencies that need it, regenerates the code, runs `dart fix` and
    analyzes. If the dependencies do not resolve, it undoes everything.
- **Flutter 3.50 (Dart 3.14).** It moved Material out of the framework, to the
  `material_ui` package: same names, different types, so an app and its
  packages have to move together.
  - New projects on 3.50 use `material_ui`, with the form and log packages
    that match it; 3.47 and 3.44 keep Flutter's own Material.
  - `vgv flutter 3.50.4` moves a vgv project's imports and packages, and
    `vgv flutter 3.44.8` brings them back. Other projects keep their imports,
    which still work, and get an explanation.
  - `vgv gen` and `vgv screenshots capture` import what the project uses.
- **The app icon and the splash screen are generated when creating the
  project**, instead of printing the commands to do it.
- **Adaptive Android icon**: your icon fills the whole shape, extended with the
  color of its corner, instead of being shrunk inside a white circle.
- **`launch.json`**: `vgv add flavors` adds the flavors it was missing, and
  projects with macOS get an entry per flavor that works there (macOS has no
  flavors: `--flavor` fails).
- **`--platforms android,ios,web,windows,macos,linux`** (or `mobile`,
  `desktop`, `all`) to choose platforms without the wizard.
- **Presets for every choice** in `vgv.yaml` / `~/.vgvrc`: `platforms`,
  `fastlane`, `ci`, `lefthook`, `linter`, `splash`, `window`, `agents`, `seed`
  and `icon`. Unknown settings and invalid values are reported.
- **`vgv gen api` writes a working client**: it calls the project's
  `HttpClient` with path, query and body, and registers itself in the
  injector. `--stub` keeps the empty methods.
- **`vgv add flavors` completes a project that already has some**:
  `--flavors staging` adds only the missing one, and says which deploy files
  to regenerate.
- **`vgv add` covers every configuration** on an existing project, not just
  flavors: `fastlane` (lanes per detected flavor, with the project's real
  Android and iOS ids), `lefthook`, `fvm [--version]`, `icons --from <png>`
  (and generates them), `splash [--color] [--image]` (and generates it),
  `seed --color` (vgv theme), `agents [--agents …]` and `window`
  (window_manager, also on a stock `main.dart`). Each one refuses to
  overwrite existing files unless `--force`.
- **Languages in the screenshot editor** (`vgv screenshots web`), matching
  the manifest engine's `locales`: each language keeps its own headline and
  subtitle; with several, "Download" saves one PNG per language and "Save to
  project" writes `out/<locale>/…`. The server only accepts plain language
  codes for that folder.
- **`--fastlane`** configures Fastlane when creating a project without the
  interactive prompts (`vgv -q -n my_app --fastlane`).
- **Merge-back workflow** (`.github/workflows/merge-back.yml`): after every
  push to `main`, opens a `main → develop` PR when `develop` is behind, so the
  release bump never leaves `develop` stale again.
- **FVM support.** Flutter/Dart were invoked directly, so an FVM-pinned project
  silently built with whatever global SDK was on the PATH. The CLI now resolves
  the toolchain: `--fvm` / `--no-fvm` win, otherwise it auto-detects (`fvm` on
  PATH plus `.fvmrc`/`.fvm/`). With FVM the generated project is pinned too —
  `.fvmrc`, `dart.flutterSdkPath` for the editor, and `.fvm/` ignored — and
  `vgv doctor` reports fvm and the pinned version. Also settable as `fvm:` in
  `vgv.yaml` / `~/.vgvrc`.
- **`vgv gen brick [name]`** — render your own Mason bricks from any git repo.
  Omit the name to list the bricks in the repo and pick one; `--url`, `--ref`,
  `--path`, `-o`, and `-c` (a JSON of the brick's variables, for CI). The repo
  and ref can be remembered under `bricks:` in `vgv.yaml`. Rendering goes
  through the `mason` CLI, so bricks behave exactly as with `mason make`.
- **`vgv deps`** — audits the versions the CLI pins into generated projects
  against pub.dev and lists what has fallen behind.
- **Cloud frame library (`vgv screenshots frames --cloud`).** Downloads the full
  178-frame Apple bezel set from a public repo served via the free jsDelivr CDN
  into `~/.vgv/frames` (which the editor auto-loads) — so any user gets every
  frame at full quality without the CLI bundling ~130 MB. Skips frames already
  present (re-run to fill gaps), `--force` re-downloads, each file retries a few
  times to survive CDN bursts, and a textual progress bar shows `%`/count.
- **Frame library: bundled + local.** The editor's frames now come from three
  sources merged and filtered: a **curated ~40-frame bundle** (iPhone/iPad/Watch/
  MacBook/iMac/Studio Display/Apple TV, good quality, ships to everyone), any
  `--frames <dir>`, and a **local library at `~/.vgv/frames`** the editor
  auto-loads. New command **`vgv screenshots frames <dir>`** builds that library
  from Apple Product Bezel `.dmg` files (mounted, SLA auto-accepted) or loose
  `.png` frames — every frame at full quality (≤2000px), without bloating the
  published package (the full 178-frame set is ~130 MB, over pub.dev's limit).
- **Editor: frame names + device filtering.** Each frame thumbnail now shows its
  name, and the Device chips filter the frame list — selecting iPad shows only
  iPad frames, iPhone only iPhone, etc. (Mac family + Studio Display + Apple TV
  live under the MacBook chip.) An empty-state hint shows when a device has no
  frames.
- **`vgv screenshots web`** — a **visual, in-browser editor** for store
  screenshots (no Python). The CLI starts a tiny local server, opens the editor,
  and you design live on a Canvas: pick device (iPhone/Android/iPad) + template
  (poster/hero/frame/feature-graphic), edit headline/subtitle (with accent
  words), colors/presets/gradient or image background, drag the device, and
  upload a screenshot (or pick from `--raw <dir>`). "Save to project" posts the
  PNG back and the CLI writes it to `out/`. The manifest/Python path stays for
  CI/headless.
- **Editor parity: `duo` template + exact store sizes.** The web editor now
  has a `duo` template (two devices side by side, with a second screenshot
  picker) and an Output size selector with store-exact presets (iPhone
  1290×2796 / 1260×2736 / 1320×2868, iPad 2048×2732 / 2064×2752, Android
  1080×1920) plus a custom width/height.
- **MacBook & Apple Watch as devices** in the editor's Device selector, with code-drawn (Drawn mode) laptop/watch frames laid out contain-fit below the text (no more base clipping / text overlap) and store-exact canvas.
- **Frame ↔ device match + store-exact canvas.** Selecting a device frame now sets the canvas to that device's exact App Store Connect size (iPhone 1290×2796, iPad 2064×2752, Mac 2880×1800, Apple Watch 416×496) and contain-fits the frame — so Mac/Watch/iMac frames render correctly instead of squished on a phone canvas.
- **Built-in real device frames (Apple).** Bundles a set of Apple Product Bezels (iPhone 17 Pro, iPhone 16, iPad Pro 13", iPad Air, iPad mini, MacBook Pro, MacBook Air, iMac, Studio Display, Apple Watch) as built-in frames in the editor — the screen is auto-detected and your screenshot composites inside. Credited in `NOTICE` and shown in the editor (“Device frames © Apple Inc.”). Regenerate/extend by dropping PNGs in `tool/frames_builtin/` and running `dart run tool/generate_builtin_frames.dart`.
- **Editor: movable text + more templates.** Text block is now fully controllable — drag it on the canvas, double-click to edit inline, position (top/center/bottom), alignment (left/center/right) and a font-size slider. Added `tilted` (angled device) and `showcase` (large device) templates.
- **Editor: light/dark theme + English/Spanish.** The web editor now has a
  theme toggle (defaults to your system, remembered) and an EN/ES language
  switch — minimalist, persisted in localStorage.
- **Real device frames in the editor** (Device frame → Image): load any device
  frame PNG that has a transparent screen (e.g. Apple Product Bezels or Google
  Device Art) and the editor auto-detects the screen cut-out and composites your
  screenshot inside it. Nothing copyrighted is bundled — you supply the frame
  (its license is between you and the provider); the built-in frames stay
  code-drawn. Pass `vgv screenshots web --frames <dir>` to list your own local
  frame collection as pickable thumbnails (they live only on your machine, never
  in the published package).
- **`vgv gen` runs build_runner for you**: `gen feature`, `gen bloc`, `gen model`
  and `gen api` now run `dart run build_runner build -d` after generating (so the
  `*.freezed.dart` / `*.g.dart` files are ready) — no manual step. Skip with
  `--no-build-runner`.
- **App icon set from a master** (prompted): point at a 1024×1024 image and the
  CLI copies it to `assets/icon/`, writes a `flutter_launcher_icons.yaml` for the
  selected platforms, adds the dev dependency, and tells you to run
  `dart run flutter_launcher_icons`.
- **Native splash screen** (prompted): writes a `flutter_native_splash.yaml`
  (brand color + optional icon image), adds the dev dependency, and prompts you
  to run `dart run flutter_native_splash:create`.
- **Desktop window sizing** (prompted for desktop targets): wires
  `window_manager` into `main.dart` so desktop builds open with a sensible
  minimum size and the app title.
- **Brand seed color** (prompted at creation): pick a hex and the generated
  Material 3 theme seeds its light+dark `ColorScheme` from it
  (`ColorScheme.fromSeed`).
- **`vgv screenshots capture`** — auto-capture raw screens instead of taking
  them by hand: `capture --init` scaffolds a golden-test harness that renders
  your screens at exact device sizes, and `capture <test>` runs it
  (`flutter test --update-goldens`), writing raw PNGs that then feed the manifest.
- **Screenshots: more templates + i18n** — a `duo` template (two device frames
  side by side), named gradient `preset`s (ocean/sunset/grape/forest/mono/gold),
  **image backgrounds** (`bg` as an image path, with a legibility scrim), and
  **multi-language sets** (`locales` map renders one localized image per
  language via a `{locale}` path token or per-locale subfolder).
- **`vgv doctor`** — checks the local toolchain (Flutter, Dart, git; and the
  optional Python+Pillow, Ruby+bundler, lefthook, CocoaPods) and prints versions
  with install hints for whatever's missing. Also available as `vgv --doctor`.
- **Optional lefthook git hooks** (prompted): scaffolds `lefthook.yml` with a
  `pre-commit` (dart format + `dart analyze --fatal-infos` on staged files) and
  `pre-push` (`flutter test`). After creation the CLI detects `lefthook` and
  prints how to install + `lefthook install` (no auto-install).
- **Presets / config file** (`vgv.yaml` project-local, `~/.vgvrc` global): set
  defaults for `org`, `output`, `flavors` and `git` so you stop re-typing flags.
  Precedence: CLI flags > `vgv.yaml` > `~/.vgvrc`. `vgv config init [--global]`
  scaffolds a commented file; `vgv config show` prints the effective presets.
- **`vgv gen model <Name> --from <file.json>`** — generate a freezed data model
  (with `fromJson`) plus a matching domain entity (with `fromJson` + `fromModel`)
  from a sample JSON. Infers primitive types, marks JSON `null`s nullable, turns
  nested objects into nested freezed classes, and arrays of objects into
  `List<…>` of a generated element class (with recursive `fromModel` wiring).
  `--feature <f>` places files under `lib/features/<f>/{data/models,domain/
  entities}`; otherwise `lib/models/`.
- **`vgv gen api <Name> --from <spec>`** — generate freezed models + a typed
  API client from an OpenAPI 3 / Swagger 2 spec (JSON or YAML). Maps
  `components.schemas`/`definitions` to freezed models (required vs nullable,
  `$ref`, arrays, `date-time`→`DateTime`, snake keys get `@JsonKey`), and each
  operation in `paths` to a client method whose return type is resolved from the
  2xx JSON schema (bodies are stubbed for you to wire your HTTP layer).
- **`vgv gen bloc|page|usecase`** — sub-generators for single units into an
  existing feature: `gen bloc <Name> --feature <f>` (HydratedBloc + freezed
  trio), `gen page <Name> --feature <f>` (`--stateful`, `--bloc <B>` to wire
  one), `gen usecase <feature>` (repository interface + use cases). Same vgv
  conventions as `gen feature`.
- **`vgv gen feature <name>`** — scaffold a full Clean Architecture feature
  (domain/data/presentation) matching the vgv project conventions: relative
  imports, `TStateless`/`TStateful` pages with `bodyWidget(context, theme, S)`,
  a `HydratedBloc` + freezed bloc (status/success/error), `dartz` `Either`/
  `Failure`, and `Injector` DI. Interactive prompts + flags (`--no-bloc`,
  `--bloc-name`, `--no-page`, `--page-name`, `--stateful`, `--no-bloc-in-page`,
  `-y/--yes`, `-f/--force`). Modeled on the author's `feature_structure` Mason
  brick.
- **Auto-wiring for `vgv gen feature`**: on a vgv-generated project it now
  registers the datasource/repository/use-cases/bloc in
  `application/injector.dart` and adds a route in `application/routes/routes.dart`
  automatically (falls back to printing manual steps on a non-vgv project; opt
  out with `--no-wire`).
- **`vgv screenshots`** — generate App Store / Play Store marketing screenshots
  with realistic device frames (iPhone, Android, iPad, MacBook, desktop),
  gradient backgrounds + glow, and headlines (wrap words in `**asterisks**` to
  paint them with the accent color). Three templates: `poster` (frame + text),
  `hero` (app icon + tagline), `frame` (frame only), and `feature_graphic`
  (Google Play 1024×500 banner: app icon + headline + tagline). Works on **any** Flutter
  project — driven by a JSON manifest. `vgv screenshots --init [dir]` scaffolds a
  ready-to-edit manifest + folders. Rendering uses Python 3 + Pillow (detected;
  the CLI instructs how to install if missing — no auto-install). Default output
  sizes are real store-accepted dimensions (iPhone 1290×2796, iPad 2048×2732,
  Android 1080×1920, feature graphic 1024×500) and any item can override them
  with `width`/`height` (or `size:[w,h]`) to hit an exact store spec; output is
  RGB PNG (no alpha) as both stores require.
- **Native flavors** (dev/staging/production): Android `productFlavors`
  (`build.gradle.kts`), iOS build configs + schemes + xcconfig (`pbxproj`),
  per-flavor bundle id, app name and entry points, flavor-aware VS Code
  `launch.json`, and `flutter run --flavor` wiring.
- Interactive flavor selection and a non-interactive `--flavors dev,staging,prod`
  flag (default: all).
- **Per-flavor launcher icons** with a diagonal corner banner (green **DEV** /
  amber **STAGING**); production stays clean. Android + iOS.
- **In-app Talker log viewer** for non-production flavors: a draggable floating
  button (long-press to move) that opens `TalkerScreen`; hidden while open and
  in production.
- Optional **Fastlane** scaffolding (prompted, mobile only): `Gemfile`,
  Android/iOS lanes (`deploy_dev`/`deploy_prod` with 10% rollout, TestFlight),
  store metadata + Play Store image slots, and a `fastlane-config.md` guide.
- Optional **AI-agent rules files** (prompted): `CLAUDE.md`, `.cursorrules`,
  `.github/copilot-instructions.md`, `GEMINI.md`, `.windsurfrules`, `AGENTS.md`
  — encoding the project's conventions (Clean Architecture, BLoC+freezed,
  TStateless/TStatefull, no `setState`, intl_utils, GoRouter).

### Changed
- `vgv screenshots frames --cloud` downloads 6 frames at a time with a shared
  HTTP client: the 178-frame library takes ~50s instead of ~2 minutes, and
  each frame still retries with backoff.
- **Refreshed the generated project's dependencies.** Pins had drifted badly;
  they now live in one place (`core/templates/dependency_versions.dart`) and
  were moved to the newest versions that actually resolve against the target
  Flutter: go_router 17.5, get_it 9, hydrated_bloc 11, flutter_secure_storage
  11, talker 5, package_info_plus 10, equatable 3, dio 5.11, drift 2.34,
  freezed 3.2.5. "Latest" is not always installable — freezed 4 needs Dart
  >= 3.13 (Flutter 3.44 ships 3.12), the SDK's `meta` pin caps analyzer (so
  build_runner 2.15 / drift_dev 2.34), and go_router 18 pulls `material_ui`,
  which fails to compile against that same pinned `meta`.
- Replaced the end-of-life `sqlite3_flutter_libs` with `sqlite3` 3.x, which
  bundles the native library through Dart native assets.
- **Interactive wizard: review & edit before creating.** After the summary you
  now choose Create / Change something / Cancel, and "Change something" lets you
  jump back to any field (name, org, platforms, flavors, colors, …) and re-answer
  — no more restarting the whole flow to fix one choice.
- **Adaptive navigation shell** in the generated project: Home and Settings now
  live under a `StatefulShellRoute` with an `AppShell` that shows a
  `NavigationRail` on wide viewports (desktop/web/large tablets) and a
  `NavigationBar` on phones — switching by available width, so it adapts as the
  window resizes. (The Settings entry moved from the Home popup to a nav tab.)
- **Responsive UI on desktop/web** in the generated project: a new
  `ResponsiveCenter` widget (`shared/widgets/`) constrains + centers content on
  wide viewports and fills the width on phones, adapting live as the window is
  resized. Applied to login/register (max 460) and settings (max 640); no more
  edge-to-edge forms/lists on desktop. Home is already a centered column.
- Interactive UI migrated from `interact` to **`mason_logger`** (Mason-style
  prompts + progress spinners).
- `vgv -u` now shows a **real** animated progress spinner tied to the actual
  install.
- CLI version is baked as a single source of truth (`lib/src/version.dart`
  via `tool/generate_version.dart`); "latest" reads the `main` `pubspec.yaml`.

### Fixed
- **Generated projects did not compile on Flutter 3.47 / Dart 3.13.** freezed 3
  emits `final` on constructor parameters (any `List`/`Map` field with a
  `@Default`), which Dart 3.13 rejects, so `flutter build` failed out of the
  box. The pins are now chosen from the Dart SDK `flutter create` writes into
  the new pubspec: Dart 3.13+ gets freezed 4, build_runner 2.16, drift 2.35 and
  go_router 18; older SDKs keep the previous, verified set.
  flutter_form_builder stays on 10.x (11.x's `material_ui` `InputDecoration`
  does not match Flutter's).
- With FVM, a new project was pinned to the **global** SDK even when a parent
  folder's `.fvmrc` had made `fvm flutter create` use another one. It is now
  pinned to the version FVM actually used (nearest `.fvmrc`, then global).
- **Exit codes**: invalid name/org, a missing Flutter install, and a failed
  generation now exit with 1 (they exited 0, so CI never noticed). Unknown
  flags exit with 64 and a one-line error instead of a stack of help text.
- Running without a terminal (CI, pipes) and without `-n` now fails with a
  clear message instead of mason_logger's "No terminal attached to stdout";
  `-n <name>` without a terminal proceeds as if `-q` had been passed.
- Validation hints ("Must start with a lowercase letter…") were logged at the
  `detail` level, so nobody ever saw them. They are printed now.
- `--dry-run` ignored `--flavors` and `--no-git` and always listed all three
  environments. It now validates the inputs, shows the selected flavors with
  their bundle IDs and entry points, and the git step.
- `vgv -h` lists every command (`gen model/api/bloc/page/usecase/brick`,
  `add flavors`, `deps`, `screenshots web/frames`) and `--[no-]fvm`;
  `vgv config --help` works.
- In an FVM-pinned project, `vgv gen …` ran `build_runner` with the global
  `dart` and `vgv screenshots capture` ran the global `flutter`. The global SDK
  re-resolved the packages and rewrote `package_config.json` to point at its
  own Flutter, so the project stopped building. Both now go through `fvm` when
  the project has a `.fvmrc`, and the printed hints say `fvm dart run …`.
- **Register/login reported success when nothing was saved.** The generated
  `AuthRepositoryImpl` ignored the result of `saveUser` (and an exception
  writing the token), so a broken local database still showed the user as
  signed in, and the next launch signed them out. Both now fail with the
  error, which the login/register pages already show.
- **`flutter test` failed in every generated project.** `flutter create`'s
  counter smoke test was left in `test/`, but the app it tests is replaced
  (it also blocked lefthook's `pre-push`). It is removed, and projects now
  ship a real test for `AuthRepositoryImpl`.
- **Nobody could sign in on macOS, and no request worked.** The keychain
  rejected every write (-34018) and the sandbox blocked outgoing connections.
  Each app now has its own entry in the login keychain, and the network
  permission.
- Projects created with FVM pointed VS Code at an SDK link that did not exist
  until `fvm use`; it is created with the project now. A `settings.json` with
  comments is no longer replaced.
- **The log screen of new projects was broken since talker_flutter 5.4.0**
  (2026-12-22): it moved to `material_ui`, builds fine and fails when opened.
  talker is held below 5.4, and projects ship a test that opens the screen.
- **New projects failed their own checks**: 13 analyzer infos and 53
  unformatted files, so the lefthook pre-commit hook blocked the first commit.
  They now start clean, and the hooks use FVM's SDK in pinned projects.
- **The app icon lost the flavors' ribbons on iOS**, and dev/staging kept
  Flutter's icon: the icon generator points every configuration at the same
  set. The ribbons are drawn again after it, also on adaptive Android icons.
- **`flutter test integration_test` hung on iOS with flavors**: the flavor
  always imposed its own entry point, so the app opened instead of the test.
  Targets outside `lib/` are now respected.
- `vgv gen api` sent optional fields without a value as `null`, which many
  servers reject. Only fields the spec declares nullable are sent that way.
- The generated `HttpClient` ignored the flavor's base URL, and uncaught async
  errors were swallowed in silence.
- The floating log button covered the options of bottom sheets.
- `vgv gen model`: models from snake_case JSON crashed parsing their own
  sample; reserved words, keys starting with a digit, repeated keys, mixed
  int/double and fields missing in some items generated broken code.
- `vgv gen api`: enums, `allOf`, maps, aliases, unquoted status codes,
  parameters and request bodies.
- `vgv gen feature|bloc|page`: names that are reserved words or have accents,
  digits or several words; `user` was not wired when `admin_user` existed; a
  failed build_runner exited 0.
- `vgv add flavors` refused projects whose folder does not match the app id,
  and broke the build with `$` or `'` in the app name.
- `vgv add fvm --version` pinned versions that do not exist.
- `output: ~/x` created a folder called `~`; a broken `vgv.yaml` and unknown
  commands were ignored; project names and organizations that cannot build
  (`drift`, `com.new.x`) are rejected with the reason.
- The wizard repeated its titles on 80-column terminals, and Ctrl+C left the
  cursor hidden.
- iPad and Mac posters of `vgv screenshots` drew the device over the text, and
  `--init` overwrote an edited manifest.
- **Release builds could not be uploaded to Google Play.** They were signed
  with the debug key: the Fastlane guide mentioned `android/key.properties`,
  but nothing read it. `build.gradle(.kts)` now signs releases with it, and
  falls back to the debug key when it does not exist.
- The iOS Fastlane lane only deployed production. `fastlane beta flavor:dev`
  deploys any flavor, uploads with an App Store Connect API key when `ASC_*`
  is set, and can sign on a clean CI machine.
- **Projects with Web did not compile for the web.** The generated database
  used drift's `NativeDatabase` (`dart:ffi`) unconditionally. The connection
  now goes through a conditional import: SQLite over FFI on mobile/desktop,
  SQLite as WebAssembly in the browser. When the project includes web, the CLI
  downloads the `sqlite3.wasm` matching `pubspec.lock` and compiles
  `web/drift_worker.js` from `tool/drift_worker.dart` (drift's prebuilt worker
  can bundle older sqlite3 bindings than the resolved package and then fails
  to link the wasm). If either step fails, it prints the manual step.
- `flutter_launcher_icons.yaml` listed Windows and macOS for any desktop
  project, and Android + iOS for any mobile one, ignoring the platforms
  actually chosen. It now lists only the platforms the project has.
- **Fastlane pointed at the wrong iOS app** whenever the project name has an
  `_`. Apple bundle ids cannot contain underscores, so `flutter create`
  camelCases the name for iOS (`com.acme.my_app` on Android is
  `com.acme.myApp` on iOS), but `ios/fastlane/Appfile` used the Android id.
  It now uses the real iOS id, and the summary, `--dry-run` and
  `fastlane-config.md` show both ids when they differ.
- The Talker log button sat on top of the bottom `NavigationBar`, covering
  part of the first tab. It now starts above the bar.
- `vgv gen api` without `--feature` wrote a broken import in the client
  (`../../<name>_models.dart` instead of `../../models/<name>_models.dart`), so
  the generated client did not compile.
- `vgv gen page` without a bloc imported `injector.dart` without using it
  (`unused_import` warning in the generated project).
- Generated `AuthRepositoryImpl.getCurrentUser` no longer triggers
  `unawaited_return_in_try_block` (explicit `fold` type); same lint fixed in
  `vgv gen brick`.
- Generated freezed unions are now `sealed class` (required by freezed 3+).
- `SecureStorageUtils` drops `encryptedSharedPreferences`, removed in
  flutter_secure_storage 10+ (which encrypts by default).
- **All multi-select prompts** (flavors, AI agents, custom platforms) no longer
  stack on each keypress in macOS Terminal.app — replaced mason_logger's
  `chooseAny` (save/restore-cursor) with a selector that redraws using relative
  cursor movement (matching the earlier single-select fix). Arrow keys, j/k, and
  space-to-toggle; numbered fallback with no TTY.
- `-o/--output` and `--no-git` are now honored (+ `git init`); `--org/-o/--no-git`
  are respected even when falling back to interactive mode.
- `addDependencies` no longer places the Flutter SDK and `cupertino_icons`
  under `dev_dependencies`.
- Android `resValues` build feature enabled so per-flavor `app_name` builds on
  AGP 8+.
- iOS per-flavor app name (`CFBundleDisplayName` → `$(BUNDLE_DISPLAY_NAME)`)
  and per-flavor app icon (`ASSETCATALOG_COMPILER_APPICON_NAME` set in pbxproj).
- Bundle id no longer doubled when the org already ends with the project name
  (`com.test2` + `test2` → `com.test2`, not `com.test2.test2`).
- Post-generation failures (build_runner / intl_utils) are surfaced as
  warnings instead of always reporting success; Flutter install is pre-checked.
- Organization validation rejects consecutive dots; `compareVersions` parses
  defensively; version checks have a network timeout.


### Removed
- Dead code (unused domain use cases, `VersionChecker` recommendation helpers,
  unused `AnsiColors` constants, the fake update progress bar), versioned build
  artifacts under `templates/blocs/build/`, and stale root dev scripts.

### Changes
- Merge pull request #84 from victorsdd01/develop

## [1.10.63] - 2026-09-21

### Changes
- Merge pull request #82 from victorsdd01/develop

### Docs
- **`USAGE.md` aligned with the real flow.** Removed stale state-management
  choices (Cubit/Provider) — the stack is fixed (BLoC + Freezed + Clean
  Architecture + GoRouter + intl_utils). Updated the interactive prompts and
  example to what the CLI actually asks (platforms, native flavors, fastlane,
  lefthook, seed color, icon, splash, desktop window, AI agent rules, linter),
  added a section for the non-interactive flags and the `gen` / `screenshots` /
  `doctor` / `config` commands, and corrected the generated project structure.
- **`README.md` brought up to date.** Documented the `--flavors` flag and added
  command tables for the scaffolding generators (`gen feature/model/api/bloc`),
  the store-screenshot commands (`screenshots web` / `frames --cloud` /
  manifest / `capture`) and the utilities (`doctor`, `config`). Expanded
  "What's Included" with native flavors, per-flavor icons, adaptive navigation,
  responsive UI, seed color, launcher icon & splash, Fastlane, lefthook and AI
  agent rules.
- **Release history consolidated** in this changelog (the version headers the
  release job writes on `main` now live alongside the detailed entries kept on
  `develop`).

## [1.10.62] - 2026-08-22

### Changes
- Merge pull request #80 from victorsdd01/develop

## [1.10.61] - 2026-08-22

### Changes
- Merge pull request #78 from victorsdd01/develop

## [1.10.60] - 2026-08-22

### Changes
- Merge pull request #76 from victorsdd01/develop

## [1.10.59] - 2026-08-22

### Changes
- Merge pull request #74 from victorsdd01/develop

## [1.10.58] - 2026-08-08

### Changes
- Merge pull request #72 from victorsdd01/develop

## [1.10.57] - 2026-08-08

### Changes
- Merge pull request #70 from victorsdd01/develop

## [1.10.56] - 2026-08-08

### Changes
- Merge pull request #68 from victorsdd01/develop

## [1.10.54] - 2026-08-07

### Changes
- Merge pull request #66 from victorsdd01/develop

## [1.10.52] - 2026-08-07

### Changes
- Merge pull request #64 from victorsdd01/develop

## [1.10.49] - 2026-03-08

### Changes
- Merge pull request #60 from victorsdd01/develop

## [1.10.48] - 2026-03-07

### Changes
- Merge pull request #51 from victorsdd01/chore/bump-version-1.10.47

## [1.10.47] - 2026-03-07

### Changes
- Merge pull request #50 from victorsdd01/chore/bump-version-1.10.46

## [1.10.46] - 2026-03-07

### Changes
- Merge pull request #48 from victorsdd01/chore/bump-version-1.10.45

## [1.10.45] - 2026-03-07

### Changes
- Merge pull request #47 from victorsdd01/chore/bump-version-1.10.44

## [1.10.44] - 2026-03-07

### Changes
- Merge pull request #46 from victorsdd01/develop

## [1.10.43] - 2026-01-28

### Changes
- Merge pull request #36 from victorsdd01/docs/contributing-guide

## [1.10.42] - 2026-01-28

### Changes
- docs: add contributing guide and issue/PR templates

## [1.10.41] - 2026-01-28

### Changes
- Add demo GIF and example for pub.dev documentation

## [1.10.40] - 2026-01-28

### Changes
- Merge pull request #35 from victorsdd01/develop

## [1.10.39] - 2026-01-24

### Changes
- chore: rename all FlutterForge references to VGV

## [1.10.38] - 2026-01-24

### Changes
- chore: update all URLs to new repo vgv_cli

## [1.10.37] - 2026-01-24

### Changes
- feat: update ANSI art banner to VGV

## [1.10.36] - 2026-01-24

### Changes
- refactor: rename all VGV references to VGV

## [1.10.35] - 2026-01-24

### Changes
- chore: rename executable from flutterforge to vgv

## [1.10.34] - 2026-01-24

### Changes
- chore: rename package to vgv_cli

## [1.10.33] - 2026-01-24

### Changes
- fix: update package imports to vgv_cli_cli

## [1.10.32] - 2026-01-24

### Changes
- chore: rename package to vgv_cli_cli for pub.dev

## [1.10.31] - 2026-01-24

### Changes
- chore: update CHANGELOG and add CODEOWNERS file

## [1.10.30] - 2026-01-24

### Changes
- chore: add .pubignore file to exclude unnecessary files from publication

## [1.10.29] - 2026-01-24
## [1.10.29] - 2026-01-24 - Phase 1 Release

### Added
- Interactive CLI with arrow-key navigation (using `interact` package)
- Multiple CLI flags: `--help`, `--version`, `--quick`, `--name`, `--org`, `--output`, `--no-git`, `--dry-run`
- Environment configurations: Development, Staging, Production
- Environment-specific entry points: `main_dev.dart`, `main_staging.dart`, `main_production.dart`
- Debug banner showing current environment (DEV/STAGE/PROD) with color coding
- VS Code `launch.json` with 9 debug configurations (3 environments x 3 modes)
- VS Code `settings.json` with recommended editor settings
- Settings feature with theme (Light/Dark/System) and language (EN/ES) persistence
- HydratedBloc for automatic state persistence
- Reusable dialogs utility (`AppDialogs`)
- String extensions for common operations
- Default organization based on project name (`com.{project_name}`)
- Swift Package Manager entries in `.gitignore`
- MIT License file
- Comprehensive README

### Changed
- Removed emojis from CLI output for cleaner appearance
- Improved platform selection with multi-select support
- Enhanced BLoC state pattern with Status/SuccessStatus/ErrorStatus classes
- Base widgets (`TStateless`, `TStateful`) provide direct access to theme, translations, and BLoC

### Fixed
- Correct build order: `flutter pub get` before localization and build_runner
- Proper async handling in BLoC event handlers

## [1.10.20] - 2026-01-24

### Changes
- refactor: convert LoginPage to StatefulWidget for improved state management

## [1.10.19] - 2026-01-24

### Changes
- refactor: remove const from LoginPage instantiation for consistency

## [1.10.18] - 2026-01-24

### Changes
- feat: update ARB content generation to include project name in app title

## [1.10.17] - 2026-01-24

### Changes
- feat: enhance LoginPage with improved form handling and localization

## [1.10.16] - 2026-01-24

### Changes
- refactor: convert HomePage and LoginPage to TStateless, enhancing state management

## [1.10.15] - 2026-01-24

### Changes
- feat: enhance state management and localization in auth and home features

## [1.10.14] - 2026-01-24

### Changes
- chore: update dependencies and improve .gitignore

## [1.10.13] - 2026-01-23

### Changes
- merge: bring debug commit from develop to main

## [1.10.12] - 2025-12-13

### Changes
- feat: add push to main trigger for version bump workflow (temporary)

## [1.10.11] - 2025-12-12

### Changes
- fix: don't overwrite existing version file

## [1.10.10] - 2025-12-12

### Changes
- feat: save installed version to file for accurate version tracking

## [1.10.9] - 2025-12-12

### Changes
- fix: get current version dynamically in --version command

## [1.10.8] - 2025-12-12

### Changes
- fix: use dart pub global list to get installed version

## [1.10.7] - 2025-12-12

### Changes
- fix: prioritize pub-cache version over local repo version

## [1.10.6] - 2025-12-12

### Changes
- feat: show update availability in --version command

## [1.10.5] - 2025-12-12

### Changes
- refactor: update BLoC states to use individual status flags per opera…

## [1.10.4] - 2025-12-12

### Changes
- feat: implement CocoaPods setup for iOS/macOS in FlutterCommandDataSo…

## [1.10.4] - 2025-12-12

### Changes
- feat: implement CocoaPods setup for iOS/macOS in FlutterCommandDataSo…

## [1.10.4] - 2025-12-12

### Changes
- feat: implement CocoaPods setup for iOS/macOS in FlutterCommandDataSo…

## [1.10.3] - 2025-12-07

### Changes
- chore: enhance auto version bump workflow with detailed version compa…

## [1.10.2] - 2025-12-07

### Changes
- feat: enhance version retrieval logic to fallback on Git for current version detection

## [1.10.1] - 2025-12-07

### Changes
- feat: enhance auto version bump workflow with improved triggering and…

### Added
- Version management system with automatic bumping
- GitHub Actions workflow for automated releases
- CHANGELOG.md for tracking version history

## [1.10.0] - 2025-07-28

### Added
- 🎯 **Improved Platform Selection Flow** - No more tedious individual platform questions!
- ⚡ **Quick Selection Options** - Choose from preset configurations or use quick commands
- 🚀 **Better User Experience** - Streamlined platform selection with 8 preset options
- 🎨 **Enhanced CLI Interface** - More intuitive and user-friendly platform selection
- 🏗️ **MVVM Architecture Support** - Automatic MVVM pattern for non-BLoC state management
- ❄️ **Automatic Freezed Integration** - Freezed automatically added for non-BLoC (required for intl_utils:generate)
- 📁 **Complete MVVM Structure** - Full folder structure with Models, Views, ViewModels, and Services
- 🔧 **MVVM Dependency Injection** - GetIt-based DI specifically designed for MVVM pattern
- 💉 **Universal Dependency Injection** - Injector class always included regardless of state management or architecture
- 🛣️ **Smart Navigation System** - Default Navigator when Go Router is not selected, Go Router when selected
- ✅ **Input Validation** - Proper validation for quick platform selection with error messages and retry loops
- 🔧 **Custom Selection Flow** - Quick commands now pre-fill individual platform selections and skip irrelevant questions
- 📱 **Mobile Platform Selection** - Proper Android and iOS individual selection when mobile is chosen
- 💻 **Desktop Platform Selection** - Proper Windows, macOS, and Linux individual selection when desktop is chosen
- 🐛 **Bug Fix** - Fixed directory creation issue in state management template generation
- 🐛 **Bug Fix** - Fixed directory creation issue in default navigation template generation
- 🏗️ **Architecture Fix** - Provider state management now correctly uses MVVM architecture instead of Clean Architecture
- 🏗️ **Explicit Architecture Selection** - Users can now choose between Clean Architecture and MVVM regardless of state management
- 🔧 **Main File Structure Fixed** - MultiBlocProvider/MultiProvider now correctly placed in runMainApp() function
- 🛣️ **Go Router Configuration Fixed** - Proper MaterialApp.router configuration with all required parameters
- 🏗️ **Architecture Mapping Fixed** - Provider no longer created in Clean Architecture, only in MVVM
- 📁 **Directory Structure Fixed** - BLoCs folder properly created in presentation layer for Clean Architecture
- 🔧 **Dependency Injection Fixed** - Correct import paths and proper state management registration
- 📦 **Dependencies Maintained** - dartz package kept for Clean Architecture functional programming
- 🚀 **Simplified CLI Flow** - Go Router and Freezed are now always included by default

### Changed
- 🔄 **Platform Selection Redesign** - Replaced individual platform questions with smart preset options
- 📱 **Mobile Platform Handling** - Android and iOS are now grouped as "Mobile" platform
- 💻 **Desktop Platform Handling** - Windows, macOS, and Linux are now grouped as "Desktop" platform
- 🌐 **Web Platform** - Standalone web platform option
- ⚡ **Quick Commands** - Added "mobile", "desktop", "all", "none" quick selection commands
- 🏛️ **Architecture Selection** - BLoC and Cubit use Clean Architecture, Provider and None use MVVM pattern
- 📦 **Dependency Management** - Freezed automatically included for Provider and None state management
- 🎯 **State Management Integration** - Proper MVVM integration for Provider and None

### Features
- **8 Preset Options**: Mobile Only, Web Only, Desktop Only, Mobile + Web, Mobile + Desktop, Web + Desktop, All Platforms, Custom Selection
- **Quick Commands**: Type "mobile", "desktop", "all", or "none" for instant selection
- **Fallback to Individual**: Still available for users who want granular control
- **Smart Defaults**: Defaults to Mobile (Android & iOS) if no selection is made
- **MVVM Structure**: Complete folder organization with Models, Views, ViewModels, Services
- **Automatic Freezed**: Required dependencies automatically added for internationalization support
- **State Management Templates**: Proper MVVM templates for Provider and Controller patterns
- **Dependency Injection**: Universal DI setup with GetIt for all architectures

## [1.1.0] - 2025-07-28

### Added
- ✨ Beautiful animated progress bar for CLI updates
- 🎊 Completion celebration animation
- 🔄 Enhanced update system with version checking
- 🎨 Improved CLI styling with colors and emojis
- 📊 Step-by-step progress visualization
- 🎯 Spinning animations during updates

### Changed
- 🎨 Enhanced CLI appearance with professional styling
- 📋 Improved help and version display
- 🚀 Better user experience with visual feedback

### Fixed
- 🔧 Resolved dependency injection issues
- 🐛 Fixed CLI controller method signatures
- 🔧 Corrected import paths and class references

## [1.0.0] - 2024-12-27

### Added
- 🚀 Initial VGV CLI release
- 📝 Interactive project configuration
- 🌍 Multi-platform support (Mobile, Web, Desktop)
- 🎯 State management options (BLoC, Cubit, Provider)
- 🏛️ Clean Architecture integration
- 🛣️ Smart navigation system (Go Router or Default Navigator)
- ❄️ Freezed code generation
- 🔍 Custom linter rules
- 🌐 Internationalization support
- 📦 Dependency injection with GetIt
- 🔄 Update and uninstall functionality
- 📚 Comprehensive documentation
- 🎨 Beautiful CLI interface with colors and styling

### Features
- Interactive prompts for project setup
- Platform selection (Android, iOS, Web, Windows, macOS, Linux)
- State management configuration
- Clean Architecture structure generation
- Smart navigation setup (Go Router or Default Navigator) with sample pages
- Freezed integration for immutable data classes
- Custom linter rules for code quality
- Internationalization with ARB files
- Cross-platform installation scripts
- Version checking and update system
- Professional CLI styling and animations

---

## Version Bumping Guidelines

### Patch (1.0.0 → 1.0.1)
- Bug fixes
- Minor improvements
- Documentation updates
- Performance optimizations

### Minor (1.0.0 → 1.1.0)
- New features
- Enhanced functionality
- UI/UX improvements
- New configuration options

### Major (1.0.0 → 2.0.0)
- Breaking changes
- Major architectural changes
- Significant feature additions
- Incompatible API changes

## Automatic Version Bumping

This project uses GitHub Actions to automatically bump versions when PRs are merged to main:

- **Default**: Patch bump (1.0.0 → 1.0.1)
- **[MINOR] in PR title**: Minor bump (1.0.0 → 1.1.0)
- **[MAJOR] in PR title**: Major bump (1.0.0 → 2.0.0)
- **Labels**: Use `minor` or `major` labels for automatic detection

## Manual Version Management

Use the version manager script:

```bash
# Show current version
dart run scripts/version_manager.dart show

# Bump versions
dart run scripts/version_manager.dart patch   # 1.0.0 → 1.0.1
dart run scripts/version_manager.dart minor   # 1.0.0 → 1.1.0
dart run scripts/version_manager.dart major   # 1.0.0 → 2.0.0
```
