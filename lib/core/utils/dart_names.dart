// Turns arbitrary external names (JSON keys, OpenAPI names, CLI arguments) into
// identifiers the generated Dart code can actually use.
import 'recase.dart';

/// Words that cannot be used as an identifier at all.
const Set<String> dartReservedWords = <String>{
  'assert', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue',
  'default', 'do', 'else', 'enum', 'extends', 'false', 'final', 'finally',
  'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', 'super',
  'switch', 'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with',
  'yield',
};

/// Legal identifiers that break a generated data class when used as a field:
/// they shadow a type its generated code needs, or a member it already has.
const Set<String> _reservedMembers = <String>{
  'bool', 'double', 'dynamic', 'int', 'num', //
  'copyWith', 'fromJson', 'fromModel', 'hashCode', 'noSuchMethod',
  'runtimeType', 'toJson', 'toString',
};

/// A valid, idiomatic (lowerCamelCase) field/parameter/enum-value name for
/// [raw]. [fallback] names what has no usable characters (`---`, `日本`).
String dartFieldName(String raw, {String fallback = 'field'}) {
  final name = ReCase(raw).camelCase;
  if (name.isEmpty) return fallback;
  if (RegExp('^[0-9]').hasMatch(name)) return 'value$name';
  if (dartReservedWords.contains(name) || _reservedMembers.contains(name)) {
    return '${name}Value';
  }
  return name;
}

/// Returns [name], or `name2`, `name3`… if it is already in [taken]; the
/// result is added to [taken].
String uniqueName(String name, Set<String> taken) {
  var out = name;
  for (var i = 2; !taken.add(out); i++) {
    out = '$name$i';
  }
  return out;
}

/// [value] as a single-quoted Dart string literal.
String dartString(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r');
  return "'$escaped'";
}

/// Whether [name] can name a generated feature/class/file: it needs at least
/// one ASCII letter or digit, and cannot start with a digit.
bool isUsableName(String name) {
  final snake = ReCase(name).snakeCase;
  return snake.isNotEmpty && !RegExp('^[0-9]').hasMatch(snake);
}

/// Removes a trailing [suffix] word the generators add themselves, so
/// `UserModel` does not become `UserModelModel`.
String stripNameSuffix(String input, String suffix) {
  final words = ReCase(input).snakeCase.split('_');
  if (words.length < 2 || words.last != suffix) return input;
  return (words..removeLast()).join('_');
}

/// Best-effort English singular of a PascalCase [word], used to name the
/// element class of a list. Null when it does not look plural.
String? singularize(String word) {
  const irregular = <String, String>{
    'Children': 'Child',
    'People': 'Person',
    'Movies': 'Movie',
    'Cookies': 'Cookie',
  };
  for (final entry in irregular.entries) {
    if (word.endsWith(entry.key)) {
      return word.substring(0, word.length - entry.key.length) + entry.value;
    }
  }
  // Singular words that end in "s": address, status, analysis, series, news.
  if (!word.endsWith('s') || word.length < 3) return null;
  if (RegExp(r'(ss|us|is|eries|ews)$').hasMatch(word)) return null;
  if (word.endsWith('ies')) return '${word.substring(0, word.length - 3)}y';
  if (RegExp(r'(sses|shes|ches|xes|zes)$').hasMatch(word)) {
    return word.substring(0, word.length - 2);
  }
  return word.substring(0, word.length - 1);
}
