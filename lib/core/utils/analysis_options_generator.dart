import 'dart:io';

import 'package:path/path.dart' as p;

/// Aligns the generated project's `analysis_options.yaml` with the rest of the
/// tooling vgv configures, so a fresh project passes its own checks (editor,
/// `dart format`, `dart analyze --fatal-infos` in the lefthook hooks).
class AnalysisOptionsGenerator {
  const AnalysisOptionsGenerator();

  /// Page width of the generated project. Has to match the `dart.lineLength`
  /// in `.vscode/settings.json`: `dart format` ignores that setting and would
  /// otherwise rewrite, at 80 columns, what the editor formatted at 120.
  static const int pageWidth = 120;

  /// intl_utils output: not hand-written, and it does not follow the lints.
  static const String generatedCode = 'lib/application/generated/**';

  void generate(String projectName) {
    final file = File(p.join(projectName, 'analysis_options.yaml'));
    if (!file.existsSync()) return;
    file.writeAsStringSync(tune(file.readAsStringSync()));
  }

  /// Adds the page width and the generated-code exclusion to [source], keeping
  /// everything else (`flutter create` writes a different file per SDK).
  static String tune(String source) {
    var out = source;
    if (!out.contains(generatedCode)) {
      final exclude = RegExp(r'^analyzer:\n(?:[ \t].*\n)*?  exclude:\n', multiLine: true);
      final analyzer = RegExp(r'^analyzer:\n', multiLine: true);
      if (exclude.hasMatch(out)) {
        out = out.replaceFirstMapped(exclude, (m) => '${m[0]}    - $generatedCode\n');
      } else if (analyzer.hasMatch(out)) {
        out = out.replaceFirst(analyzer, 'analyzer:\n  exclude:\n    - $generatedCode\n');
      } else {
        out = '${out.trimRight()}\n\nanalyzer:\n  exclude:\n    - $generatedCode\n';
      }
    }
    if (!RegExp(r'^formatter:', multiLine: true).hasMatch(out)) {
      out = '${out.trimRight()}\n\nformatter:\n  page_width: $pageWidth\n';
    }
    return out;
  }
}
