import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/vgv_config.dart';
import 'package:vgv_cli/domain/entities/project_config.dart';

void main() {
  group('VgvConfig.fromYamlString', () {
    test('presets every choice of the wizard', () {
      final c = VgvConfig.fromYamlString('''
platforms: [mobile, macos]
fastlane: true
ci: false
lefthook: true
linter: true
splash: true
window: true
agents: claude, agents
seed: 4b60aa
icon: ~/icon.png
''');
      expect('${c.platforms}', 'android, ios, macos');
      expect(c.fastlane, isTrue);
      expect(c.ci, isFalse);
      expect(<bool?>[c.lefthook, c.linter, c.splash, c.window], everyElement(isTrue));
      expect(c.agents, <AiAgent>[AiAgent.claude, AiAgent.agentsMd]);
      expect(c.seedColorHex, '4B60AA');
      expect(c.icon, '~/icon.png');
      expect(c.warnings, isEmpty);
    });

    test('an all-digits color keeps its leading zeros', () {
      expect(VgvConfig.fromYamlString('seed: 001122').seedColorHex, '001122');
    });

    test('says what it could not use', () {
      final c = VgvConfig.fromYamlString('''
flavours: [dev]
flavors: [dev, qa]
platforms: [beos]
git: sometimes
seed: blue
agents: [clippy]
''');
      expect(c.flavors, <Flavor>[Flavor.dev]);
      expect(c.platforms, isNull);
      expect(c.warnings, hasLength(6));
      expect(c.warnings.join(), allOf(contains('flavours'), contains('"qa"'),
          contains('"beos"'), contains('sometimes'), contains('blue'), contains('clippy')));
      expect(VgvConfig.fromYamlString('org: x\n  bad: [\n').warnings.single,
          contains('not valid YAML'));
    });

    test('the starter template is valid as it is, and uncommented', () {
      expect(VgvConfig.fromYamlString(VgvConfig.template).warnings, isEmpty);
      final all = VgvConfig.template
          .replaceAll(RegExp(r'^# (?=[a-z]+:)', multiLine: true), '')
          .replaceAll(RegExp(r'^#   (?=[a-z]+:)', multiLine: true), '  ');
      final c = VgvConfig.fromYamlString(all);
      expect(c.warnings, isEmpty);
      expect(c.platforms, isNotNull);
      expect(c.agents, isNotNull);
      expect(c.bricksUrl, isNotNull);
    });

    test('parses org, output, flavors (list) and git', () {
      final c = VgvConfig.fromYamlString('''
org: com.acme
output: ~/projects
flavors: [dev, prod]
git: false
''');
      expect(c.organization, 'com.acme');
      expect(c.output, '~/projects');
      expect(c.flavors, <Flavor>[Flavor.dev, Flavor.production]);
      expect(c.git, isFalse);
    });

    test('accepts a comma-separated flavors string and organization alias', () {
      final c = VgvConfig.fromYamlString('''
organization: com.x
flavors: dev,staging
''');
      expect(c.organization, 'com.x');
      expect(c.flavors, <Flavor>[Flavor.dev, Flavor.staging]);
      expect(c.git, isNull);
    });

    test('ignores unknown keys and invalid flavor tokens', () {
      final c = VgvConfig.fromYamlString('''
org: com.y
flavors: [dev, bogus]
somethingElse: 42
''');
      expect(c.organization, 'com.y');
      expect(c.flavors, <Flavor>[Flavor.dev]);
    });

    test('empty / non-map / malformed yaml yields an empty config', () {
      expect(VgvConfig.fromYamlString('').organization, isNull);
      expect(VgvConfig.fromYamlString('- just\n- a\n- list').organization, isNull);
      expect(VgvConfig.fromYamlString(': : :').organization, isNull);
    });

    test('template is valid and round-trips', () {
      final c = VgvConfig.fromYamlString(VgvConfig.template);
      expect(c.organization, 'com.mycompany');
      expect(c.flavors,
          <Flavor>[Flavor.dev, Flavor.staging, Flavor.production]);
      expect(c.git, isTrue);
    });
  });

  test('flutter: a version or stable, never a number YAML would shorten', () {
    expect(VgvConfig.fromYamlString('flutter: 3.47.5').flutter, '3.47.5');
    expect(VgvConfig.fromYamlString('flutter: "3.50"').flutter, '3.50');
    expect(VgvConfig.fromYamlString('flutter: stable').flutter, 'stable');
    final number = VgvConfig.fromYamlString('flutter: 3.50');
    expect(number.flutter, isNull);
    expect(number.warnings.single, contains('"flutter"'));
  });
}
