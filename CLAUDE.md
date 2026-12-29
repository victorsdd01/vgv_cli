# CLAUDE.md

Contexto del proyecto para Claude Code. Este archivo se **actualiza y commitea** a medida que agregamos features/fixes, para no perder contexto entre sesiones (aprendimos por las malas: se perdió ~1 mes de trabajo local no pusheado cuando se dañó la placa de la laptop).

---

## Qué es este proyecto

`vgv_cli` es una **CLI en Dart** para generar proyectos Flutter production-ready y **evitar el boilerplate** de configurar todo a mano cada vez. La idea es generar un proyecto ya armado con la forma en la que el autor suele trabajar:

- **BLoC + Freezed** para state management (estados inmutables)
- **intl_utils** para traducciones (estilo claves como `jornaDay`) — de hecho **JornaDay se creó con este CLI**
- **Clean Architecture** por capas (domain / data / presentation)
- **GoRouter** para navegación
- **bundleID configurado de una** para Android e iOS (y la plataforma que sea) al momento de crear la app
- Entornos **dev / staging / production** listos
- Config de VS Code (launch configs)

Publicado en pub.dev como `vgv_cli`. Comando: `vgv`.

- Repo: https://github.com/victorsdd01/vgv_cli
- Autor: Victor Gonzalez (victorsdd01)

---

## Convenciones de trabajo (IMPORTANTE)

- **Rama de trabajo: `develop`.** Trabajamos y commiteamos aquí.
- **Commitear seguido** para no perder cambios (regla nacida de perder trabajo local).
- **Mantener este `CLAUDE.md` actualizado**: cada vez que agregamos algo o arreglamos un bug, actualizamos la sección correspondiente y commiteamos.
- **Mantener el `CHANGELOG.md` actualizado** (sección `## [Unreleased]`) con cada feature/fix, para que al re-publicar el CLI el changelog sea real (no solo "Merge pull request" del auto-bump).
- Idioma de trabajo con el autor: **español**.

---

## Arquitectura del CLI (Clean Architecture)

El CLI mismo está estructurado en capas dentro de `lib/`:

| Capa | Ubicación | Responsabilidad |
|------|-----------|-----------------|
| **Entry** | `bin/vgv.dart` → `lib/vgv_cli.dart` | Parseo de args (`args`), help/version/update, dry-run, orquestación |
| **Presentation** | `lib/presentation/controllers/cli_controller.dart` | UI interactiva (`mason_logger` + selectores propios `_selectOne`/`_selectMany`), modo por flags, resumen con review-and-edit |
| **Domain** | `lib/domain/` | `entities/project_config.dart` (entidad + enums), `usecases/` (crear + validar), `repositories/project_repository.dart` (interfaz) |
| **Data** | `lib/data/` | `repositories/project_repository_impl.dart`, `datasources/file_system_datasource.dart`, `datasources/flutter_command_datasource.dart` |
| **Core** | `lib/core/` | DI manual (`di/dependency_injection.dart`), `utils/version_checker.dart`, `utils/ansi_colors.dart`, y el sistema de **templates** |

### Sistema de templates (el corazón de la generación)

- `lib/core/templates/template_contents.dart` — **~3600 líneas**: el contenido (como strings) de todos los archivos que se generan en el proyecto Flutter destino.
- `lib/core/templates/template_generator.dart` — orquesta la escritura de esos contenidos.
- `lib/core/templates/blocs/` — **proyecto Flutter completo de referencia** que sirve de base de las plantillas (features `auth`, `home`, `settings`, con capas domain/data/presentation, l10n, theme, routes, config de entornos, etc.).

> Nota: los artefactos de build que había en `lib/core/templates/blocs/build/` ya **no** están versionados (limpiado; `.gitignore` cubre `build/` y `.dart_tool/`).

---

## Entidad de configuración

`ProjectConfig` (`lib/domain/entities/project_config.dart`) con enums:
- `StateManagementType`: `bloc`, `provider`, `none`
- `ArchitectureType`: `cleanArchitecture`, `mvvm`
- `PlatformType`: `mobile`, `web`, `desktop`
- `MobilePlatform`: `android`, `ios`, `both`
- `DesktopPlatform`: `windows`, `macos`, `linux`, `all`, `custom` (+ `CustomDesktopPlatforms`)

Validaciones (regex):
- Nombre proyecto: `^[a-z][a-z0-9_]*$`
- Organización: `^[a-z][a-z0-9._]*[a-z0-9]$`

> Hoy el flujo interactivo **fija** `bloc` + `cleanArchitecture` + `goRouter` + `freezed` (no se preguntan todavía), aunque los enums soportan más opciones.

---

## Comandos / modos de uso

```bash
vgv                         # modo interactivo (prompts guiados)
vgv -q -n my_app            # quick mode con defaults
vgv -n my_app --org com.x   # con organización
vgv -n my_app -o ~/proj     # directorio de salida
vgv -n my_app --no-git      # sin git init
vgv -q -n my_app --flavors dev,prod   # elegir flavors sin interactivo
vgv --dry-run -n my_app     # preview sin crear archivos
vgv -h                      # help
vgv -v                      # versión + check de updates
vgv -u                      # auto-update (reinstala desde git)

# Subcomandos (ruteados en vgv_cli.dart ANTES del parseo de flags)
vgv gen feature <name>      # feature Clean Architecture completa (+ auto-wiring + build_runner)
vgv gen model <N> --from x.json     # model freezed + entity
vgv gen api <N> --from openapi.yaml # cliente tipado + models
vgv gen bloc|page|usecase …         # sub-generadores
vgv gen brick [name]        # renderiza TUS bricks de Mason (repo git)
vgv screenshots web         # editor visual en el browser
vgv screenshots frames --cloud      # biblioteca de frames desde el CDN → ~/.vgv/frames
vgv screenshots <manifest>  # render batch (Python + Pillow)
vgv doctor                  # chequeo del toolchain
vgv flutter [versión]       # qué Flutter usar (sin args) o migrar el proyecto a otra versión
vgv deps                    # audita los pins de dependencias vs pub.dev
vgv add <ci|flavors|fastlane|lefthook|fvm|icons|splash|seed|agents|window>  # suma UNA configuración a un proyecto YA existente
vgv config init|show        # presets (vgv.yaml / ~/.vgvrc)
```

Flags: `--help/-h`, `--version/-v`, `--update/-u`, `--quick/-q`, `--name/-n`, `--org`, `--output/-o`, `--flavors`, `--no-git`, `--dry-run`, `--fvm/--no-fvm`, `--flutter`, `--fastlane`, `--ci`.

`--flavors <lista>` (ej. `dev,staging,prod`) permite elegir flavors **sin** modo interactivo (por defecto los 3); tokens tolerantes (`dev/development`, `stg/stage/staging`, `prod/production`); token inválido → error + `exit(1)`. También sirve como pre-selección en modo interactivo (salta el prompt de flavors). Además `--org/-o/--no-git` ahora se honran aunque caigas a interactivo (antes se ignoraban).

---

## Stack del CLI

- Dart SDK `>=3.7.0 <4.0.0`
- Deps: `args`, `path`, `http`, `mason_logger` (UI de terminal estilo Mason), `image` (iconos por flavor + reescalado de frames), `yaml` (presets)
- Herramientas externas opcionales (se **instruye**, no se auto-instalan): `fvm` (SDK pineado), `mason` (bricks propios), `python3`+Pillow (screenshots), `ruby`+bundler (fastlane), `lefthook`, `cocoapods`
- Dev: `lints`, `test`
- **UI interactiva**: `cli_controller.dart` usa `mason_logger` (`prompt`, `confirm`, `chooseOne`, `chooseAny` multi-select ◉/◯, `progress`). Los prompts requieren un TTY real (no se pueden verificar con stdout redirigido).
- Tests en `test/` (30 archivos, 256 tests: project config, version checker, vgv config/presets, feature generator, model generator, api generator, flutter toolchain/FVM, add runner, dependency versions, cli controller exit codes, fastlane, polish generators, web database assets)
- CI: `.github/workflows/auto-version-bump.yml` (bump automático de versión con `[skip ci]` para evitar loops)

---

## Roadmap / trabajo en curso

### 1. Mejorar la UI de terminal (✅ HECHO)
Migrado de `interact` a **`mason_logger`** (el logger de Mason CLI, hecho por Very Good Ventures — mismo ecosistema que VGV). `cli_controller.dart` ahora usa `chooseOne`/`chooseAny` (multi-select estilo inquirer), `prompt`, `confirm` y `progress`. `interact` removido.

### 1.b Flavors nativos + entry points (EN CURSO — feature grande)
Configurar **flavors nativos reales** (Android `productFlavors` en `build.gradle.kts` + iOS build configs/schemes en `pbxproj`) con **bundleID distinto por flavor**, app name por flavor, y entry points cableados con `--flavor`. El prompt (`chooseAny`) permite elegir 3, 2 o 1 flavor. Referencia de la convención: **el proyecto JornaDay** (`/Users/victorsdd/Desktop/JornaDay`), creado con la versión buena del CLI que se perdió.

**Convención de flavors confirmada** (el bundleID que escribe el usuario ES production/base; los demás derivan sufijo). Base `com.test.app`:

| Flavor | flavorName (`--flavor`, gradle, iOS scheme) | entry point | bundleId | app name |
|--------|------|------|------|------|
| production | `prod` | `main_production.dart` | `com.test.app` (limpio) | Test App |
| dev | `dev` | `main_dev.dart` | `com.test.app.dev` | Test App Dev |
| staging | `staging` | `main_staging.dart` | `com.test.app.stage` | Test App Stage |

- Base id real = `${organizationName}.${projectName}` (así lo arma `flutter create --org`).
- Android: `flavorDimensions += "environment"`, `applicationIdSuffix` por flavor (prod sin sufijo), `resValue("string","app_name",...)`, y `AndroidManifest` con `android:label="@string/app_name"`.
- iOS: xcconfig `Debug/Release/Profile-<flavorName>.xcconfig` con `FLUTTER_TARGET`, `PRODUCT_BUNDLE_IDENTIFIER`, `BUNDLE_DISPLAY_NAME`; build configs en `pbxproj`; schemes `<flavorName>.xcscheme`.
- ⚠️ JornaDay tiene el Android editado a mano para **compartir** id (Firebase único) — eso NO es la base; la base usa sufijo por flavor.
- Hoy (antes de esto) solo había "entornos por código" (entry points + `AppEnvironment`), sin flavors nativos. Flutter local: 3.44.8, Android Kotlin DSL.
- Implementado: entidad `Flavor` (`project_config.dart`), prompt (`cli_controller.dart`), preview de bundle IDs en el resumen, inyección Android + **iOS** (`configureFlavors` en `file_system_datasource.dart`, llamado desde `project_repository_impl.dart` tras `flutter create`).
  - iOS: genera xcconfig `<BuildType>-<flavor>.xcconfig` (con `FLUTTER_TARGET`, `PRODUCT_BUNDLE_IDENTIFIER`, `BUNDLE_DISPLAY_NAME`), duplica las build configs Debug/Release/Profile → `-<flavor>` en las 3 config lists del `pbxproj` (bundle id por flavor solo en el target Runner), y crea schemes `<flavor>.xcscheme`. Ids de pbxproj generados con prefijo `FF` (sin colisión con flutter). **Validado con `xcodebuild -list`** (reconoce configs y schemes).
  - Parte 4 (✅): `launch.json` flavor-aware (una config por flavor×modo con `"args":["--flavor",...]`), poda de entry points `main_<f>.dart` no seleccionados, y "Next steps" del CLI con `flutter run --flavor`.
  - Parte 5 (✅) **verificación end-to-end con builds reales**: se generó `flavor_test` con el CLI (147s) y se compilaron ambas plataformas:
    - Android: `✓ app-dev-debug.apk` (flavor dev). **Requirió fix**: AGP 8+ necesita `buildFeatures { resValues = true }` para `resValue app_name` (sin eso el build falla). Ya inyectado.
    - iOS: `✓ Runner.app`, bundle `com.flavortest.flavorTest.dev` (flavor dev aplicado).
    - Chequeos confirmados en el proyecto generado: auth state con **freezed** (igual que JornaDay), build_runner generó `*.freezed.dart`/`*.g.dart`, capas de datos completas (data/domain/presentation en auth+home), states custom `core/states/tstateless.dart` + `tstatefull.dart`.

### 1.b.2 Pulido de flavors (2026-08-08, sobre feedback del usuario probando en iOS)
- **Fix display name iOS**: `flutter create` hardcodea `CFBundleDisplayName` → las 3 apps mostraban el mismo nombre. `configureFlavors` ahora parchea `Info.plist` a `$(BUNDLE_DISPLAY_NAME)` (lo controla el xcconfig por flavor). Android ya estaba bien (`resValue app_name`).
- **Iconos con banner diagonal por flavor** (`lib/core/utils/flavor_icon_generator.dart`, paquete `image`): dev/staging obtienen un ícono con **banner diagonal en la esquina inferior-derecha** ("DEV" rojo / "STAGING" ámbar); prod queda limpio. iOS: `AppIcon-<flavor>.appiconset` + `ASSETCATALOG_COMPILER_APPICON_NAME` por flavor. Android: `src/<flavor>/res/mipmap-*/ic_launcher.png` (merge por gradle). Se compone desde el master 1024 y se reescala.
- **Talker visible salvo en prod**: no había UI para ver logs. Se agregó un botón flotante (bug icon) que abre `TalkerScreen` vía `AppRoutes.navigator`, mostrado solo si `!AppConfiguration.isProduction`. `TalkerService.instance` hace lazy-init (no crashea). En el template (`_main_dart` builder + `AppRoutes.navigator`, widget `_TalkerOverlay`).
  - ⚠️ El FAB va en el `builder` del `MaterialApp` (sobre el Navigator) → **sin `tooltip`** (crashea con "No Overlay widget found"); se **oculta** mientras el `TalkerScreen` está abierto; y es **arrastrable** (tap = abre, long-press + mover = reubica, `onLongPressMoveUpdate` clamp a la pantalla).

**Fixes post-prueba en iOS real (2026-08-08):**
- **Icono no mostraba banner**: `flutter create` pone `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` **directo en el pbxproj**, que **pisa** al xcconfig. Fix: setear el ícono por flavor (`AppIcon-<flavor>`) en las build configs del target Runner en el `pbxproj` (no solo en xcconfig).
- **Bundle id doble** (`com.test2` → `com.test2.test2`): `flutter create --org` siempre agrega el projectName. Fix: `ProjectConfig.organizationForCreate` quita el `.<projectName>` final si la org ya termina en él → base = `com.test2`. `baseBundleId` es la fuente para el preview y los sufijos.
- **Update con spinner real** (`vgv -u`): reemplazado el print-based por `mason_logger` `progress` animado durante el `activate` async (v1.10.53).

### 1.c Bug hunt del CLI (feature #9) — hallazgos y estado
Análisis exhaustivo del CLI (2026-08-07). Arreglados:
- **P1** `-o/--output` se ignoraba (proyecto siempre en CWD) → `createProject` ahora hace `Directory.current = outputDir`.
- **P1** `--no-git` no hacía nada y además `flutter create` no inicializa git → nuevo `initializeGit` (git init + add) que corre salvo `--no-git`.
- **P2** flavors en proyectos web/desktop-only rompían (`--flavor` no soportado) → `launch.json` y hints omiten `--flavor` si no hay mobile (`ProjectConfig.usesNativeFlavors`).
- **P2** `addDependencies` corrompía el pubspec (metía el SDK de flutter y `cupertino_icons` bajo `dev_dependencies`) → reescrito para insertar tras cada header de sección preservando lo existente.
- **P2** Android `resValues` (ver Parte 5).
- **P3** regex de org aceptaba puntos consecutivos (`com..x`) → corregida; `compareVersions` podía lanzar `FormatException` → parseo defensivo; `getLatestCLIVersion` sin timeout → timeout 10s.

También arreglados en una 2ª pasada:
- **P2** reporte de éxito engañoso → `runBuildRunner`/`generateLocalizationFiles` ahora devuelven bool; `createProject` retorna `List<String>` de warnings y el CLI los muestra (ya no dice "success" a secas si falló codegen/l10n).
- **P2** sin pre-check de Flutter → el controller llama `isFlutterInstalled()` antes de generar y aborta con mensaje claro.
- **P3** barra de progreso falsa en `vgv -u` (imprimía "All steps completed" ANTES del `activate` real) → reemplazada por estado honesto.

Verificado end-to-end con el CLI corregido (proyecto `verify_app` regenerado): git init OK, pubspec bien formado, `✓ app-dev-debug.apk`.

Pendientes menores de esa pasada: ✅ todos resueltos. Los use cases de dominio muertos y `VersionChecker._latestVersions` se borraron en `cce9082`; `-o`/`--org` sin `-n` ahora se respetan en modo interactivo (y sin terminal dan un error claro, ver #21).

### 2. Bugs al actualizar
Al hacer `vgv -u` había bugs. Revisar el flujo de update en `lib/vgv_cli.dart` (`_updateCLI`, `_checkForUpdates`, `_showUpdateProgress`) y `version_checker.dart`.

**Causa raíz (con evidencia, 2026-08-07):** no hay una fuente única de verdad de versión y discrepan entre sí:
- `main` pubspec → **1.10.49** (bump `d8dfebb`, 2026-03-08, **sin tag ni release**)
- último git tag / GitHub Release → **v1.10.48** (2026-03-07)
- pub.dev → **1.10.41** (muy atrasado)

El `[skip ci]` del fix `977bd56` (para cortar el loop infinito del bump) también evitó que se tagueara/publicara el bump final → por eso 1.10.49 quedó sin tag/release. `getLatestCLIVersion()` lee releases (1.10.48) y `getLatestCLIVersionFromGit()` lee main pubspec (1.10.49) → inconsistencia. Además `getCurrentVersion()` lee primero `~/.vgv_version` (caché que queda viejo y tapa la versión real) y su fallback "dev mode" lee el pubspec del **CWD** (no el del CLI). Al actualizar, guarda la versión *esperada del remoto*, no la *realmente instalada*.

**Fix aplicado (✅):**
- **Versión horneada como fuente única**: `lib/src/version.dart` con `const packageVersion` (generado por `tool/generate_version.dart` desde pubspec). `VersionChecker.getCurrentVersion()` ahora devuelve esa constante. Eliminado el frágil `~/.vgv_version` (que quedaba viejo y tapaba la versión real) y el fallback al pubspec del CWD.
- **Canal canónico único**: `getLatestCLIVersionAny()` lee el `pubspec` de `main` (lo que instala `vgv -u`); GitHub Releases queda solo como fallback. Se acabó la discrepancia releases vs main.
- **CI**: el workflow `auto-version-bump.yml` ahora sincroniza `lib/src/version.dart` (via sed) al hacer bump y lo incluye en el commit del bump.
- Limpieza en `vgv_cli.dart`: quitado `_initializeVersionFile`, los `saveInstalledVersion` y el fallback muerto `1.0.0`.
- Verificado: `vgv -v` → current 1.10.39 (horneada) / latest 1.10.49 (git main). 31 tests pasan.

**Nota (lag de tag/release, no crítico):** el job de release taguea la versión actual del pubspec en el siguiente push que NO sea de bump; por eso el último tag/release (v1.10.48) va una versión detrás del pubspec de main (1.10.49). Ya no afecta al CLI porque "latest" se lee de main, no de releases. `develop` (1.10.39) está detrás de `main` (1.10.49) — otro efecto del auto-bump en main sin merge-back a develop.

### 1.d Fastlane full-configurado (✅ HECHO, 2026-08-08)
Prompt opcional en interactivo (solo si hay mobile): "¿Configurar Fastlane?". Genera (estilo JornaDay, con el **bundleId que escribió el usuario** = `baseBundleId` + sufijos por flavor):
- `Gemfile` (fastlane vía Bundler — sin install global).
- `android/fastlane/`: `Appfile` (package_name = prod id), `Fastfile` (lanes `deploy_<flavor>` → track internal/production con rollout 10% en prod, `next_build_info`), `Pluginfile`, `metadata/android/{en-US,es-ES}/` (title/short/full/changelogs) + `images/` (phone/tablet/feature/icon + README).
- `ios/fastlane/`: `Appfile` (app_identifier), `Fastfile` (lane `beta` → TestFlight), `metadata/en-US/`.
- `fastlane-config.md` en la raíz: pasos claros y específicos (prerequisitos ruby/bundler, service account de Play, signing, API key de App Store, dónde poner screenshots).
- `.gitignore`: ignora secretos (`google-play-service-account.json`, `*.p8/.p12`, `vendor/`).
- Tras crear, el CLI **detecta** ruby/bundler/brew e imprime estado + próximos comandos (`bundle install`, `bundle exec fastlane deploy_dev`). **No** auto-instala Homebrew (necesita sudo) — instruye.
- Código: `ProjectConfig.includeFastlane`, prompt en `cli_controller.dart`, `core/utils/fastlane_generator.dart`, llamado desde `project_repository_impl.dart` antes del git init.
- Verificado: genera estructura correcta con bundle ids por flavor. ✅ Flag `--fastlane` agregado (#22). Pendiente: verificación con `bundle install`/`fastlane` real (necesita credenciales de las stores).

### 1.e Reglas para agentes de IA (✅ HECHO, 2026-08-08)
Prompt: "¿Usás un agente de IA?" → si sí, multi-select de agentes → genera un archivo de reglas por agente (mismo contenido) con las convenciones del CLI: Clean Architecture, BLoC+freezed, `TStateless`/`TStatefull` (nada de `setState` — BLoC para estado compartido, `ValueNotifier` para local), freezed en modelos/entidades, intl_utils, GoRouter, get_it. Archivos: `CLAUDE.md`, `.cursorrules`, `.github/copilot-instructions.md`, `GEMINI.md`, `.windsurfrules`, `AGENTS.md`. Código: enum `AiAgent` + `ProjectConfig.aiAgents` + `core/utils/agent_rules_generator.dart`.

### 3. `vgv screenshots` — capturas para las stores (✅ motor + comando)
Comando **standalone** que enmarca capturas crudas en imágenes de marketing tipo App Store / Play Store (frames realistas + fondo + texto, estilo appscreens.com). **Funciona en cualquier proyecto Flutter** (no solo los generados por el CLI); input = PNGs crudos + un `manifest.json`.

- **Motor**: Python + **Pillow** (elegido sobre el paquete Dart `image` porque los fonts bitmap de `image` no renderizan acentos — á/ñ salían como huecos). Pillow usa TTF reales (`HelveticaNeue.ttc`/`Arial.ttf`) → acentos perfectos.
- **Fuente única**: `tool/frame_screenshots.py`. Se embebe en `lib/core/templates/screenshot_script.dart` como **base64** (via `tool/generate_screenshot_script.dart`) para que el CLI instalado global pueda escribirlo a temp y correrlo. Regenerar: `dart run tool/generate_screenshot_script.dart`.
- **Comando** (`lib/core/utils/screenshot_runner.dart`, ruteado en `vgv_cli.dart` como subcomando posicional antes del parseo de flags):
  - `vgv screenshots --init [dir]` → scaffoldea `raw/`, `out/`, `manifest.json` + `README.md`.
  - `vgv screenshots <manifest>` → detecta `python3` + Pillow (si faltan, **instruye** cómo instalar, no auto-instala), escribe el script a temp y renderiza.
- **Devices**: `iphone` (Dynamic Island), `android` (hole-punch), `ipad`, `macbook`, `desktop` (traffic lights). **Templates**: `poster` (frame + texto), `hero` (ícono + tagline), `frame` (solo frame), `feature_graphic` (banner Play Store 1024×500: ícono + título + tagline, `device` se ignora).
- **Manifest**: lista de items `{device,type,src,out,headline,subtitle,accent,bg}`. En `headline`, envolver palabras en `**dobles asteriscos**` las pinta con `accent`. Override de tamaño exacto por item: `width`+`height` o `size:[w,h]`.
- **Tamaños de store (verificados contra docs oficiales, no asumidos)**: defaults ya aceptados — iPhone 1290×2796 (slot 6.7"/6.9"; alt. 1260×2736 / 1320×2868), iPad 2048×2732 (12.9"; 13"=2064×2752), Android phone 1080×1920 (Play recomienda 9:16, min 320/max 3840, max ≤ 2× min), feature graphic 1024×500 fijo. Salida **RGB sin alpha** (requisito de ambas stores). Cualquiera se puede sobrescribir con `width`/`height`/`size`.
- Verificado end-to-end (`dart run bin/vgv.dart screenshots manifest.json` → 3 PNGs iPhone/Android con acentos, frames realistas, gradiente+glow). `analyze` limpio, 23 tests pasan.
- Futuro (pedido del usuario): más templates/opciones y ligarlo a una web editora (en Flutter) para editar texto/fondo/plantilla.

### 4. `vgv gen feature <name>` — scaffold de features (✅ HECHO)
Genera una **feature completa Clean Architecture** en `lib/features/<name>/` dentro de un proyecto existente (detecta `pubspec.yaml`). Basado en el brick **`feature_structure`** del autor (repo `victorsdd01/flutter_bricks`), pero adaptado al **estilo del proyecto que genera vgv** para que **compile**: imports **relativos** (no barrels `core.dart`), páginas `TStateless<Bloc>` / `TStateful<Page,Bloc>` con `bodyWidget(context, theme, S)`, bloc `HydratedBloc` + **freezed** (status/successStatus/errorStatus + `Failure?`), `dartz` `Either/Failure` (`ServerFailure`/`CacheFailure`), y DI con `Injector.get<T>()`.

- Estructura: `domain/{repositories,use_cases}`, `data/{datasources/{local,remote},repositories}`, `presentation/{blocs/<f>_bloc/{bloc,event,state},blocs.dart, pages/<page>_page.dart}`.
- Flags: `--no-bloc`, `--bloc-name <N>`, `--no-page`, `--page-name <N>`, `--stateful`, `--no-bloc-in-page`, `-y/--yes` (no-interactivo), `-f/--force`. Prompts interactivos (mason_logger) si falta info y hay TTY.
- Página sin bloc → `TStateless<Null>` / `TStateful<..,Null>` con `bloc => null`.
- Tras generar, imprime **next steps**: registrar DS/repo/usecases/bloc en `application/injector.dart`, agregar ruta en `application/routes/routes.dart`, y correr `build_runner`.
- Código: `core/utils/recase.dart` (snake/pascal/camel), `core/utils/feature_generator.dart` (build → `Map<path,content>`, testeable), `core/utils/gen_runner.dart` (ruteo `gen <sub>` + prompts + escritura + reporte). Ruteado en `vgv_cli.dart` como subcomando `gen` antes del parseo de flags.
- Verificado: genera 10 archivos (feature completa) y variantes (sin bloc/stateful/sin page) — `dart format` valida sintaxis, sin placeholders. `analyze` limpio, 31 tests (incluye `test/feature_generator_test.dart`).
- **Pendiente**: auto-wiring opcional de DI/rutas.

### 5. `vgv gen model <Name> --from <file.json>` — model+entity desde JSON (✅ HECHO)
Genera un **model freezed** (con `fromJson`) + una **entity** de dominio (con `fromJson` + `fromModel`) a partir de un JSON de ejemplo, estilo `user_model.dart`/`user_entity.dart` de vgv.
- Inferencia de tipos: `String/int/double/bool`; `null` → campo `dynamic` nullable; **objetos anidados** → clases freezed anidadas (`AddressModel`/`GeoModel`…); **arrays de objetos** → `List<ElementModel>` con clase de elemento singularizada (`orders` → `OrderModel`) y `fromModel` recursivo (`.map(OrderEntity.fromModel).toList()`); arrays de primitivos → `List<primitive>`.
- `--feature <f>` → `lib/features/<f>/{data/models,domain/entities}` (entity importa el model relativo); sin feature → `lib/models/`. Flags: `--from`, `--feature`, `-f/--force`, `-y/--yes`. Prompts si falta info y hay TTY.
- Código: `core/utils/model_generator.dart` (build → `Map<path,content>`, testeable) + subcomando `model` en `gen_runner.dart`.
- Verificado con JSON anidado (objeto+geo anidado+array de objetos+primitivos+null): `dart format` valida sintaxis. `analyze` limpio, 37 tests (incluye `test/model_generator_test.dart`).

### 6. Presets / config file (`vgv.yaml` / `~/.vgvrc`) (✅ HECHO)
Para no re-tipear flags. `VgvConfig.load()` (`core/utils/vgv_config.dart`, dep `yaml`) mergea `~/.vgvrc` (global) + `./vgv.yaml` (proyecto, override). Precedencia: **flags > vgv.yaml > ~/.vgvrc**.
- Claves soportadas (las que se propagan por flags): `org` (alias `organization`), `output`, `flavors` (lista `[dev,prod]` o string `dev,prod`), `git` (bool). Tokens de flavor inválidos y claves desconocidas se ignoran (parseo defensivo, nunca lanza).
- Comando: `vgv config init [--global] [--force]` (escribe template comentado; no pisa sin `--force`), `vgv config show` (presets efectivos). Ruteado como subcomando `config` en `vgv_cli.dart`; el fallback se aplica en `run()` (usa `wasParsed('no-git')` para no pisar el flag).
- Verificado: `config init/show` + `--dry-run -n test_app` toma `org` del preset. 42 tests (incluye `test/vgv_config_test.dart`), `analyze` limpio.
- **Futuro**: extender presets a fastlane/aiAgents (hoy son prompts interactivos en el controller).

### 7. lefthook git hooks (✅ HECHO)
Prompt opcional (platform-agnostic): "¿Add lefthook git hooks?". Genera `lefthook.yml` en la raíz del proyecto: `pre-commit` (`dart format --set-exit-if-changed {staged_files}` con `stage_fixed`, `dart analyze --fatal-infos`) + `pre-push` (`flutter test`). Tras crear, el CLI detecta `lefthook` e imprime cómo instalarlo (`brew install lefthook` / `dart pub global activate lefthook`) + `lefthook install` (no auto-instala). Código: `ProjectConfig.includeLefthook`, prompt `_getLefthookChoice` + `_reportLefthookTooling` en `cli_controller.dart`, `core/utils/lefthook_generator.dart`, llamado en `project_repository_impl.dart`.

### 8. `vgv doctor` (✅ HECHO)
Chequeo read-only del toolchain: **Core** (flutter/dart/git) + **Optional** por feature (python3+Pillow → screenshots, ruby+bundler → fastlane, lefthook → hooks, cocoapods en macOS → iOS/macOS). Imprime ✓/• + versión o hint de instalación. Sale 1 si falta Flutter. `vgv doctor` o `vgv --doctor`. Código: `core/utils/doctor_runner.dart`, ruteado en `vgv_cli.dart`. Verificado en la máquina del autor (detecta Flutter 3.44.8, Dart 3.12.2, Pillow 11.3.0, lefthook, cocoapods, etc.).

### 9. UI responsive del proyecto generado (✅ HECHO)
En desktop/web el form de login/register se estiraba de borde a borde (botón de 2000px). Se agregó `ResponsiveCenter` (`shared/widgets/responsive_center.dart`, exportado en `widgets.dart`): `Align(topCenter) + ConstrainedBox(maxWidth: 460) + Padding`. Es **por ancho disponible** (no por plataforma) → cubre desktop + web + tablets y se adapta al **resize** de la ventana. Login y register envuelven su body en él. En template_contents.dart: nuevo const + registro en el map + export; imports relativos `../../../../shared/widgets/responsive_center.dart`. Verificado: proyecto generado pasa `flutter analyze` (solo infos preexistentes), `dart format` limpio. **Pendiente opcional**: aplicar el mismo wrap a home/settings (hoy son ListViews que también se estiran).

### 10. Tanda grande de valor (11 features, ✅ HECHO)
Todas verificadas (`analyze` limpio, 49 tests; los proyectos generados pasan `flutter analyze` sin warnings/errores). Commits `3a95363`..`416d9f3` en `develop`.

**Screenshots (motor `tool/frame_screenshots.py`, re-embebido en base64):**
- Template `duo` (dos devices lado a lado, `src2`), presets de gradiente (`preset`: ocean/sunset/grape/forest/mono/gold), **fondo con imagen** (`bg` = path → cover + scrim), **multi-idioma** (`locales` map → una imagen por idioma con `{locale}` en `out` o subcarpeta).
- `vgv screenshots capture --init|<test>`: harness golden que renderiza pantallas a tamaños exactos → PNGs crudos (`flutter test --update-goldens`), luego se enmarcan.

**Generadores (`gen`):**
- **Auto-wiring** en `gen feature`: registra DS/repo/usecases/bloc en `application/injector.dart` (anclas `_registerXxx() {`) + import/const/GoRoute en `routes.dart` (anclas `class Routes {`, `const Routes._();`, `routes: <RouteBase>[`). `--no-wire` para saltar; si no hay anclas vgv → imprime pasos. Fix: `// ignore_for_file: invalid_annotation_target` en states generados.
- **Sub-generadores**: `gen bloc <N> --feature <f>`, `gen page <N> --feature <f>` (`--stateful`/`--bloc`), `gen usecase <feature>`. (`FeatureGenerator.buildBloc/buildPage/buildUseCases`).
- **`gen api <N> --from <openapi.json|yaml>`** (`core/utils/api_generator.dart`): schemas→models freezed (required/nullable, `$ref`, arrays, date-time→DateTime, snake→`@JsonKey`), paths→client tipado con bodies stub. `--feature` o `lib/api/<n>/`.

**Proyecto generado (branding & plataforma, post-procesadores en `project_repository_impl` tras generar; `pubGet` extra si agregan deps):**
- **Seed color** (`ThemeSeedGenerator`): prompt de hex → `theme.dart` usa `ColorScheme.fromSeed(Color(0xFF..))` light+dark.
- **Icon set** (`IconSetGenerator`, `polish_generators.dart`): master 1024 → copia a `assets/icon/` + `flutter_launcher_icons.yaml` por plataforma + dev dep (desde #26 se genera al crear el proyecto).
- **Splash** (`SplashGenerator`): `flutter_native_splash.yaml` (color seed + icono) + dev dep (instruye `:create`).
- **Desktop window** (`DesktopWindowGenerator`): `window_manager` en `main.dart` (min size + título) para desktop.
- **Adaptive navigation shell**: `application/app_shell.dart` (`NavigationRail` ancho / `NavigationBar` mobile por ancho) + `StatefulShellRoute.indexedStack` con branches home/settings; settings pasó de popup de Home a tab. go_router ^16.
- **UI responsive** (`ResponsiveCenter` en `shared/widgets/`): login/register (max 460) y settings (max 640) centrados/acotados en desktop/web; home ya centrado.

Prompts nuevos en `cli_controller.dart`: `_getSeedColor`, `_getIconMaster` (path absoluto resuelto antes de cambiar CWD), `_getSplashChoice`, `_getDesktopWindowChoice(platforms)`. Campos nuevos en `ProjectConfig`: `seedColorHex`, `iconMasterPath`, `includeSplash`, `desktopWindow`.

### 11. `vgv screenshots web` — editor visual en el browser (✅ HECHO)
Alternativa al motor Python: un **editor Canvas en el navegador**, servido por un **mini server local** (sin login, sin backend, offline). `screenshot_web.dart` (`ScreenshotWebServer`) levanta `HttpServer` en `127.0.0.1`, sirve el editor (`GET /`), lista raw (`GET /api/raw` desde `--raw <dir>`), sirve imágenes (`GET /raw/<f>`), y recibe el PNG renderizado (`POST /api/save`) escribiéndolo en `out/`. El "link" CLI↔web es localhost.
- Editor: `tool/screenshot_editor.html` (HTML+CSS+JS+Canvas, editable), embebido en base64 en `lib/core/templates/screenshot_editor_html.dart` vía `tool/generate_editor_html.dart` (regenerar: `dart run tool/generate_editor_html.dart`).
- Devices iPhone/Android/iPad **dibujados por código** en Canvas (frames premium, sin assets con licencia dudosa). Templates poster/hero/frame/feature_graphic. Controles: headline/subtitle (con `**acento**`), color/presets/gradiente o **imagen de fondo**, **drag** del device, upload de screenshot o pick de `--raw`. Botones Download y "Save to project (out/)".
- **Frames reales (Device frame → Image)**: `detectFrameScreen()` hace flood-fill de transparencia desde los bordes → el hueco transparente encerrado = pantalla; compone la captura ahí y dibuja el frame encima. Funciona con cualquier frame PNG de pantalla transparente (Apple Product Bezels, Google Device Art, kits Figma). **No se embebe nada con copyright** — el user carga su frame (licencia entre el user y el proveedor; los Product Bezels de Apple NO se pueden redistribuir en el paquete, pero el user sí puede usarlos localmente). Built-in queda code-drawn/CC0.
- **`--frames <dir>`**: carpeta local de frames del usuario → el server los lista (`GET /api/frames`, sirve `/frames/<f>`) y el editor los muestra como thumbs seleccionables (modo Image). Los assets viven solo en la máquina del user, nunca en el paquete. (Distinción legal clave: embeber en el paquete = redistribución prohibida; leer de carpeta local del user = OK.)
- Ruteado en `screenshot_runner.dart` como subcomando `web`. El motor por manifest (Python) queda para CI/headless.
- Verificado end-to-end en el browser (in-app): sirve, lista raw, compone la captura en el frame, y `POST /api/save` escribe el PNG. `analyze` limpio, 49 tests.
- **Futuro (pedido del usuario)**: más plantillas/efectos, mockups PNG reales, y eventualmente deploy público con cuentas (Pattern C).

### 12. Fix multi-select + wizard review-and-edit (✅ HECHO)
- **Multi-select sin apilar**: los `chooseAny` de mason_logger (flavors, agentes IA, custom platforms) apilaban en Terminal.app (usan guardar/restaurar cursor). Reemplazados por `_selectMany` en `cli_controller.dart` (render con **movimiento relativo** + clear-to-end, flechas/j/k, espacio togglea, fallback numérico sin TTY) — mismo enfoque que el `_selectOne` de plataformas.
- **Review & edit en el resumen**: tras el summary, `_selectOne` de Crear / Cambiar algo / Cancelar; "Cambiar algo" abre un menú de campos (name/org/platforms/flavors/fastlane/lefthook/seed/icon/splash/window/agents/linter/← Back) y re-pregunta ese campo, reconstruyendo el config en un loop (`buildConfig()` closure). No más reiniciar todo por un error.

### 13. Editor web — paridad con el motor (✅ parcial)
Al editor (`tool/screenshot_editor.html`, re-embebido) se le agregó el template **`duo`** (dos devices code-drawn lado a lado, con segundo screenshot `pickShot2`) y un **selector de tamaño de salida** (`SIZES`: presets store-exactos iPhone/iPad/Android + Custom `width`/`height`), que setea `state.sizeOverride` y ajusta el canvas. Verificado en browser (duo compone, override 1290×2796/1080×1920). **Pendiente de paridad**: frame real en feature_graphic (multi-idioma ✅ en #22).

### 14. Frames reales built-in (Apple) (✅ HECHO)
Los Product Bezels de Apple vienen como `.dmg` con SLA (carpeta `PNG/` adentro). Pipeline: PNGs curados en `tool/frames_builtin/` → `tool/generate_builtin_frames.dart` (redimensiona ≤1200, preserva pantalla transparente, base64) → `lib/core/templates/builtin_frames.dart`. El server los sirve en `/api/frames` (con `credit`) + `/builtin/<i>`; el editor los lista como thumbs y muestra el crédito. Set inicial: iPhone 17 Pro, iPad Pro 13", MacBook Pro. **Atribución**: `NOTICE` en el repo + línea en el editor ("Device frames © Apple Inc. Used with permission…"). El usuario confirmó permiso con soporte de Apple; no reclamar como propios. TCC de macOS bloquea `~/Downloads` (por eso se copian desde `~/Desktop`).

### 15. Frames: bundle amplio + biblioteca local (✅ HECHO, 2026-08-22)
Decisión del usuario tras ver los números: el set completo de Apple Product Bezels que descargó son **178 frames / ~130 MB** → **imposible bundlear todo** (base64 full-calidad ~104 MB > tope 100 MB/versión de pub.dev; reescalado fuerte = frames blandos a tamaño store). Solución elegida: **bundle amplio curado + biblioteca local**.
- **Bundle curado (~38)**: `tool/frames_builtin/` ahora tiene ~38 PNGs curados (Portrait primero, 1-2 colores por modelo popular, iPhone/iPad/Watch/MacBook/iMac/Studio Display/Apple TV), reescalados a 1200 → `builtin_frames.dart` (~6.2 MB base64, viaja a todos). Reemplazó el set inicial de 10.
- **Biblioteca local `~/.vgv/frames`**: comando nuevo **`vgv screenshots frames <dir>`** (`lib/core/utils/frames_extractor.dart`, ruteado en `screenshot_runner.dart`). Monta los `.dmg` (macOS, `printf 'Y\n' | hdiutil attach … -mountpoint`, auto-acepta SLA), extrae los PNGs bajo `PNG/`, reescala ≤2000 (paquete `image`, alpha preservado) y escribe a `~/.vgv/frames` (default = `defaultFramesDir()` en `screenshot_web.dart`). También acepta carpetas de `.png` sueltos (cross-platform). El server **auto-carga** `~/.vgv/frames` en `/api/frames` (mergea `--frames` + biblioteca + built-in, dedup, ordenado, con `credit`) y sirve `/frames/<name>` desde cualquiera de los dos dirs. Full calidad sin inflar el paquete publicado.
- **Editor**: cada thumb muestra su **nombre** (`.cap`), y las **chips de device filtran** los frames (`frameCategory(name)` + `filterFrames()`): iPhone→solo iPhones, iPad→iPads, etc.; Mac/iMac/Studio Display/Apple TV caen bajo la chip **MacBook**; hint de vacío (`frame_empty`, i18n EN/ES) cuando un device no tiene frames. Re-embebido (`generate_editor_html.dart`).
- Verificado end-to-end en browser: 178 en `/api/frames`, filtro iPad → 40 thumbs (solo ipad) con labels, canvas store-exacto 2064×2752 al elegir un iPad, frame real compone. Comando `frames` probado con `.dmg` reales (monta, SLA, extrae, nombres correctos). `analyze` limpio, 49 tests. `.pubignore` (tool/, test/) mantiene el paquete liviano.

### 16. Biblioteca de frames en la nube (`--cloud`) (✅ HECHO, 2026-08-22)
Para que **todos** tengan los 178 sin bundlear ~130 MB: repo público aparte **`victorsdd01/vgv_cli_frames`** (creado con `gh`) con `frames/` (178 PNG ≤2000px) + `manifest.json` (`{version,base,credit,count,frames:[{name,file,category}]}`) + `NOTICE`/`README` de atribución, tag **`v1`**, servido por **jsDelivr** (`https://cdn.jsdelivr.net/gh/victorsdd01/vgv_cli_frames@v1/...`). jsDelivr **solo sirve repos públicos** (privado no sirve; token en el CLI publicado = mala práctica). El upload lo hizo **el usuario** (el classifier me bloquea publicar assets de Apple; le pasé los comandos: `gh auth setup-git` para el credential helper, commit, push, tag).
- Comando: **`vgv screenshots frames --cloud`** (`frames_extractor.dart`, const `cloudFramesManifestUrl`) baja el manifest → descarga cada frame a `~/.vgv/frames` (default `defaultFramesDir()`), **saltea los ya presentes** (re-run rellena huecos), `--force` re-baja, **3 reintentos** por archivo con backoff (jsDelivr tira algunos en ráfaga). Verificado end-to-end: 155/178 en el 1er run (23 fallaron por ráfaga), re-run bajó los 23 ("155 already present") → 178/178, PNGs válidos RGBA alpha 2000px. `analyze` limpio, 49 tests.
- Editor: el empty-state ahora sugiere `vgv screenshots frames --cloud`. Descarga es secuencial (~1-2/s); para config inicial ok. **Futuro**: descargas en paralelo; que el editor liste directo del CDN sin bajar.

### 17. Limpieza de docs + artefactos (✅ HECHO, 2026-09-20)
- **`USAGE.md` alineado**: quitadas las opciones obsoletas de state management (Cubit/Provider) — el stack es **fijo** (BLoC+Freezed+Clean Arch+GoRouter+intl_utils). Prompts y ejemplo reescritos a lo que el CLI realmente pregunta (platforms, flavors nativos, fastlane, lefthook, seed, icon, splash, desktop window, AI agents, linter) + review-and-edit. Nueva sección de flags no-interactivos y comandos `gen`/`screenshots`/`doctor`/`config`. Estructura del proyecto generado corregida (`application/`, `features/<f>/{domain,data,presentation}`, `main_<flavor>.dart`).
- **Artefactos de build**: ya no existen — `lib/core/templates/blocs/build/` no está en disco ni trackeado (0 archivos), y `.gitignore` cubre `build/` + `.dart_tool/`. Sin cruft trackeado (ni `.DS_Store`/`.freezed.dart`/`.g.dart`/`.log`).

### 18. Merge-back de `main` → `develop` (⚠️ recurrente, resuelto 2026-09-21)
El auto-bump commitea en `main` (pubspec + `lib/src/version.dart` + headers de versión en `CHANGELOG.md`) y **nunca vuelve a `develop`** → develop se atrasa y el siguiente PR develop→main sale **con conflictos** (pasó en el PR #82: develop 1.10.55 vs main 1.10.62).
- **Fix**: `git merge origin/main` en `develop` antes de abrir/actualizar el PR. `pubspec.yaml` y `version.dart` auto-mergean a la versión de main; **`CHANGELOG.md` siempre choca** porque ambos insertan justo debajo de `## [Unreleased]`.
- **Cómo resolver el CHANGELOG**: dejar el contenido rico de develop bajo `## [Unreleased]` y mover los headers de versión que trae main (`## [1.10.xx]` con los stubs "Merge pull request") **abajo**, antes del primer header de versión que ya tenía develop. Nunca borrar ninguno de los dos lados.
- **Recomendación a futuro**: hacer el merge-back apenas se publica (o que el workflow abra un PR main→develop automático) para no acumular divergencia.

### 19. FVM + refresh de dependencias + bricks propios (✅ HECHO, 2026-09-21)
Pedido del usuario (usa FVM; notó paquetes atrasados; quiere usar sus bricks). Las tres verificadas **E2E real** (proyecto temporal → pub get → build_runner → `flutter analyze` → `flutter build apk`).

**FVM** (`core/utils/flutter_toolchain.dart` + `core/utils/fvm_generator.dart`)
- Antes `flutter`/`dart` estaban hardcodeados en ~8 llamadas → un proyecto pineado con FVM compilaba con el SDK global. Ahora `FlutterToolchain` resuelve: `--fvm`/`--no-fvm` mandan; si no, auto-detecta (`fvm` en PATH + `.fvmrc`/`.fvm/`). Inyectado por DI (`DependencyInjection.initialize(toolchain:)`, re-inicializado en `run()` tras parsear args).
- Con FVM el proyecto generado queda **pineado**: `.fvmrc` (via `pinSdk`, justo tras `flutter create`) + `dart.flutterSdkPath` y `.fvm/` ignorado (via `configureEditor`, **después** de `createVSCodeLaunchConfig`/`createGitIgnore` — ⚠️ si corre antes, esos pasos lo pisan; ese bug lo detectó el E2E).
- La versión global de FVM se detecta por el symlink `~/fvm/default` (el JSON de `fvm api list` **no** trae la clave `global`). `vgv doctor` reporta fvm + versión pineada. Clave `fvm:` en `vgv.yaml`.

**Dependencias** (`core/templates/dependency_versions.dart` = fuente única; `addDependencies` renderiza con `_pinned()`)
- ⚠️ **Lección central: "lo último de pub.dev" ≠ "lo instalable".** Hay tres trampas, y las tres las encontró el E2E, no el análisis estático:
  1. **SDK de Dart**: freezed 4 exige Dart ≥3.13; Flutter 3.44.8 trae **3.12.2** → queda en `^3.2.5`.
  2. **Pins del SDK de Flutter**: Flutter fija `meta 1.18.0`, lo que capa `analyzer` → `build_runner` ≤2.15.1 y `drift_dev` ≤2.34 (freezed 3 pide analyzer ≤12 y drift_dev 2.35 pide ≥13: incompatibles entre sí).
  3. **Falla solo en compilación**: `go_router 18` arrastra `material_ui`/`cupertino_ui`, que usan `awaitNotRequired` (meta nuevo) → **resuelve y pasa `flutter analyze`, y recién revienta en el build del APK**. Por eso queda en `^17.5.0`.
- Método correcto para re-pinear: poner las deps en `any` en un proyecto de prueba, `flutter pub get`, y leer las versiones reales del `pubspec.lock` (ojo: preservar `environment: sdk`, y usar caret para que pub pueda retroceder — forzar `^2.35.0` en drift_dev fue lo que rompió).
- `sqlite3_flutter_libs` quedó **EOL** ("update to version 3.x of package:sqlite3") → reemplazado por `sqlite3 ^3.5.2`, que trae el nativo por **Dart native assets** (`hooks`/`code_assets`/`native_toolchain_c`).
- Ajustes de template que exigieron los bumps: uniones freezed pasan a **`sealed class`** (freezed 3+; los `abstract class` con factories nombrados como `.fromJson`/`.fromModel` están bien), y `AndroidOptions()` sin `encryptedSharedPreferences` (flutter_secure_storage 10+ cifra por defecto).
- Comando nuevo **`vgv deps`** (`core/utils/deps_runner.dart`): compara los pins contra pub.dev y lista lo atrasado, con la advertencia de verificar con build real.

**Bricks propios** (`core/utils/brick_runner.dart`, subcomando `gen brick`)
- `vgv gen brick [name] [--url --ref --path -o -c]`. Sin nombre: clona shallow y **lista los bricks** del repo (dirs con `brick.yaml`) para elegir. Defaults recordados en `vgv.yaml` bajo `bricks: {url, ref}`.
- Render delegado al **`mason` CLI** (si falta, instruye `dart pub global activate mason_cli`, igual que hacemos con python/ruby/lefthook). `mason add` se hace **global** (`-g`) porque el local exige un `mason.yaml` en el repo del usuario; y se corre `mason remove -g` antes para que sea **idempotente** (si no, mason prompt-ea "ya existe"). `mason make` va con `inheritStdio` para que los prompts del brick funcionen; `-c <json>` permite usarlo en CI.
- ⚠️ `stdin.hasTerminal` puede dar `true` con stdin redirigido y `chooseOne`/`prompt` tiran `StdinException` → los prompts están envueltos y degradan al modo no-interactivo.
- Verificado con el repo real del usuario (`victorsdd01/flutter_bricks`): listó `base_page`, `bloc_with_freezed`, `feature_structure` y renderizó `base_page` con vars sustituidas.

**Arreglo de los bricks del usuario** (repo aparte `victorsdd01/flutter_bricks`, commit `07b313f`, bricks v0.2.0). Estaban rotos: **nada de lo que generaban compilaba** en un proyecto vgv. Bugs y fixes:
- **Barrels inexistentes**: importaban `package:<app>/core/core.dart`, `shared/shared.dart`, `application/application.dart` — vgv no genera barrels. Ahora: `dartz` (Either), `package:<app>/core/errors/failures.dart` (Failure), `hydrated_bloc`/`freezed_annotation` en el bloc, `package:flutter/material.dart` en páginas, y rutas relativas dentro de la feature. Todo derivado de `project_name`/`feature_name`/`bloc_name` (por eso son "dinámicos": un brick no sabe dónde se renderiza, así que los `package:` son la opción robusta; los relativos solo sirven dentro de la propia feature).
- **Clases base equivocadas**: `BaseLessState`/`BasePageState` → **`TStateless`/`TStateful`**; `BasePage` (no existe) → `Scaffold`.
- **`Null get bloc => throw UnimplementedError()`** → `=> null` (la convención de vgv; el throw crasheaba en runtime).
- **`part of` apuntaba a `{{feature_name}}_bloc.dart`** pero el archivo se llama `{{bloc_name}}_bloc.dart` → cualquier bloc con nombre distinto a la feature **no compilaba**.
- **`ExampleFailure`** no existe → `ServerFailure`/`CacheFailure`.
- `const` inválido en subclases de `State`; import de use_cases sin `.snakeCase()` (rompía con `userProfile`); freezed 3 (state `abstract class`, event `sealed class`, ignore `invalid_annotation_target`); handler por variante (`on<_SomeEvent>`) en vez de switch sobre la unión; `NONE` → `none`.
- Verificado E2E: renderizados los 3 bricks en un proyecto vgv recién creado → `build_runner` OK y `flutter analyze` **0 errores** (incluido el caso `bloc_name != feature_name` y el caso sin bloc).

### 20. `vgv add` — configurar proyectos existentes (✅ flavors, 2026-09-21)
Hueco que detectó el usuario: *"si tengo un proyecto Flutter y le falta X configuración, ¿puedo correr solo eso?"*. **No se podía**: los generadores de configuración (flavors, fastlane, lefthook, icon, splash, seed, window, agents, fvm) se invocan **únicamente** desde `createProject` en `project_repository_impl.dart`. Sobre un proyecto existente solo servían `gen` (código) y los standalone (`screenshots`/`doctor`/`deps`/`config`).
- **`vgv add flavors [--flavors dev,staging,prod] [--bundle-id <id>] [--force]`** (`core/utils/add_runner.dart`, ruteado en `vgv_cli.dart`). Detecta el `applicationId` actual (gradle kts/groovy, fallback al `PRODUCT_BUNDLE_IDENTIFIER` del pbxproj), **aborta si el proyecto ya declara `productFlavors`** (salvo `--force`), y reusa `configureFlavors` del datasource.
- ⚠️ (Resuelto en #24) **Restricción de diseño**: `configureFlavors` arma sus paths como `<projectName>/android|ios` y `baseBundleId` = `<org>.<projectName>` → el comando hace `Directory.current = <padre>` y pasa el nombre de la carpeta como `projectName`. Por eso **exige que el app id termine en `.<nombre-de-carpeta>`**; si no, aborta con un mensaje que explica cómo resolverlo (renombrar la carpeta o pasar `--bundle-id`). No hay forma de expresar otro caso con la entidad actual sin refactorizar `ProjectConfig`.
- **Nombre de la app (pedido del usuario)**: antes se derivaba de la carpeta (`_humanizeName`) sin preguntar. Ahora `ProjectConfig` tiene `appName` opcional + getter `effectiveAppName` (null → humaniza `projectName`, o sea el flujo de creación no cambia), y el datasource usa ese getter en Android e iOS. `add flavors` **detecta** el nombre real (`android:label`, siguiendo `@string/...` a `strings.xml`; fallback al `CFBundleDisplayName`/`CFBundleName` del Info.plist ignorando `$(...)`), lo muestra y **pregunta si conservarlo** (solo agrega el sufijo por flavor) **o cambiarlo**. Flag `--app-name` para saltear el prompt.
- **Entry points genéricos**: como el proyecto no es de vgv, `lib/main_<flavor>.dart` no puede usar la plantilla de vgv → se generan wrappers mínimos (`import 'package:<pkg>/main.dart' as app; void main() => app.main();`) que no asumen nada del proyecto. No pisa los que ya existan.
- ⚠️ **Prompts**: mason_logger tira **`StateError`** ("No terminal attached to stdout"), no solo `StdinException`. Hay que capturar **los dos** — se endureció también `brick_runner.dart`, que solo atrapaba `StdinException`.
- ⚠️ **Probar prompts es difícil**: bajo un pty casero (y bajo `dart run`) `stdout.hasTerminal` da false, así que mason_logger tira `StateError` y el código degrada a no-interactivo — el pty **no** sirve para verificar las ramas interactivas. Se testean con un **Logger stub** (`_ScriptedLogger` en `test/add_runner_test.dart`) que sobreescribe `confirm`/`prompt`. Ese test encontró un bug real: `_writeEntryPoints` explotaba si no existía `lib/` (ahora lo crea).
- Verificado **E2E sobre un proyecto Flutter limpio (no-vgv)**: `flutter create --org com.acme legacy_app` → `vgv add flavors --flavors dev,prod` → gradle con `productFlavors` + `resValues = true`, 6 xcconfig, schemes `dev`/`prod`, `main_dev.dart`/`main_production.dart` → **`✓ Built app-dev-debug.apk`** con package id real **`com.acme.legacy_app.dev`** (verificado con `aapt2 dump packagename`). Casos de error probados (sin pubspec, paquete Dart puro, sin carpetas nativas, flavor inválido, app id que no matchea, app id indetectable, re-ejecución). 67 tests.
- ✅ El resto de `vgv add <cosa>` se completó en #22.

### 21. Revisión general + fix Dart 3.13 (✅ HECHO, 2026-10-23)
Revisión pedida por el usuario. El análisis y los tests estaban verdes, pero la **prueba real** encontró que **un proyecto recién generado no compilaba**: el usuario había subido a **Flutter 3.47.5 / Dart 3.13.4** (vía FVM, global) y freezed 3.2.5 emite `final` en los parámetros del constructor (`final List<X> items = const []`), lo que Dart 3.13 rechaza (`extraneous_modifier`) → `flutter build apk` fallaba.
- **Pins según el SDK** (`dependency_versions.dart`): las tablas principales ahora apuntan a Dart 3.13 (freezed ^4.0.3, build_runner ^2.16.2, drift ^2.35.2, drift_dev ^2.35.1, go_router ^18.1.1, sqlite3 ^3.7.1, …) y `kLegacyDartVersionOverrides` devuelve el set viejo para Dart <3.13. `addDependencies` elige con `pinsForPubspec()`, que lee el `environment: sdk:` que acaba de escribir `flutter create` (= el Dart del toolchain real, sin plomería extra). No hay un set único que sirva para ambos: freezed 4 no resuelve en 3.12 y freezed 3 no compila en 3.13. Los overrides legacy deben ser **el set viejo completo** (incluidos `intl_utils ^2.8.14`, `json_serializable ^6.14.1`, `package_info_plus ^10.2.1`): el 1er E2E en 3.44.8 falló porque `intl_utils` 2.8.17 exige analyzer ≥13 y choca con freezed 3.
- **flutter_form_builder queda en 10.x** (con el Material de Flutter; con `material_ui` va la 11, ver #26): el 11 usa el paquete desacoplado `material_ui`, cuyo `InputDecoration` es otro tipo que el de Flutter → todos los `decoration:` dejan de compilar. go_router 18 también trae `material_ui` pero en 3.47 **sí** compila (verificado con APK).
- ⚠️ build_runner: si se mata a mitad de un build, deja `.dart_tool/build/lock` y un caché del analyzer corrupto (`RangeError` en `summary2/reference.dart`) y **se cuelga** en el siguiente run. Arreglo: `rm -rf .dart_tool && flutter pub get`.
- **FVM**: `pinSdk` fijaba siempre la versión **global**, aunque un `.fvmrc` en una carpeta padre hiciera que `fvm flutter create` usara otra → el proyecto quedaba con deps de un SDK y `.fvmrc` de otro. `currentFvmVersion()` ahora busca primero el `.fvmrc` más cercano hacia arriba (como FVM).
- **CLI** (`vgv_cli.dart` + `cli_controller.dart`): `runWithFlags`/`runInteractiveMode` devuelven exit code (nombre/org inválidos, Flutter ausente o fallo de generación → 1; flag desconocido → 64 con una línea en vez del help entero). Sin TTY y sin `-n` → error claro (antes: `Bad state: No terminal attached` + help); `-n` sin TTY procede como `-q`. Los hints de validación usaban `_logger.detail` (nivel verbose → **nunca se veían**). `--dry-run` valida, respeta `--flavors`/`--no-git` y muestra bundle IDs. `vgv -h` lista todos los comandos; `vgv config --help` funciona.
- **Generadores** (encontrado al compilar su salida con freezed 4, ✅ arreglado): `gen api` **sin** `--feature` escribía el import del cliente como `../../<n>_models.dart` en vez de `../../models/<n>_models.dart` → el cliente no compilaba (los tests solo miraban el contenido, no si el import resolvía; ahora `api_generator_test` resuelve el path). `gen page` sin bloc importaba `injector.dart` sin usarlo (warning). También: en un proyecto con `.fvmrc`, `vgv gen` corría `build_runner` con el `dart` **global** (y `screenshots capture` con el `flutter` global) → re-resolvía los paquetes contra otro SDK, reescribía `package_config.json` (flutter → 3.47.5 en un proyecto 3.44.8) y el APK fallaba con errores dentro del propio Flutter (`ui.HitTestResponse not found`). Ahora ambos usan `FlutterToolchain.resolve()` (auto-detecta el pin). Regla: **todo** `flutter`/`dart` que el CLI corra dentro del proyecto del usuario pasa por `FlutterToolchain`. Lección: para generadores, **compilar** la salida en un proyecto real (importándola desde `main`) — `build_runner` + APK no la ven si nadie la importa.
- **Prueba iOS real** (pedida por el usuario: "todo al 100% antes de develop/main"): build simulador de dev/staging/prod en 3.47.5, dev/prod en 3.44.8 (FVM), `add flavors` sobre un `flutter create` limpio, release de prod para dispositivo `--no-codesign`, y la app corriendo en el simulador (íconos con banner, nombres por flavor, registro → Home, sesión que sobrevive al relanzar, Talker solo fuera de prod). Encontró:
  - ⚠️ **Bundle id de iOS ≠ Android cuando el nombre tiene `_`**: Apple no admite `_`, así que `flutter create` camelCasea el nombre en iOS (`com.acme.ios_app` → `com.acme.iosApp`; también saca los `_` del org). Los flavors nativos estaban bien (`configureFlavors` lee el id real del pbxproj), pero **el `ios/fastlane/Appfile` usaba el id de Android** → `fastlane beta` apuntaba a una app inexistente. Nuevo `ProjectConfig.appleBaseBundleId` (port literal de `CreateBase.createUTIIdentifier` + `camelCase` de flutter_tools, idéntico en 3.44.8 y 3.47.5; casos borde verificados contra `flutter create` real) + `includesIos`. Lo usan Fastlane, el resumen, `--dry-run` y `fastlane-config.md`, que muestran ambos ids si difieren.
  - El FAB de Talker caía sobre la `NavigationBar` (offset inferior 24 < 80dp de la barra) → ahora `- 96`.
  - No es bug: la cinta "PROD" solo aparece en debug (`kReleaseMode ? content : Banner`).
  - Tip para probar en el simulador: la inyección de texto pierde caracteres si se escribe justo tras un tap (esperar ~2s), y con teclado del Mac en español `@` sale como `"` → usar la tecla `@` en pantalla. Las coordenadas son en puntos (402×874), no en píxeles del screenshot.
- **Prueba web + macOS + Android en emulador + modo interactivo** (2ª tanda, mismo día). El modo interactivo se probó de verdad con `expect` (todas las opciones en "sí", plataformas custom Android/iOS/Web/macOS). Encontró:
  - ⚠️ **Ningún proyecto con Web compilaba para web** (desde dic-2025, `f8cc675`): `app_database.dart` usaba `NativeDatabase` (`dart:ffi`). Ahora `core/database/connection/{connection,native,web,unsupported}.dart` con export condicional (`dart.library.ffi` / `dart.library.js_interop`); web usa `WasmDatabase.open` y necesita `web/sqlite3.wasm` + `web/drift_worker.js` → `core/utils/web_database_assets.dart` (tras `build_runner`): baja `sqlite3.wasm` del release `sqlite3-<versión del lock>` y **compila** el worker (`dart compile js -O4 tool/drift_worker.dart -o web/drift_worker.js`, vía `FlutterToolchain`, borrando `.deps`/`.map`); si falla, warning con el paso manual.
    - ⚠️ **No usar el `drift_worker.js` precompilado de los releases de drift**: trae bindings de un sqlite3 más viejo que el resuelto → `LinkError: … "dart" "xFileSize64": function import requires a callable` y la base no abre (el template ignoraba el error de `saveUser`, así que el registro "funcionaba" sin persistir nada). El fuente va en `tool/` y no en `web/` porque `flutter build web` copia todo `web/` al build.
    - ⚠️ El **navegador integrado** de la app de Claude bloquea los `fetch` desde `SharedWorker` (página y worker dedicado sí funcionan) → el modo default de drift (`sharedIndexedDb`) no puede bajar el wasm ahí. Para verificar se forzó `unsafeIndexedDb` (worker dedicado, mismo `drift_worker.js`) en el proyecto de prueba: registro → recarga → sesión persistida, base `app` en IndexedDB. En un Chrome normal el SharedWorker sí puede hacer fetch. El proyecto de referencia `blocs/` se sincronizó con los mismos textos.
  - `flutter_launcher_icons.yaml` ponía Windows+macOS ante cualquier desktop (y Android+iOS ante cualquier mobile) → nuevo `ProjectConfig.flutterPlatforms` (misma lógica que el `--platforms` de `flutter create`).
  - ⚠️ **Probar prompts con un pty**: en Dart `stdout.hasTerminal` se basa en el tamaño de la terminal → un pty de 0×0 (el default de `expect`/pty casero) da `false`, y por eso mason_logger tiraba `StateError` en pruebas anteriores. Solución: `stty rows 40 columns 120 < $spawn_out(slave,name)` justo después del `spawn`, y correr el CLI **compilado** (`dart compile exe`), no con `dart run`. Las terminales reales siempre tienen tamaño, así que el guard de `CliController.hasTerminal` es correcto.
- Lint `unawaited_return_in_try_block` arreglado en el template (`allUsers.fold<Either<…>>`) y en `brick_runner.dart`.
- Verificado **E2E con builds reales en los dos SDKs**: Flutter 3.47.5 y 3.44.8 (vía `.fvmrc` en carpeta padre + `--fvm`) → `flutter analyze` sin errores/warnings y `✓ app-dev-debug.apk`. Tests nuevos: `dependency_versions_test.dart`, `cli_controller_test.dart`.

### 22. Cierre de pendientes (2026-10-23, pedido del usuario: "todos los puntos excepto el 3")
- **Login/registro ya no reportan éxito sin persistir** (template): `AuthRepositoryImpl` ignoraba el `Either` de `saveUser` y no atrapaba el error del token → ahora `_persistSession` devuelve el `Failure` (la UI ya mostraba `state.failure.message` en un SnackBar). Verificado real: en el navegador integrado (donde la base web no abre por el bloqueo de `SharedWorker`) el registro ahora muestra "Failed to save user…" y no deja token; en el simulador iOS el registro entra y la sesión persiste al relanzar.
- **El template ahora genera tests** (`TemplateContents.testTemplates` → `test/`, procesados con `{{project_name}}`): `test/features/auth/data/repositories/auth_repository_impl_test.dart` con fakes a mano (sin mocktail). Y se borra el `test/widget_test.dart` de `flutter create` (el del contador, solo si sigue siendo ese): **fallaba en todo proyecto generado** y bloqueaba el `pre-push` de lefthook. `flutter test` en un proyecto recién creado: 4/4.
- **`frames --cloud` en paralelo**: pool de 6 workers con un `http.Client` compartido (inyectable para tests → `MockClient`), reintentos intactos. Real: 178/178 en 48 s sin fallas (antes ~2 min y 23 fallas en la 1ª pasada).
- Limpieza "use cases muertos / `_latestVersions`": ya estaba hecha desde `cce9082` (la nota de #1.c estaba vieja).
- **`vgv add` completo** (`add_runner.dart`): `fastlane`, `lefthook`, `fvm`, `icons`, `splash`, `seed` (alias `theme`), `agents`, `window`, además de `flavors`. Detecta plataformas por carpetas (`_Platforms`), flavors por gradle o schemes de iOS, IDs reales (Android `applicationId`; iOS el `PRODUCT_BUNDLE_IDENTIFIER` más corto, sin `RunnerTests`), y nunca pisa archivos sin `--force` (ej. un `CLAUDE.md` propio). `fastlane` exige flavors (los lanes son por flavor). `seed` solo en proyectos vgv (`lib/application/theme/theme.dart`). `icons`/`splash` corren `pub get` + el generador; `fvm` corre `fvm use <v> --force --skip-pub-get` (FVM 4 reescribe `dart.flutterSdkPath` a `.fvm/versions/<v>`, y deja también `.fvm/flutter_sdk`). Runner de procesos inyectable → tests sin toolchain (`test/add_subcommands_test.dart`).
  - Generadores ajustados para servir en proyectos ajenos sin cambiar la creación: `FastlaneGenerator(androidBaseId:, iosBaseId:)`, `SplashGenerator(image:)`, `ThemeSeedGenerator` reemplaza cualquier `seedColor:` (re-aplicable) y devuelve bool, `DesktopWindowGenerator` convierte un `void main()` estándar en `Future<void> main() async` + `ensureInitialized()` y devuelve bool.
  - Verificado real sobre un `flutter create` (android/ios/web/macos): las 9 subcomandos + `flutter analyze` sin issues + APK dev + macOS + web compilan.
- **`--fastlane`** (flag de creación, también en `--dry-run` y como respuesta al prompt interactivo).
- **Editor web multi-idioma** (paridad con `locales` del motor Python): chips de idiomas (agregar con código tipo `es`/`pt-BR`, quitar con ×), cada uno con su título/subtítulo; `state.headline/subtitle` siguen siendo los del idioma activo (sync al cambiar/exportar), así `render()` no cambió. Exportar con >1 idioma: Download = un PNG por idioma (`<base>_<code>.png`), Save = `POST /api/save` con `locale` → `out/<locale>/<name>` (`exportPath()` + `isValidLocaleCode()` en `screenshot_web.dart`; locale inválido → 400). Verificado en el navegador: `out/en` y `out/es` con textos distintos (1290×2796), un solo idioma sigue en `out/`, `../../etc` → 400.
- **Workflow `merge-back.yml`**: push a `main` → si `develop` no contiene `main`, abre (o reusa) un PR `main → develop` con las instrucciones del conflicto de CHANGELOG (#18). Verificable recién al mergear un PR a `main`.

### 23. CI/CD con GitHub Actions — `vgv add ci` / `--ci` (✅ HECHO, 2026-12-27)
Pedido del usuario: "¿puede agregar solo el CI-CD en un proyecto creado?". Código: `core/utils/ci_generator.dart` + `core/utils/android_signing.dart`, `ProjectConfig.includeCi`, prompt `_getCiChoice`, flag `--ci`, subcomando `ci` en `add_runner.dart`.
- **Archivos**: `.github/actions/setup-flutter/action.yml` (compuesta: instala Flutter, `pub get` y **codegen** — los `*.g.dart`/`*.freezed.dart`/l10n están en `.gitignore`, sin esto un clone limpio no compila), `ci.yml` (check → android/web/ios; iOS no corre en PRs por el costo 10x de macOS), `deploy.yml` (solo si hay Fastlane + flavors; tag `v1.2.3` → prod con ese `--build-name`, manual → cualquier flavor/tienda; build number = `run_number + vars.BUILD_NUMBER_OFFSET`; corta antes de compilar si falta un secreto; un *environment* por flavor) y `ci-config.md` (secretos + comandos `gh`).
- Versión de Flutter: `.fvmrc` si trae un **número** (flutter-action no resuelve `"stable"`), si no la del toolchain local (`FlutterToolchain.flutterVersion()`).
- `CiGenerator.generate(strict:)`: al **crear** un proyecto el CI es estricto (formato + `flutter analyze`, que falla con infos: el proyecto nace limpio, ver #24); con `vgv add ci` va con `--no-fatal-infos` y sin formato, porque un proyecto ajeno rompería desde la primera corrida.
- Re-correr `vgv add ci` conserva lo que exista y solo agrega lo que falte (caso típico: `add ci` → `add fastlane` → `add ci`); `--force` pisa. Avisa si el `ios/fastlane/Fastfile` es viejo (sin `sign_on_ci`) o si el proyecto no está en la raíz del repo git.
- ⚠️ **Los releases de Android se firmaban con la clave de debug** (Play Store los rechaza): la guía de Fastlane mencionaba `key.properties` pero nadie lo leía. `AndroidSigning.configure()` parchea `build.gradle(.kts)` (lo corren `FastlaneGenerator` y `CiGenerator`; no toca un proyecto que ya tenga `signingConfigs`).
- **Fastfile de iOS**: `beta` ahora toma `flavor:` (antes solo prod), usa la API key si están las `ASC_*`, y en CI (`is_ci`) arma keychain temporal + certificado `.p12` + perfil con `get_provisioning_profile`.
- **Verificado**: cada `run:` de los workflows ejecutado sobre un `git clone` limpio con un runner que lee el YAML (check, web, APK, iOS simulador, AAB firmado con un keystore de prueba y contraseña con `\\ $ "`, versión 1.2.3+42), `.xcarchive` de prod sin firmar vía Fastlane, y parámetros del lane de firma contra el código de fastlane 2.243. **No verificado** (requiere cuentas reales): correr en GitHub, firma de iOS en CI y subida a las tiendas.

### 24. Pasada de pruebas + arreglos con un agente (✅ HECHO, 2026-12-27)
Pedido del usuario: delegar un agente que pruebe, arregle y agregue features. Trabajó en un worktree; se integró en `develop` y se volvió a verificar por separado (asistente real con `expect`, hooks reales, `gen model/api` parseando en ejecución, app en emulador Android, proyecto solo web, CI desde clone limpio).
- **Un proyecto nuevo pasa sus propios chequeos**: 0 infos y todo formateado. `AnalysisOptionsGenerator` agrega `formatter: page_width: 120` (tiene que coincidir con `dart.lineLength` del settings de VS Code; `dart format` lo ignora) y excluye `lib/application/generated/**`; `formatCode()` es el último paso de la creación. Guardia: `test/generated_project_quality_test.dart`.
- ⚠️ **talker_flutter fijado `<5.4.0`**: la 5.4.0 (2026-12-22) migró a `material_ui` → `TalkerScreen` muestra "No MaterialLocalizations found". **Resuelve, pasa analyze y compila; solo falla en ejecución** (4ª trampa de la lista de #19). Los pins pueden ser rangos (`pubspecEntry()` los pone entre comillas). El template trae `test/core/services/talker_screen_test.dart`, que lo detecta. **Al revisar pins: buscar `material_ui` en el árbol y abrir las pantallas.**
- El botón de Talker va al borde **derecho** (a la izquierda tapaba las opciones de los bottom sheets).
- `HttpClient` usa `AppConfiguration.baseUrl` del flavor; `PlatformDispatcher.onError` ahora reporta en vez de tragarse el error.
- `core/utils/dart_names.dart`: nombres externos → identificadores válidos (reservadas, dígitos, acentos, repetidos). Lo usan todos los `gen`.
- `gen api` genera un cliente que usa el `HttpClient` del proyecto y se registra en el injector (`--stub` = cuerpos vacíos).
- `--platforms` (`PlatformSelection`) y presets para todas las opciones del asistente en `vgv.yaml` (reemplaza la limitación de #6): lo que esté en el archivo no se pregunta y `-q` lo incluye; `--no-fastlane`/`--no-ci` lo pisan. `VgvConfig.warnings` informa claves o valores inválidos.
- `add flavors` ya **no** exige que el app id termine en el nombre de la carpeta (reemplaza la restricción de #20) y agrega solo los flavors que falten; avisa si Fastlane o `deploy.yml` quedaron desactualizados.
- Los tests corren con `concurrency: 1` (`dart_test.yaml`): varios cambian `Directory.current`, que es de todo el proceso.
- Los tres pendientes que quedaron acá (`launch.json`, ícono adaptativo, nulos en `gen api`) se resolvieron en #26.

### 25. Versión de Flutter + macOS (✅ HECHO, 2026-12-27)
**Elegir y migrar la versión de Flutter** (pedido del usuario). Todo se apoya en FVM; sin FVM hay un solo SDK global y el CLI lo dice.
- `core/utils/flutter_versions.dart` (`FlutterVersions`): lista de releases estables (`releases_<os>.json`), instaladas (`fvm api list`), `resolve('3.47.5' | '3.47' | 'stable')`, `recommended()`. Errores = `FlutterVersionException` (exit 1).
- Crear: `--flutter`, `flutter:` en `vgv.yaml` (⚠️ sin comillas YAML lee `3.50` como `3.5` → warning) o la pregunta del asistente (solo con FVM). `ProjectConfig.flutterVersion` → `CliController._repositoryFor(version)` arma otro `ProjectRepository` con `FlutterToolchain(useFvm: true, version:)`. `flutter create` corre con `fvm spawn <v>` (`flutterUnpinned`); después manda el `.fvmrc`.
- Migrar: `vgv flutter <v>` (`flutter_runner.dart`): exige git limpio (`--force` lo salta) → backup → `fvm use` → pubspec (`sdk_migration.dart`) → `pub get` (si falla, **restaura todo**) → workflows de `.github` → intl_utils/build_runner → base web → `dart fix` → format (solo si estaba formateado con el SDK viejo) → analyze.
- `SdkMigration` cambia **lo mínimo**: en proyectos vgv (`lib/application/injector.dart`), los paquetes cuyo pin difiere entre los dos Dart; en ajenos, solo `freezed`. Respeta un major elegido por el usuario. El `sdk:` solo sube si subió algún paquete.
- `kVerifiedFlutterLines` (`dependency_versions.dart`): líneas probadas con builds reales; actualizarla al verificar una nueva. Hoy: 3.50, 3.47 y 3.44 (ver #26 para 3.50).
- `FvmGenerator.linkSdk()`: con `--fvm` el editor apuntaba a `.fvm/flutter_sdk`, que no existía hasta `fvm use`.

**macOS** (encontrado al usar la app, no solo abrirla): el registro fallaba siempre (-34018: el llavero "data protection" exige perfil de aprovisionamiento) y ningún pedido HTTP salía (falta `com.apple.security.network.client`, que `flutter create` no pone).
- `MacOsOptions(accountName: '<proyecto>', usesDataProtectionKeychain: false)`. ⚠️ El `accountName` propio es obligatorio: en el llavero de sesión, el nombre por defecto lo comparten **todas** las apps que usan el paquete, y un `deleteAll()` borraría lo de otra.
- `core/utils/macos_entitlements.dart` agrega el permiso de red a Debug y Release.
- Límite: sin equipo de firma (firma ad hoc), macOS vuelve a pedir permiso del llavero tras cada recompilación.
- **Para probar apps de escritorio, un test de integración** (`flutter test integration_test -d macos`): computer-use en segundo plano no puede escribir `.` ni `@` en Flutter. Web: un navegador Chromium headless con perfil temporal por CDP sí corre el `SharedWorker` que el navegador integrado bloquea.

### 26. Flutter 3.50 (`material_ui`) + pendientes de íconos y flavors (✅ HECHO, 2026-12-27)
**Flutter 3.50 / Dart 3.14** sacó Material del framework: ahora es el paquete `material_ui` (y `cupertino_ui`). `package:flutter/material.dart` sigue andando pero está deprecado, y son **tipos distintos con el mismo nombre**: no se mezclan. App + `flutter_form_builder` 11 + `talker_flutter` 5.4 se mueven **juntos**.
- `pinsForDart(major, minor, {materialUi})` + `kMaterialUiVersions` + `prefersMaterialUi` (Dart ≥3.14) / `supportsMaterialUi` (≥3.13). `core/utils/material_ui.dart` (`MaterialUi`) reescribe los imports en los dos sentidos. **Las plantillas siguen escritas con `package:flutter/material.dart`** y se reescriben al crear.
- `vgv flutter`: proyectos vgv pasan a `material_ui` en ≥3.14, lo conservan al volver a 3.13 y lo pierden en <3.13. Proyectos ajenos: no se tocan sus imports.
- ⚠️ `dart fix --apply` en 3.50 mueve los imports a `material_ui` pero deja los paquetes viejos → **no compila**. Por eso la reescritura es propia, y en proyectos ajenos `dart fix` corre sin `deprecated_member_use`/`missing_dependency`.
- ⚠️ `flutter create` 3.50 **ya escribe** `material_ui` en el pubspec → `addDependencies` saca antes las líneas de los paquetes que va a agregar (clave repetida = pubspec inválido).

**Íconos**: `flutter_launcher_icons` sin flavors pone `AppIcon` en **todas** las configs de iOS y pisa los sets → `FlavorIconGenerator.refresh()` corre siempre después. `IconSetGenerator` ahora pide ícono adaptativo (fondo = color de la esquina del master); los flavors copian el XML adaptativo con el banner como capa extra.

**Entry point en iOS**: el xcconfig del flavor imponía `FLUTTER_TARGET` y `flutter test integration_test` quedaba colgado (abría la app en vez del test). Ahora el flavor manda **solo si el target está en `lib/`** (o no hay): así un archive de prod nunca lleva `main_dev` aunque `Generated.xcconfig` haya quedado de otra corrida. Se resuelve con operadores de xcconfig (`:dir:standardizepath:file:c99extidentifier` elige la variable `VGV_ENTRY_<carpeta>`). Solo para proyectos nuevos o flavors nuevos.

**macOS no tiene flavors nativos**: `--flavor` falla ahí → `launch.json` (`core/utils/launch_config.dart`) trae una entrada `- macOS` por flavor, sin `--flavor`.

**Aviso conocido en web (de Flutter, desde 3.44 al menos)**: al arrancar, la consola muestra una vez `RenderBox was not laid out`. El navegador da el foco a la vista antes del primer layout y Flutter ordena nodos sin tamaño (`_ViewState.didChangeViewFocus`). No afecta el uso; no lo tapamos.

**Verificado**: test de integración (registro → logs → idioma → licencias) en iOS, Android y macOS con 3.50.4; en web, registro y recarga con Chromium headless; ida y vuelta 3.47.5 → 3.50.4 → 3.47.5 → 3.44.8 con tests en cada paso.

### Ideas / features futuras
- Preguntar en interactivo por state management / arquitectura (ya soportado en enums).
- Revisar los pins en cada Flutter estable nuevo: correr `vgv deps` y re-verificar con build real en **los tres** SDKs (ver #21 y #26). Cuando ya nadie use Dart <3.13, borrar `kLegacyDartVersionOverrides`.
- Editor listando los frames directo del CDN (sin bajarlos).
- Editor web: frame real en `feature_graphic` (único hueco de paridad con el motor que queda).

---

## Historial de sesiones

- **2026-08-07**: Máquina restaurada (placa reemplazada). Repo re-clonado limpio; se confirmó pérdida de ~1 mes de cambios locales no pusheados. Último commit real del proyecto: 2026-03-08 (v1.10.49). Se creó este `CLAUDE.md`. Se decidió trabajar en `develop`.
- **2026-08-07 (sesión larga)**: Trabajo en `develop`, **commits locales sin push** (el usuario revisa el diff `develop` vs `main` al volver). Logrado: (1) UI migrada a `mason_logger`; (2) **flavors nativos completos** dev/staging/prod (Android productFlavors + iOS pbxproj/schemes/xcconfig + entry points + launch.json), prompt para elegir cuáles, preview de bundle IDs, verificado con builds reales Android+iOS; (3) **fix de update/versión** (fuente única horneada + canal git); (4) **bug hunt** con ~10 fixes P1/P2/P3. Todo con `analyze` limpio y 31 tests pasando. Commits `26495a0`..`b01c2a4`. Identidad git local: `victorsdd`.
