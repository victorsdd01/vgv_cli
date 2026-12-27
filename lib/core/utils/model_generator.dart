import 'dart_names.dart';
import 'recase.dart';

/// Generates a freezed data **model** (with `fromJson`) and a matching domain
/// **entity** (with `fromJson` + `fromModel`) from a sample JSON value,
/// following the vgv project conventions (see `user_model.dart` /
/// `user_entity.dart`). Nested JSON objects become nested freezed classes;
/// arrays of objects become `List<...>` of a generated element class.
///
/// Every element of an array is a sample of the same class: a key missing (or
/// null) in some of them is nullable, and `10` next to `10.5` is a `double`.
class ModelGenerator {
  /// [name] is the root class base (e.g. `User`). [json] is a decoded JSON
  /// object, or a list of objects (each one a sample of the model). When
  /// [feature] is set the files land under
  /// `lib/features/<feature>/{data/models,domain/entities}`; otherwise under
  /// `lib/models/`. Returns `<relative path>` -> content.
  Map<String, String> build({
    required String name,
    required Object? json,
    String? feature,
  }) {
    final samples = json is List ? json : <Object?>[json];
    if (samples.isEmpty || !samples.every((s) => s is Map)) {
      throw const FormatException(
          'Top-level JSON must be an object ({ ... }) or a list of objects.');
    }
    final base = stripNameSuffix(stripNameSuffix(name, 'model'), 'entity');
    if (!isUsableName(base)) {
      throw FormatException('"$name" cannot be a class name: it must start '
          'with a letter.');
    }
    final type = samples.map(_infer).reduce(_merge);
    if (type is! _Object) {
      throw const FormatException(
          'The sample JSON has no fields to generate a model from.');
    }

    final classes = <_Class>[];
    _collect(ReCase(base).pascalCase, type, classes, <String>{});

    final modelSnake = ReCase(base).snakeCase;
    final String modelPath;
    final String entityPath;
    final String entityToModelImport;
    if (feature != null && feature.isNotEmpty) {
      final f = ReCase(feature).snakeCase;
      modelPath = 'lib/features/$f/data/models/${modelSnake}_model.dart';
      entityPath = 'lib/features/$f/domain/entities/${modelSnake}_entity.dart';
      entityToModelImport = '../../data/models/${modelSnake}_model.dart';
    } else {
      modelPath = 'lib/models/${modelSnake}_model.dart';
      entityPath = 'lib/models/${modelSnake}_entity.dart';
      entityToModelImport = '${modelSnake}_model.dart';
    }

    return <String, String>{
      modelPath: _renderModelFile(modelSnake, classes),
      entityPath: _renderEntityFile(modelSnake, classes, entityToModelImport),
    };
  }

  // ---- inference ----------------------------------------------------------

  _Type _infer(Object? value) {
    if (value == null) return const _Unknown(nullable: true);
    if (value is bool) return const _Primitive('bool');
    if (value is int) return const _Primitive('int');
    if (value is num) return const _Primitive('double');
    if (value is String) return const _Primitive('String');
    if (value is List) {
      return _List(value.isEmpty
          ? const _Unknown()
          : value.map(_infer).reduce(_merge));
    }
    if (value is Map && value.isNotEmpty) {
      return _Object(<String, _Type>{
        for (final entry in value.entries)
          entry.key.toString(): _infer(entry.value),
      });
    }
    // `{}` says nothing about its fields, and a class cannot be empty.
    if (value is Map) return const _Primitive('Map<String, dynamic>');
    return const _Unknown();
  }

  /// The type that accepts both samples.
  _Type _merge(_Type a, _Type b) {
    final nullable = a.nullable || b.nullable;
    if (a is _Unknown) return b.asNullable(nullable);
    if (b is _Unknown) return a.asNullable(nullable);
    if (a is _List && b is _List) {
      return _List(_merge(a.element, b.element), nullable: nullable);
    }
    if (a is _Object && b is _Object) {
      return _Object(<String, _Type>{
        for (final key in <String>{...a.fields.keys, ...b.fields.keys})
          key: switch ((a.fields[key], b.fields[key])) {
            (final _Type x, final _Type y) => _merge(x, y),
            // Missing from one of the samples.
            (final x, final y) => (x ?? y)!.asNullable(true),
          },
      }, nullable: nullable);
    }
    if (a is _Primitive && b is _Primitive) {
      if (a.dart == b.dart) return a.asNullable(nullable);
      const numbers = <String>{'int', 'double'};
      if (numbers.contains(a.dart) && numbers.contains(b.dart)) {
        return _Primitive('double', nullable: nullable);
      }
    }
    // An object with fields next to an empty one: every field is optional.
    const emptyMap = 'Map<String, dynamic>';
    if (a is _Object && b is _Primitive && b.dart == emptyMap) {
      return _merge(a, const _Object(<String, _Type>{})).asNullable(nullable);
    }
    if (b is _Object && a is _Primitive && a.dart == emptyMap) {
      return _merge(b, const _Object(<String, _Type>{})).asNullable(nullable);
    }
    return _Unknown(nullable: nullable); // samples disagree → dynamic
  }

  /// Names [type]'s class (nested ones first, so the root ends up last) and
  /// appends it to [out]. Returns the class base it is referenced by.
  String _collect(
    String base,
    _Object type,
    List<_Class> out,
    Set<String> taken,
  ) {
    final unique = uniqueName(base, taken);
    final names = <String>{};
    final fields = <_Field>[];
    type.fields.forEach((key, fieldType) {
      fields.add(_Field(
        key: key,
        name: uniqueName(dartFieldName(key), names),
        type: _named(key, fieldType, unique, out, taken),
      ));
    });
    out.add(_Class(unique, fields));
    return unique;
  }

  /// [type] with every object in it replaced by a reference to its class.
  _Type _named(
    String key,
    _Type type,
    String parent,
    List<_Class> out,
    Set<String> taken, {
    bool element = false,
  }) {
    if (type is _List) {
      return _List(
        _named(key, type.element, parent, out, taken, element: true),
        nullable: type.nullable,
      );
    }
    if (type is! _Object) return type;
    var base = ReCase(key).pascalCase;
    if (element) base = singularize(base) ?? '${base}Item';
    // `3d_model` → Weird3dModel: a class name cannot start with a digit.
    if (base.isEmpty || RegExp('^[0-9]').hasMatch(base)) base = '$parent$base';
    return _Ref(_collect(base, type, out, taken), nullable: type.nullable);
  }

  // ---- rendering ----------------------------------------------------------

  String _renderModelFile(String snake, List<_Class> classes) {
    final buf = StringBuffer()
      ..write(_ignores(classes))
      ..writeln("import 'package:freezed_annotation/freezed_annotation.dart';")
      ..writeln()
      ..writeln("part '${snake}_model.freezed.dart';")
      ..writeln("part '${snake}_model.g.dart';");
    for (final c in classes) {
      buf
        ..writeln()
        ..write(_renderClass(c, suffix: 'Model'));
    }
    return buf.toString();
  }

  String _renderEntityFile(String snake, List<_Class> classes, String import) {
    final buf = StringBuffer()
      ..write(_ignores(classes))
      ..writeln("import 'package:freezed_annotation/freezed_annotation.dart';")
      ..writeln("import '$import';")
      ..writeln()
      ..writeln("part '${snake}_entity.freezed.dart';")
      ..writeln("part '${snake}_entity.g.dart';");
    for (final c in classes) {
      buf
        ..writeln()
        ..write(_renderClass(c, suffix: 'Entity', fromModel: true));
    }
    return buf.toString();
  }

  /// `@JsonKey` on a freezed constructor parameter is the documented way to
  /// rename a field, but the analyzer flags the target.
  String _ignores(List<_Class> classes) =>
      classes.any((c) => c.fields.any((f) => f.renamed))
          ? '// ignore_for_file: invalid_annotation_target\n\n'
          : '';

  String _renderClass(_Class c, {required String suffix, bool fromModel = false}) {
    final cls = '${c.base}$suffix';
    final buf = StringBuffer()
      ..writeln('@freezed')
      ..writeln('abstract class $cls with _\$$cls {')
      ..writeln('  const factory $cls({');
    for (final f in c.fields) {
      buf.writeln('    ${_fieldDecl(f, suffix)}');
    }
    buf
      ..writeln('  }) = _$cls;')
      ..writeln()
      ..writeln(
          '  factory $cls.fromJson(Map<String, dynamic> json) => _\$${cls}FromJson(json);');

    if (fromModel) {
      final modelCls = '${c.base}Model';
      buf
        ..writeln()
        ..writeln('  factory $cls.fromModel($modelCls model) => $cls(');
      for (final f in c.fields) {
        buf.writeln('    ${f.name}: ${_toEntity(f.type, 'model.${f.name}')},');
      }
      buf.writeln('  );');
    }

    buf.writeln('}');
    return buf.toString();
  }

  String _fieldDecl(_Field f, String suffix) {
    // The JSON key has to be spelled out whenever the field cannot have the
    // same name; otherwise `fromJson` looks up a key that does not exist.
    final jsonKey = f.renamed ? '@JsonKey(name: ${dartString(f.key)}) ' : '';
    final type = _dartType(f.type, suffix);
    final optional = f.type.nullable || type == 'dynamic';
    return '$jsonKey${optional ? '' : 'required '}$type ${f.name},';
  }

  String _dartType(_Type type, String suffix) {
    final base = switch (type) {
      _Primitive(:final dart) => dart,
      _Ref(:final base) => '$base$suffix',
      _List(:final element) => 'List<${_dartType(element, suffix)}>',
      _ => 'dynamic',
    };
    return type.nullable && base != 'dynamic' ? '$base?' : base;
  }

  /// Expression converting [value] (of the model's type) to the entity's.
  /// A [local] variable is promoted by the null check; a getter is not.
  String _toEntity(_Type type, String value, {bool local = false}) {
    switch (type) {
      case _Ref(:final base, :final nullable):
        if (!nullable) return '${base}Entity.fromModel($value)';
        return '$value == null ? null : '
            '${base}Entity.fromModel($value${local ? '' : '!'})';
      case _List(:final element, :final nullable):
        if (!_hasRef(element)) return value;
        final convert = element is _Ref && !element.nullable
            ? '${element.base}Entity.fromModel'
            : '(${_dartType(element, 'Model')} e) => '
                '${_toEntity(element, 'e', local: true)}';
        return '$value${nullable ? '?' : ''}.map($convert).toList()';
      default:
        return value;
    }
  }

  bool _hasRef(_Type type) =>
      type is _Ref || (type is _List && _hasRef(type.element));
}

class _Class {
  _Class(this.base, this.fields);
  final String base;
  final List<_Field> fields;
}

class _Field {
  _Field({required this.key, required this.name, required this.type});

  /// The key as it appears in the JSON.
  final String key;
  final String name;
  final _Type type;

  bool get renamed => key != name;
}

/// What the samples say about a value.
sealed class _Type {
  const _Type({this.nullable = false});
  final bool nullable;
  _Type asNullable(bool nullable);
}

/// Only nulls (or nothing at all) seen so far.
class _Unknown extends _Type {
  const _Unknown({super.nullable});
  @override
  _Type asNullable(bool nullable) => _Unknown(nullable: nullable);
}

class _Primitive extends _Type {
  const _Primitive(this.dart, {super.nullable});
  final String dart;
  @override
  _Type asNullable(bool nullable) => _Primitive(dart, nullable: nullable);
}

class _List extends _Type {
  const _List(this.element, {super.nullable});
  final _Type element;
  @override
  _Type asNullable(bool nullable) => _List(element, nullable: nullable);
}

/// A JSON object, before it gets a class.
class _Object extends _Type {
  const _Object(this.fields, {super.nullable});
  final Map<String, _Type> fields;
  @override
  _Type asNullable(bool nullable) => _Object(fields, nullable: nullable);
}

/// A generated class (its base name, without the Model/Entity suffix).
class _Ref extends _Type {
  const _Ref(this.base, {super.nullable});
  final String base;
  @override
  _Type asNullable(bool nullable) => _Ref(base, nullable: nullable);
}
