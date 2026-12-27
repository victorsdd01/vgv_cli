import 'dart_names.dart';
import 'recase.dart';

/// Generates freezed data **models** from an OpenAPI/Swagger spec's schemas and
/// an API **client** with one typed method per operation.
///
/// `components.schemas` (OpenAPI 3) or `definitions` (Swagger 2) become freezed
/// models and enums; `paths` become client methods whose parameters, body and
/// return type come from the spec. With `useHttpClient` the methods call the
/// project's own `HttpClient` (`lib/core/network/http_client.dart`); without it
/// their bodies are stubs.
class ApiGenerator {
  Map<String, String> build({
    required String name,
    required Map<dynamic, dynamic> spec,
    String? feature,
    bool useHttpClient = false,
  }) {
    if (!isUsableName(name)) {
      throw FormatException('"$name" cannot be a class name: it must start '
          'with a letter.');
    }
    final doc = _stringKeyed(spec);
    final snake = ReCase(name).snakeCase;
    final base = (feature != null && feature.isNotEmpty)
        ? 'lib/features/${ReCase(feature).snakeCase}/data'
        : 'lib/api/$snake';

    final schemas = _Schemas(doc);
    final client = _Client(doc, schemas, stub: !useHttpClient);
    final modelsFile = 'models/${snake}_models.dart';
    final clientPath = '$base/datasources/remote/${snake}_api.dart';
    final models = schemas.render(snake);

    return <String, String>{
      if (models != null) '$base/$modelsFile': models,
      clientPath: client.render(
        '${ReCase(name).pascalCase}Api',
        // Same layout in both cases: the client sits two levels below `base`.
        modelsImport: '../../$modelsFile',
        // Up from the client's folder to lib/.
        libPrefix: '../' * (clientPath.split('/').length - 2),
      ),
    };
  }

  /// YAML mappings can have non-string keys (`200:` is an int), which would
  /// make every lookup by name miss them.
  static Map<String, dynamic> _stringKeyed(Map<dynamic, dynamic> map) {
    Object? convert(Object? value) {
      if (value is Map) return _stringKeyed(value);
      if (value is List) return value.map(convert).toList();
      return value;
    }

    return <String, dynamic>{
      for (final e in map.entries) e.key.toString(): convert(e.value),
    };
  }
}

// ---- types ----------------------------------------------------------------

/// A schema resolved to what the generated code uses for it.
sealed class _Type {
  const _Type();
  String get dart;

  /// Expression turning the decoded JSON [value] into this type.
  String decode(String value);

  /// Expression turning a Dart [value] of this type into JSON. [nullable]
  /// values go through `?.`.
  String encode(String value, {bool nullable = false}) => value;

  /// Whether [encode] returns its argument untouched.
  bool get encodesAsIs => true;
}

class _Dynamic extends _Type {
  const _Dynamic();
  @override
  String get dart => 'dynamic';
  @override
  String decode(String value) => value;
}

class _Scalar extends _Type {
  const _Scalar(this.dart, {this.dateOnly = false});
  @override
  final String dart;

  /// `format: date`: sent as `2024-05-06`, without the time.
  final bool dateOnly;
  @override
  String decode(String value) => switch (dart) {
        'int' => '($value as num).toInt()',
        'double' => '($value as num).toDouble()',
        'DateTime' => 'DateTime.parse($value as String)',
        _ => '$value as $dart',
      };
  @override
  String encode(String value, {bool nullable = false}) => encodesAsIs
      ? value
      : '$value${nullable ? '?' : ''}.toIso8601String()'
          '${dateOnly ? '.substring(0, 10)' : ''}';
  @override
  bool get encodesAsIs => dart != 'DateTime';
}

class _Model extends _Type {
  const _Model(this.dart);
  @override
  final String dart;
  @override
  String decode(String value) =>
      '$dart.fromJson($value as Map<String, dynamic>)';
  @override
  String encode(String value, {bool nullable = false}) =>
      '$value${nullable ? '?' : ''}.toJson()';
  @override
  bool get encodesAsIs => false;
}

class _Enum extends _Type {
  const _Enum(this.dart);
  @override
  final String dart;
  @override
  String decode(String value) =>
      '$dart.values.firstWhere(($dart e) => e.value == $value)';
  @override
  String encode(String value, {bool nullable = false}) =>
      '$value${nullable ? '?' : ''}.value';
  @override
  bool get encodesAsIs => false;
}

class _ListOf extends _Type {
  const _ListOf(this.element);
  final _Type element;
  @override
  String get dart => 'List<${element.dart}>';
  @override
  String decode(String value) => element is _Dynamic
      ? '$value as List<dynamic>'
      : '($value as List<dynamic>)'
          '.map((dynamic e) => ${element.decode('e')}).toList()';
  @override
  String encode(String value, {bool nullable = false}) => encodesAsIs
      ? value
      : '$value${nullable ? '?' : ''}'
          '.map((${element.dart} e) => ${element.encode('e')}).toList()';
  @override
  bool get encodesAsIs => element.encodesAsIs;
}

class _MapOf extends _Type {
  const _MapOf(this.element);
  final _Type element;
  @override
  String get dart => 'Map<String, ${element.dart}>';
  @override
  String decode(String value) => element is _Dynamic
      ? '$value as Map<String, dynamic>'
      : '($value as Map<String, dynamic>)'
          '.map((String k, dynamic v) => '
          'MapEntry<String, ${element.dart}>(k, ${element.decode('v')}))';
  @override
  String encode(String value, {bool nullable = false}) => encodesAsIs
      ? value
      : '$value${nullable ? '?' : ''}'
          '.map((String k, ${element.dart} v) => '
          'MapEntry<String, dynamic>(k, ${element.encode('v')}))';
  @override
  bool get encodesAsIs => element.encodesAsIs;
}

// ---- schemas --------------------------------------------------------------

typedef _Json = Map<String, dynamic>;

/// The object fields a schema ends up with once its `allOf` parts are merged.
class _Fields {
  final Map<String, _Json> properties = <String, _Json>{};
  final Set<String> required = <String>{};
}

class _Schemas {
  _Schemas(this._doc) : _schemas = _named(_doc) {
    final taken = <String>{};
    for (final raw in _schemas.keys) {
      var base = ReCase(stripNameSuffix(raw, 'model')).pascalCase;
      if (!isUsableName(base)) base = 'Schema$base';
      _names[raw] = uniqueName('${base}Model', taken);
    }
  }

  final _Json _doc;
  final Map<String, _Json> _schemas;

  /// Raw schema name → generated class name.
  final Map<String, String> _names = <String, String>{};

  static Map<String, _Json> _named(_Json doc) {
    final components = doc['components'];
    final raw = components is Map && components['schemas'] is Map
        ? components['schemas'] as Map
        : doc['definitions']; // Swagger 2
    if (raw is! Map) return const <String, _Json>{};
    return <String, _Json>{
      for (final e in raw.entries)
        // `true`/`{}` schemas accept anything.
        e.key as String: e.value is Map ? e.value as _Json : <String, dynamic>{},
    };
  }

  /// Follows a `$ref` to any component of the document (parameters, request
  /// bodies, responses…). Null when it points nowhere we can read.
  _Json? resolve(Object? node) {
    var current = node;
    for (var hops = 0; hops < 20; hops++) {
      if (current is! _Json) return null;
      final ref = current[r'$ref'];
      if (ref is! String) return current;
      if (!ref.startsWith('#/')) return null; // another file
      Object? target = _doc;
      for (final segment in ref.substring(2).split('/')) {
        target = target is Map ? target[_unescape(segment)] : null;
      }
      current = target;
    }
    return null;
  }

  /// The component name a schema `$ref` points at, when it exists.
  String? _refTarget(Object? ref) {
    if (ref is! String) return null;
    final name = _unescape(ref.split('/').last);
    return ref.startsWith('#/') && _schemas.containsKey(name) ? name : null;
  }

  static String _unescape(String segment) {
    var out = segment;
    try {
      out = Uri.decodeComponent(segment);
    } on ArgumentError {
      // Not percent-encoded.
    }
    return out.replaceAll('~1', '/').replaceAll('~0', '~');
  }

  /// Maps a schema to its Dart type.
  _Type type(Object? schema, [Set<String> seen = const <String>{}]) {
    if (schema is! _Json) return const _Dynamic();
    if (schema.containsKey(r'$ref')) {
      final name = _refTarget(schema[r'$ref']);
      if (name == null) return const _Dynamic();
      final target = _schemas[name]!;
      if (_enumValues(target) != null) return _Enum(_names[name]!);
      if (_fields(name) != null) return _Model(_names[name]!);
      // Anything else (a list, a map, a plain string…) has no class: inline it.
      if (seen.contains(name)) return const _Dynamic();
      return type(target, <String>{...seen, name});
    }

    // A single-entry allOf/oneOf/anyOf only wraps the real schema (to add a
    // description or make it nullable).
    for (final key in const <String>['allOf', 'oneOf', 'anyOf']) {
      final parts = schema[key];
      if (parts is! List) continue;
      final real = parts.where((p) => p is Map && p['type'] != 'null').toList();
      if (real.length == 1 && schema['properties'] == null) {
        return type(real.single, seen);
      }
      return key == 'allOf' ? const _MapOf(_Dynamic()) : const _Dynamic();
    }

    switch (_typeName(schema)) {
      case 'integer':
        return const _Scalar('int');
      case 'number':
        return const _Scalar('double');
      case 'boolean':
        return const _Scalar('bool');
      case 'string':
        final format = schema['format']?.toString();
        return switch (format) {
          'date' => const _Scalar('DateTime', dateOnly: true),
          'date-time' => const _Scalar('DateTime'),
          _ => const _Scalar('String'),
        };
      case 'array':
        return _ListOf(type(schema['items'], seen));
      case 'object':
        final additional = schema['additionalProperties'];
        return _MapOf(schema['properties'] is! Map && additional is _Json
            ? type(additional, seen)
            : const _Dynamic());
      default:
        return const _Dynamic();
    }
  }

  /// `type:`, which OpenAPI 3.1 allows to be a list (`[string, 'null']`).
  String? _typeName(_Json schema) {
    final type = schema['type'];
    if (type is List) {
      final real = type.where((t) => t != 'null').toList();
      return real.length == 1 ? real.single.toString() : null;
    }
    if (type == null && schema['properties'] is Map) return 'object';
    return type?.toString();
  }

  bool _nullable(_Json schema) {
    final type = schema['type'];
    if (schema['nullable'] == true) return true;
    if (type is List && type.contains('null')) return true;
    for (final key in const <String>['oneOf', 'anyOf']) {
      final parts = schema[key];
      if (parts is List && parts.any((p) => p is Map && p['type'] == 'null')) {
        return true;
      }
    }
    return false;
  }

  /// The values of an enum schema when they are all strings or all integers.
  List<Object>? _enumValues(_Json schema) {
    final raw = schema['enum'];
    if (raw is! List) return null;
    final values = raw.whereType<Object>().toSet().toList(); // drops null
    if (values.isEmpty) return null;
    return values.every((v) => v is String) || values.every((v) => v is int)
        ? values
        : null;
  }

  /// The merged fields of the component [name], or null when it does not
  /// describe an object with known properties.
  _Fields? _fields(String name) {
    final out = _Fields();
    void merge(Object? schema, Set<String> seen) {
      if (schema is! _Json) return;
      if (schema.containsKey(r'$ref')) {
        final target = _refTarget(schema[r'$ref']);
        if (target == null || seen.contains(target)) return;
        merge(_schemas[target], <String>{...seen, target});
        return;
      }
      if (schema['allOf'] is List) {
        for (final part in schema['allOf'] as List) {
          merge(part, seen);
        }
      }
      final properties = schema['properties'];
      if (properties is Map) {
        properties.forEach((key, value) {
          out.properties[key as String] =
              value is _Json ? value : <String, dynamic>{};
        });
      }
      final required = schema['required'];
      if (required is List) out.required.addAll(required.map((e) => '$e'));
    }

    final schema = _schemas[name]!;
    // `Alias: { allOf: [$ref] }` is the same type, not a copy of it.
    final parts = schema['allOf'];
    if (parts is List && parts.length == 1 && schema['properties'] == null) {
      final only = parts.single;
      if (only is Map && only.containsKey(r'$ref')) return null;
    }
    merge(schema, <String>{name});
    return out.properties.isEmpty ? null : out;
  }

  /// The models file, or null when the spec defines none.
  String? render(String snake) {
    final classes = StringBuffer();
    final enums = StringBuffer();
    var annotated = false;
    for (final name in _schemas.keys) {
      final values = _enumValues(_schemas[name]!);
      if (values != null) {
        enums
          ..writeln()
          ..write(_renderEnum(_names[name]!, values));
        continue;
      }
      final fields = _fields(name);
      if (fields == null) continue;
      final source = _renderClass(_names[name]!, fields);
      annotated = annotated || source.contains('@Json');
      classes
        ..writeln()
        ..write(source);
    }
    if (classes.isEmpty && enums.isEmpty) return null;

    final buf = StringBuffer();
    // The documented way to configure JSON in a freezed class is to annotate
    // its constructor and parameters, but the analyzer flags those targets.
    if (annotated) buf.writeln('// ignore_for_file: invalid_annotation_target\n');
    buf.writeln("import 'package:freezed_annotation/freezed_annotation.dart';");
    // An enum on its own generates nothing, so the parts would not exist.
    if (classes.isNotEmpty) {
      buf
        ..writeln()
        ..writeln("part '${snake}_models.freezed.dart';")
        ..writeln("part '${snake}_models.g.dart';");
    }
    return (buf..write(classes)..write(enums)).toString();
  }

  String _renderClass(String cls, _Fields fields) {
    final taken = <String>{};
    // A field that is optional but not nullable must be left out when it has
    // no value: the API rejects a null there.
    final omitsNull = fields.properties.entries
        .any((e) => !fields.required.contains(e.key) && !_nullable(e.value));
    final buf = StringBuffer()
      ..writeln('@freezed')
      ..writeln('abstract class $cls with _\$$cls {');
    if (omitsNull) buf.writeln('  @JsonSerializable(includeIfNull: false)');
    buf.writeln('  const factory $cls({');
    fields.properties.forEach((key, schema) {
      final field = uniqueName(dartFieldName(key), taken);
      final dart = type(schema).dart;
      final options = <String>[
        if (field != key) 'name: ${dartString(key)}',
        if (omitsNull && _nullable(schema)) 'includeIfNull: true',
      ];
      final jsonKey = options.isEmpty ? '' : '@JsonKey(${options.join(', ')}) ';
      if (dart == 'dynamic') {
        buf.writeln('    $jsonKey$dart $field,');
      } else if (fields.required.contains(key) && !_nullable(schema)) {
        buf.writeln('    ${jsonKey}required $dart $field,');
      } else {
        buf.writeln('    $jsonKey$dart? $field,');
      }
    });
    buf
      ..writeln('  }) = _$cls;')
      ..writeln()
      ..writeln('  factory $cls.fromJson(Map<String, dynamic> json) => _\$${cls}FromJson(json);')
      ..writeln('}');
    return buf.toString();
  }

  String _renderEnum(String cls, List<Object> values) {
    final isInt = values.first is int;
    // Members every enum already has, plus the field below.
    final taken = <String>{'index', 'name', 'value', 'values'};
    final entries = values.map((v) {
      final raw = v is int && v < 0 ? 'minus${-v}' : '$v';
      final name = uniqueName(dartFieldName(raw, fallback: 'empty'), taken);
      return '  $name(${v is String ? dartString(v) : v})';
    });
    return '''@JsonEnum(valueField: 'value')
enum $cls {
${entries.join(',\n')};

  const $cls(this.value);

  /// The value as the API sends it.
  final ${isInt ? 'int' : 'String'} value;
}
''';
  }
}

// ---- client ---------------------------------------------------------------

/// A method argument: a path/query/header parameter or the request body.
class _Param {
  _Param(this.name, this.key, this.location, this.type, {required this.required});
  final String name;
  final String key;
  final String location;
  final _Type type;
  final bool required;

  /// `dynamic` is already nullable.
  bool get nullable => !required && type is! _Dynamic;
}

class _Client {
  _Client(this._doc, this._schemas, {required this.stub});

  final _Json _doc;
  final _Schemas _schemas;
  final bool stub;

  static const List<String> _verbs = <String>['get', 'post', 'put', 'patch', 'delete'];

  String render(String cls,
      {required String modelsImport, required String libPrefix}) {
    final methods = StringBuffer();
    final taken = <String>{};
    final paths = _doc['paths'];
    if (paths is Map) {
      paths.forEach((path, item) {
        final operations = _schemas.resolve(item);
        if (operations == null) return;
        operations.forEach((method, op) {
          final verb = method.toLowerCase();
          if (!_verbs.contains(verb) || op is! _Json) return;
          methods
            ..writeln()
            ..write(_method(verb, path as String, operations, op, taken));
        });
      });
    }

    final body = methods.toString();
    // Only what the methods mention: an unused import is an analyzer warning.
    final usesModels = _schemas._names.values
        .any((name) => RegExp('\\b$name\\b').hasMatch(body));
    final buf = StringBuffer();
    if (!stub) {
      if (body.contains('Response<')) {
        buf.writeln("import 'package:dio/dio.dart' show Response;");
      }
      buf.writeln("import '${libPrefix}core/network/http_client.dart';");
    }
    if (usesModels) buf.writeln("import '$modelsImport';");
    if (buf.isNotEmpty) buf.writeln();

    if (stub) {
      buf
        ..writeln('/// Generated API client. Method bodies are stubs — wire your')
        ..writeln('/// HTTP layer (Dio/http) where marked.')
        ..writeln('class $cls {')
        ..writeln('  $cls();');
    } else {
      buf
        ..writeln('/// Generated API client. Paths are relative to the base URL of the')
        ..writeln('/// [HttpClient] it receives${_serverNote()}.')
        ..writeln('class $cls {')
        ..writeln('  const $cls(this._client);')
        ..writeln()
        ..writeln('  final HttpClient _client;');
    }
    buf
      ..write(body)
      ..writeln('}');
    return buf.toString();
  }

  /// The server the spec declares, so it can be compared with the base URL.
  String _serverNote() {
    final servers = _doc['servers'];
    final url = servers is List && servers.isNotEmpty && servers.first is Map
        ? (servers.first as Map)['url']
        : (_doc['host'] != null
            ? 'https://${_doc['host']}${_doc['basePath'] ?? ''}'
            : null);
    return url == null ? '' : ' (the spec says `${_comment('$url')}`)';
  }

  String _method(String verb, String path, _Json item, _Json op, Set<String> taken) {
    final opId = op['operationId']?.toString() ?? '';
    final name = uniqueName(
        dartFieldName(isUsableName(opId) ? opId : '$verb $path'), taken);
    final params = _params(path, item, op);
    final result = _responseType(op);
    final verbName = verb.toUpperCase();

    final signature = params.isEmpty
        ? ''
        : '{${params.map((p) => '${p.required ? 'required ' : ''}'
            '${p.type.dart}${p.nullable ? '?' : ''} ${p.name}').join(', ')}}';
    final buf = StringBuffer()..writeln('  /// $verbName ${_comment(path)}');
    final summary = op['summary']?.toString().trim() ?? '';
    if (summary.isNotEmpty) {
      buf
        ..writeln('  ///')
        ..writeln('  /// ${_comment(summary)}');
    }
    buf.writeln('  Future<${result?.dart ?? 'void'}> $name($signature) async {');
    if (stub) {
      buf.writeln('    throw UnimplementedError(${dartString('TODO: $verbName $path')});');
    } else {
      buf.write(_request(verbName, path, params, result));
    }
    return (buf..writeln('  }')).toString();
  }

  String _request(String verb, String path, List<_Param> params, _Type? result) {
    String entries(String location) {
      final some = params.where((p) => p.location == location).toList();
      if (some.isEmpty) return '';
      final map = '<String, dynamic>{${some.map((p) => '${dartString(p.key)}: '
          '${p.type.encode(p.name, nullable: p.nullable)}').join(', ')}}';
      return some.every((p) => p.required)
          ? map
          : '$map..removeWhere((String _, dynamic value) => value == null)';
    }

    final buf = StringBuffer(result == null
        ? '    await _client.request(\n'
        : '    final Response<dynamic> response = await _client.request(\n')
      ..writeln('      endpoint: ${_endpoint(path, params)},')
      ..writeln('      method: RequestType.$verb,');
    final query = entries('query');
    if (query.isNotEmpty) buf.writeln('      queryParameters: $query,');
    final headers = entries('header');
    if (headers.isNotEmpty) buf.writeln('      headers: $headers,');
    for (final body in params.where((p) => p.location.startsWith('body'))) {
      buf.writeln('      data: ${body.type.encode(body.name, nullable: body.nullable)},');
      if (body.location == 'body:multipart') buf.writeln('      asMultipart: true,');
      if (body.location == 'body:form') buf.writeln('      asFormUrlEncoded: true,');
    }
    buf.writeln('    );');
    if (result != null) buf.writeln('    return ${result.decode('response.data')};');
    return buf.toString();
  }

  /// The path as a string literal with its parameters interpolated.
  String _endpoint(String path, List<_Param> params) {
    final out = StringBuffer("'");
    var from = 0;
    for (final m in RegExp(r'\{([^}]+)\}').allMatches(path)) {
      final literal = dartString(path.substring(from, m.start));
      out.write(literal.substring(1, literal.length - 1));
      final p = params
          .firstWhere((p) => p.location == 'path' && p.key == m.group(1));
      final value = p.type.encode(p.name);
      if (const <String>{'int', 'double', 'bool'}.contains(p.type.dart)) {
        // Braces only when the next character would join the name (a lint).
        final joins = m.end < path.length &&
            RegExp('[A-Za-z0-9_]').hasMatch(path[m.end]);
        out.write(joins ? '\${$value}' : '\$$value');
      } else if (p.type is _Scalar) {
        out.write('\${Uri.encodeComponent($value)}');
      } else {
        out.write('\${Uri.encodeComponent($value.toString())}');
      }
      from = m.end;
    }
    final rest = dartString(path.substring(from));
    out.write(rest.substring(1));
    return out.toString();
  }

  List<_Param> _params(String path, _Json item, _Json op) {
    // Operation parameters override the path-level ones they repeat.
    final byId = <(String, String), _Json>{};
    for (final list in <Object?>[item['parameters'], op['parameters']]) {
      if (list is! List) continue;
      for (final raw in list) {
        final p = _schemas.resolve(raw);
        if (p == null || p['name'] == null) continue;
        byId[(p['in'].toString(), p['name'].toString())] = p;
      }
    }

    final taken = <String>{'response'}; // the local variable in the body
    final out = <_Param>[];
    void add(String key, String location, _Type type, {required bool required}) =>
        out.add(_Param(
          uniqueName(dartFieldName(key, fallback: 'param'), taken),
          key,
          location,
          type,
          required: required,
        ));

    // Everything in the path is required, declared or not.
    for (final m in RegExp(r'\{([^}]+)\}').allMatches(path)) {
      final key = m.group(1)!;
      if (out.any((p) => p.key == key)) continue;
      final p = byId[('path', key)];
      final type = p == null ? null : _paramType(p);
      add(key, 'path', type is _Dynamic || type == null ? const _Scalar('String') : type,
          required: true);
    }
    byId.forEach((id, p) {
      final (location, key) = id;
      if (location != 'query' && location != 'header') return;
      add(key, location, _paramType(p), required: p['required'] == true);
    });

    // Swagger 2 declares the body as parameters; OpenAPI 3 as requestBody.
    final legacyBody = byId.entries.where((e) => e.key.$1 == 'body');
    if (legacyBody.isNotEmpty) {
      final p = legacyBody.first.value;
      add('body', 'body', _schemas.type(p['schema']), required: p['required'] == true);
    } else if (byId.keys.any((id) => id.$1 == 'formData')) {
      final isFile = byId.values.any((p) => p['type'] == 'file');
      add('body', isFile ? 'body:multipart' : 'body:form', const _MapOf(_Dynamic()),
          required: true);
    }
    final body = _schemas.resolve(op['requestBody']);
    final content = body?['content'];
    if (body != null && content is Map && content.isNotEmpty) {
      final required = body['required'] == true;
      final json = _jsonContent(content);
      if (json != null) {
        add('body', 'body', _schemas.type(json['schema']), required: required);
      } else {
        final media = content.keys.first.toString();
        final location = media.startsWith('multipart/')
            ? 'body:multipart'
            : media.contains('x-www-form-urlencoded')
                ? 'body:form'
                : 'body';
        add('body', location,
            location == 'body' ? const _Dynamic() : const _MapOf(_Dynamic()),
            required: required);
      }
    }
    return out;
  }

  /// OpenAPI 3 nests the type under `schema`; Swagger 2 puts it inline.
  _Type _paramType(_Json p) => _schemas.type(p['schema'] ?? p);

  _Json? _jsonContent(Map<dynamic, dynamic> content) {
    for (final e in content.entries) {
      final media = e.key.toString();
      if ((media.contains('json') || media == '*/*') && e.value is _Json) {
        return e.value as _Json;
      }
    }
    return null;
  }

  /// What a successful call returns; null for no content.
  _Type? _responseType(_Json op) {
    final responses = op['responses'];
    if (responses is! Map) return null;
    final success = responses.keys
        .cast<String>()
        .where((code) => code.startsWith('2'))
        .toList()
      ..sort();
    // `default` usually describes the errors: it only counts when no success
    // response is declared.
    for (final code in success.isEmpty ? const <String>['default'] : success) {
      final response = _schemas.resolve(responses[code]);
      if (response == null) continue;
      if (response['schema'] is Map) return _schemas.type(response['schema']); // Swagger 2
      final content = response['content'];
      if (content is! Map || content.isEmpty) continue;
      final json = _jsonContent(content);
      if (json != null) return _schemas.type(json['schema']);
      return content.keys.first.toString().startsWith('text/')
          ? const _Scalar('String')
          : const _Dynamic();
    }
    return null;
  }

  /// Spec text inside a doc comment: one line, and no HTML-looking tags.
  String _comment(String text) => text
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
